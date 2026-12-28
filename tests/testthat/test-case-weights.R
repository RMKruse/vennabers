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
  for (method in c("inductive", "cross")) {
    expect_error_text(fit_weighted(data, method = method), unused, info = method)
    expect_error_text(fit_weighted(zero, method = method), unused, info = paste(method, "zero"))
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
  spec <- workflows::add_case_weights(calibrated_workflow(unweighted_base(), "truth", seed = 1), w)
  outer <- suppressWarnings(suppressMessages(tune::fit_resamples(spec, resamples(data))))
  testthat::expect_match(tune::collect_notes(outer)$note, "does not use case weights yet", fixed = TRUE)

  adapter <- unweighted_base(model_adapter("classification",
    fit = function(x, y) stop("a callback was called"), predict = function(object, new_data) NULL))
  expect_error_text(fit_weighted(data, base = adapter), "does not support case weights")
  # Without vennabers around it, parsnip stops before the callback, in its own words.
  error <- testthat::expect_error(generics::fit(workflows::add_case_weights(adapter, w), data))
  testthat::expect_no_match(conditionMessage(error), "a callback was called", fixed = TRUE)
})
