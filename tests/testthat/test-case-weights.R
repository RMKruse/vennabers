# Case weights are declared on the outer workflow with add_case_weights() and
# reach only the fits of preprocessing and base model (ADR 0005). Every weight
# is checked before the first of these fits.

weighted_data <- function(weights = hardhat::importance_weights(rep(1:4, 20))) {
  truth <- factor(rep(c("yes", "no", "no", "yes"), 20), levels = c("yes", "no"))
  data.frame(x = sin(1:80) + as.integer(truth) / 2, z = cos(1:80 * 1.7), w = weights, truth = truth)
}
unweighted_base <- function(model = parsnip::logistic_reg(engine = "glm"), formula = truth ~ x + z) {
  workflows::workflow() |> workflows::add_formula(formula) |> workflows::add_model(model)
}
fit_weighted <- function(data, ..., base = unweighted_base(), outcome = "truth") {
  generics::fit(workflows::add_case_weights(calibrated_workflow(base, outcome, ..., seed = 1), w), data)
}

testthat::test_that("frequency weights are refused with both ways out", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::frequency_weights(rep(1:4, 20)))
  for (method in c("inductive", "cross")) {
    message <- conditionMessage(testthat::expect_error(fit_weighted(data, method = method), info = method))
    testthat::expect_match(message, "frequency_weights()", fixed = TRUE)
    testthat::expect_match(message, "one row per observation", fixed = TRUE)
    testthat::expect_match(message, "importance_weights()", fixed = TRUE)
  }
})

testthat::test_that("negative, missing and infinite weights are rejected with their rows", {
  skip_if_no_integration()
  # importance_weights() refuses negative values, but its constructor does not.
  for (value in c(-1, NA, NaN, Inf, -Inf)) {
    w <- rep(1, 80)
    w[c(3, 7)] <- value
    data <- weighted_data(hardhat::new_importance_weights(w))
    expect_error_text(fit_weighted(data), "Case weights must be finite and not negative; invalid in rows 3, 7.",
                      info = format(value))
  }
})

testthat::test_that("an engine without weight support is named before the first fit", {
  skip_if_no_integration()
  fits <- 0L
  register_reference_engine("va_unweighted_reference", "classification",
    fit = function(x, y) { fits <<- fits + 1L; levels(y) },
    predict = function(object, new_data) stats::setNames(data.frame(rep(.5, nrow(new_data)), .5), paste0(".pred_", object)),
    type = "prob")
  spec <- parsnip::new_model_spec("va_unweighted_reference", args = list(), eng_args = NULL,
    mode = "classification", method = NULL, engine = "reference")
  base <- unweighted_base(spec)
  data <- weighted_data()
  for (method in c("inductive", "cross")) {
    expect_error_text(fit_weighted(data, base = base, method = method),
      paste("Engine", sQuote("reference"), "of va_unweighted_reference() does not support case weights"), info = method)
  }
  testthat::expect_identical(fits, 0L)
  # The same specification fits without weights.
  testthat::expect_s3_class(generics::fit(calibrated_workflow(base, "truth", seed = 1), data[c("x", "z", "truth")]), "workflow")
  testthat::expect_identical(fits, 1L)
})

testthat::test_that("no fit ignores case weights", {
  skip_if_no_integration("rpart")
  unused <- "calibrated_workflow() does not use case weights yet"
  data <- weighted_data()
  # Zero is a valid weight, so it reaches the same stop as any other.
  zero <- weighted_data(hardhat::importance_weights(rep(c(0, 1, 2, 0), 20)))
  sigmoid <- list(method = "sigmoid", sigmoid_input = "probability", strategy = "holdout", prop = .3)
  expect_error_text(fit_weighted(data, method = "cross"), unused)
  expect_error_text(fit_weighted(zero, method = "cross"), unused)
  for (method in c("inductive", "cross")) {
    expect_error_text(fit_weighted(data, method = method, prediction_model = "full"), unused, info = paste(method, "full"))
    expect_error_text(fit_weighted(data, method = method, postprocessing = sigmoid), unused, info = paste(method, "sigmoid"))
  }
  classes <- data
  classes$truth <- factor(rep(c("a", "b", "c", "a"), 20))
  # parsnip passes no case weights to multinom_reg() with nnet.
  tree <- unweighted_base(parsnip::decision_tree(mode = "classification", engine = "rpart"))
  expect_error_text(fit_weighted(classes, base = tree, classification = "ovo"), unused, info = "ovo")
  expect_error_text(fit_weighted(classes, base = tree, classification = "ovr"), unused, info = "ovr")
  expect_error_text(fit_weighted(classes, classification = "ovo", model_training = "pairwise"), unused, info = "pairwise")
  expect_error_text(fit_weighted(data[c("x", "z", "w")], outcome = "z",
    base = unweighted_base(parsnip::linear_reg(engine = "lm"), z ~ x)), unused, info = "regression")
  original <- data[c("x", "z", "truth")]
  schema <- venn_abers_schema(original, "truth")
  encoded <- venn_abers_encode(original, schema)
  base <- unweighted_base(formula = stats::reformulate(setdiff(names(encoded), schema$encoded_outcome), schema$encoded_outcome))
  encoded$w <- data$w
  expect_error_text(fit_weighted(encoded, schema = schema, base = base, outcome = schema$encoded_outcome), unused, info = "schema")
})

testthat::test_that("tuning and model_adapter() do not ignore case weights", {
  skip_if_no_integration("tune")
  data <- weighted_data()
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ x + z, data) |> recipes::step_poly(x, degree = tune::tune("degree"))) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  resamples <- function(d) rsample::vfold_cv(d, v = 2, strata = truth, pool = 0)
  tuning <- list(strategy = "two_stage",
                 model = list(method = "grid", grid = data.frame(degree = 1:2), resamples = resamples))
  expect_error_text(fit_weighted(data, base = base, tuning = tuning), "does not use case weights yet")
  # An outer resampling records the error of every fit instead of a result.
  spec <- workflows::add_case_weights(calibrated_workflow(unweighted_base(), "truth", method = "cross", seed = 1), w)
  outer <- suppressWarnings(suppressMessages(tune::fit_resamples(spec, resamples(data))))
  testthat::expect_match(tune::collect_notes(outer)$note, "does not use case weights yet", fixed = TRUE)

  adapter <- unweighted_base(model_adapter("classification",
    fit = function(x, y) stop("a callback was called"), predict = function(object, new_data) NULL))
  expect_error_text(fit_weighted(data, base = adapter), "does not support case weights")
  # Without vennabers around it, parsnip stops before the callback, in its own words.
  error <- testthat::expect_error(generics::fit(workflows::add_case_weights(adapter, w), data))
  testthat::expect_no_match(conditionMessage(error), "a callback was called", fixed = TRUE)
})

# Inductive binary ------------------------------------------------------------

# glm warns about non-integer successes; the weights here are whole numbers.
state_of <- function(fitted) workflows::extract_fit_engine(fitted)
source_of <- function(fitted) workflows::extract_fit_engine(state_of(fitted)$models[[1L]])
# Calibration and training rows of the only split.
rows_of <- function(fitted) state_of(fitted)$folds$Inductive1[c("analysis", "assessment")]

# One base workflow per kind of preprocessor. None of them names the weights.
weighted_bases <- function(data) {
  model <- parsnip::logistic_reg(engine = "glm")
  plain <- data[setdiff(names(data), "w")]
  list(formula = unweighted_base(), dot = unweighted_base(formula = truth ~ .),
    variables = workflows::workflow() |> workflows::add_variables(truth, tidyselect::everything()) |> workflows::add_model(model),
    recipe = workflows::workflow() |> workflows::add_recipe(recipes::recipe(truth ~ ., plain)) |> workflows::add_model(model))
}

testthat::test_that("the base model learns weighted and the calibrator does not", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::importance_weights(rep(c(0, 1, 2, 5), 20)))
  plain <- data[c("x", "z", "truth")]
  new <- data.frame(x = seq(-1, 2, length.out = 9), z = seq(1, -1, length.out = 9))
  bases <- weighted_bases(data)
  for (name in names(bases)) {
    fitted <- fit_weighted(data, base = bases[[name]])
    rows <- rows_of(fitted)
    w <- as.double(data$w)
    expected <- stats::glm(truth ~ x + z, stats::binomial(), plain[rows$analysis, ], weights = w[rows$analysis])
    testthat::expect_equal(stats::coef(source_of(fitted)), stats::coef(expected), tolerance = 1e-12, info = name)
    # The weights matter here, and the split is the one of the unweighted fit.
    unweighted <- generics::fit(calibrated_workflow(bases[[name]], "truth", seed = 1), plain)
    testthat::expect_identical(rows, rows_of(unweighted), info = name)
    testthat::expect_gt(max(abs(stats::coef(source_of(fitted)) - stats::coef(source_of(unweighted)))), .01)
    # glm models the second level; the event is the first one.
    event <- function(d) 1 - stats::predict(expected, d, type = "response")
    held <- plain[rows$assessment, ]
    calibrator <- venn_abers(held$truth == "yes", unname(event(held)))
    expect_close(predict(fitted, new, type = "prob")$.pred_yes, predict(calibrator, unname(event(new)))$probability, info = name)
    # The weight column is no predictor, so it may be absent or present.
    testthat::expect_identical(predict(fitted, cbind(new, w = hardhat::importance_weights(1:9)), type = "prob"),
      predict(fitted, new, type = "prob"), info = name)
    testthat::expect_identical(state_of(fitted)$predictors, c("x", "z"), info = name)
  }
})

testthat::test_that("equal weights change nothing but the note", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::importance_weights(rep(1, 80)))
  weighted <- state_of(fit_weighted(data))
  unweighted <- state_of(generics::fit(calibrated_workflow(unweighted_base(), "truth", seed = 1), data[c("x", "z", "truth")]))
  testthat::expect_identical(setdiff(names(weighted), names(unweighted)), "case_weights")
  same <- setdiff(names(unweighted), "models")
  testthat::expect_identical(unclass(weighted)[same], unclass(unweighted)[same])
})

testthat::test_that("size plans, own splits and chosen predictors cut the weights to their rows", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::importance_weights(1:80 %% 7 + .5))
  check <- function(...) {
    fitted <- suppressWarnings(fit_weighted(data, ...))
    used <- rows_of(fitted)$analysis
    testthat::expect_identical(unname(source_of(fitted)$prior.weights), as.double(data$w)[used])
    fitted
  }
  sized <- check(training_size = 30, calibration_size = 20)
  testthat::expect_length(rows_of(sized)$analysis, 30L)
  # Rows in another order than the data.
  own <- check(splits = function(d) rsample::make_splits(list(analysis = 70:11, assessment = c(1:10, 71:80)), d))
  testthat::expect_identical(rows_of(own)$analysis, 70:11)
  chosen <- check(predictors = "x", base = unweighted_base(formula = truth ~ .))
  testthat::expect_named(stats::coef(source_of(chosen)), c("(Intercept)", "x"))
  # Row names and a column that takes the name of the private weight column.
  data$..case_weights <- cos(1:80)
  row.names(data) <- paste0("r", 80:1)
  taken <- check(base = unweighted_base(formula = truth ~ .))
  testthat::expect_true("..case_weights" %in% gsub("`", "", names(stats::coef(source_of(taken)))))
})

testthat::test_that("recipe steps that learn from weights get them", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::frequency_weights(rep(1:4, 20)))
  data$w <- hardhat::importance_weights(as.double(data$w))
  # Rows dropped by a step take their weights with them.
  recipe <- recipes::recipe(truth ~ x + z, data) |> recipes::step_filter(x > 0, skip = TRUE)
  base <- workflows::update_recipe(weighted_bases(data)$recipe, recipe, blueprint = hardhat::default_recipe_blueprint(allow_novel_levels = TRUE))
  fitted <- fit_weighted(data, base = base)
  used <- rows_of(fitted)$analysis
  used <- used[data$x[used] > 0]
  testthat::expect_identical(unname(source_of(fitted)$prior.weights), as.double(data$w)[used])
  model <- state_of(fitted)$models[[1L]]
  testthat::expect_true(workflows::extract_mold(model)$blueprint$allow_novel_levels)
  # The steps saw the column with its own role, not as a predictor.
  info <- workflows::extract_recipe(model)$var_info
  testthat::expect_identical(info$role[info$variable == "..case_weights"], "case_weights")
})

testthat::test_that("a base recipe with a weight column needs the same column outside", {
  skip_if_no_integration()
  data <- weighted_data()
  base <- workflows::workflow() |> workflows::add_recipe(recipes::recipe(truth ~ ., data)) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  fitted <- fit_weighted(data, base = base)
  testthat::expect_identical(stats::coef(source_of(fitted)), stats::coef(source_of(fit_weighted(data))))
  new <- data[1:5, c("x", "z")]
  testthat::expect_identical(predict(fitted, new, type = "prob"), predict(fit_weighted(data), new, type = "prob"))
  testthat::expect_identical(predict(fitted, data[1:5, ], type = "prob"), predict(fitted, new, type = "prob"))

  message <- paste("The base recipe carries the case-weight column", sQuote("w"))
  data$v <- hardhat::importance_weights(rep(2, 80))
  other <- function(...) generics::fit(workflows::add_case_weights(calibrated_workflow(base, "truth", ..., seed = 1), v), data)
  expect_error_text(other(), message)
  expect_error_text(other(predictors = c("x", "z")), message)
  expect_error_text(generics::fit(calibrated_workflow(base, "truth", seed = 1), data), message)
  expect_error_text(generics::fit(calibrated_workflow(base, "truth", predictors = c("x", "z"), seed = 1), data), message)
  # Also when the data have no such column, and before the stop of a path without weights.
  expect_error_text(generics::fit(calibrated_workflow(base, "truth", method = "cross", seed = 1), data[c("x", "z", "truth")]), message)
})

testthat::test_that("every class needs positive weight in the base training set", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::importance_weights(rep(c(0, 1, 2, 0), 20)))
  for (fits in list(unweighted_base(), weighted_bases(data)$recipe)) {
    expect_error_text(fit_weighted(data, base = fits), paste("has no row of class", sQuote("yes"), "with a positive case weight"))
  }
  # One row of the class is enough in B, but it does not count in C.
  plan <- function(d) rsample::make_splits(list(analysis = 1:60, assessment = 61:80), d)
  one <- function(row) { w <- rep(c(0, 1, 2, 0), 20); w[row] <- 1; weighted_data(hardhat::importance_weights(w)) }
  testthat::expect_s3_class(suppressWarnings(fit_weighted(one(1L), splits = plan)), "workflow")
  expect_error_text(fit_weighted(one(61L), splits = plan), sQuote("yes"))
})

testthat::test_that("print() states the case weights of a weighted fit only", {
  skip_if_no_integration()
  data <- weighted_data(hardhat::importance_weights(c(rep(c(0, 1:3, 2), 12), rep(c(0, 1), 10))))
  plan <- function(d) rsample::make_splits(list(analysis = 1:60, assessment = 61:80), d)
  weighted <- state_of(fit_weighted(data, splits = plan))
  shown <- trimws(utils::capture.output(print(weighted)))
  testthat::expect_true("case weights: model fits only; calibrated for rows as sampled" %in% shown)
  # The 12 rows with weight zero in the training set do not count.
  testthat::expect_true("Calibration rows with case weight zero: 10" %in% shown)
  unweighted <- state_of(generics::fit(calibrated_workflow(unweighted_base(), "truth", splits = plan, seed = 1), data[c("x", "z", "truth")]))
  testthat::expect_false("case_weights" %in% names(unweighted))
  testthat::expect_identical(trimws(utils::capture.output(print(unweighted))), shown[!grepl("case weight", shown)])
})

testthat::test_that("a saved weighted fit predicts and prints as before", {
  skip_if_no_integration()
  data <- weighted_data()
  fitted <- fit_weighted(data)
  path <- withr::local_tempfile(fileext = ".rds")
  saveRDS(fitted, path)
  restored <- readRDS(path)
  testthat::expect_identical(predict(restored, data, type = "prob"), predict(fitted, data, type = "prob"))
  testthat::expect_identical(venn_abers_details(restored, data), venn_abers_details(fitted, data))
  testthat::expect_identical(utils::capture.output(print(state_of(restored))), utils::capture.output(print(state_of(fitted))))
})

testthat::test_that("weighted fits run in outer resampling and last_fit()", {
  skip_if_no_integration("tune")
  data <- weighted_data()
  spec <- workflows::add_case_weights(calibrated_workflow(unweighted_base(), "truth", seed = 1), w)
  folds <- withr::with_seed(2, rsample::vfold_cv(data, v = 3, strata = truth))
  metrics <- yardstick::metric_set(yardstick::brier_class)
  outer <- tune::fit_resamples(spec, folds, metrics = metrics,
    control = tune::control_resamples(save_pred = TRUE, extract = source_of))
  testthat::expect_identical(nrow(tune::collect_notes(outer)), 0L)
  found <- tune::collect_predictions(outer)
  for (i in seq_len(nrow(folds))) {
    split <- folds$splits[[i]]
    fitted <- generics::fit(spec, rsample::analysis(split))
    testthat::expect_identical(stats::coef(outer$.extracts[[i]]$.extracts[[1L]]), stats::coef(source_of(fitted)))
    testthat::expect_identical(found$.pred_yes[found$id == folds$id[i]], predict(fitted, rsample::assessment(split), type = "prob")$.pred_yes)
  }
  split <- withr::with_seed(3, rsample::initial_split(data, strata = truth))
  last <- tune::last_fit(spec, split, metrics = metrics)
  fitted <- generics::fit(spec, rsample::training(split))
  testthat::expect_identical(tune::collect_predictions(last)$.pred_yes, predict(fitted, rsample::testing(split), type = "prob")$.pred_yes)
})
