# Weighted data, fits and an audit engine for the tests of case weights.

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
state_of <- function(fitted) workflows::extract_fit_engine(fitted)

# An engine that records the rows and the weights of every fit. The column `id`
# names a row. Its predictions depend on the learned rows and on the number of
# predictors, which a search can tune, but not on the weights. So a weighted and
# an unweighted fit calibrate the same scores.
weight_audit <- function(mode) {
  audit <- new.env()
  audit$fits <- list()
  learn <- function(x, y, weights = NULL) {
    audit$fits[[length(audit$fits) + 1L]] <- list(id = x$id, y = y, weights = weights, columns = names(x))
    list(levels = levels(y), centre = mean(x$id) + ncol(x) / 10)
  }
  number <- function(object, new_data) sin(new_data$id) + object$centre / 1000
  prob <- function(object, new_data) {
    score <- vapply(seq_along(object$levels), function(i) exp(sin(new_data$id * i + object$centre)), numeric(nrow(new_data)))
    score <- matrix(score, nrow(new_data))
    stats::setNames(as.data.frame(score / rowSums(score)), paste0(".pred_", object$levels))
  }
  model <- "va_weight_audit"
  register_reference_engine(model, mode, learn, if (mode == "regression") number else prob,
    type = if (mode == "regression") "numeric" else "prob", weights = TRUE)
  # tune finalizes every model, also one without parameters.
  registerS3method("update", model, function(object, ...) object, envir = asNamespace("stats"))
  audit$spec <- parsnip::new_model_spec(model, args = list(), eng_args = NULL, mode = mode, method = NULL, engine = "reference")
  audit
}
audit_data <- function(truth) {
  n <- length(truth)
  # No two positive weights are equal, and no weight is its row number.
  w <- sqrt(seq_len(n)) * ifelse(seq_len(n) %% 9 == 0, 0, 1)
  data.frame(id = 1000 + rev(seq_len(n)), x = cos(seq_len(n)), w = hardhat::importance_weights(w), truth = truth)
}
three_classes <- function(n = 90) factor(rep(c("a", "b", "c", "a", "c", "b"), length.out = n))
audit_tasks <- function(n = 90) list(
  binary = list(truth = factor(rep(c("yes", "no", "no"), length.out = n), levels = c("yes", "no"))),
  ovo = list(truth = three_classes(n), classification = "ovo"),
  ovr = list(truth = three_classes(n), classification = "ovr"),
  pairwise = list(truth = three_classes(n), classification = "ovo", model_training = "pairwise"),
  regression = list(truth = sin(seq_len(n)) + seq_len(n) / 50))

# A search over the tune() ID `size` with the fewest candidates by default.
size_search <- function(method, candidates = 2, iter = 1) {
  resamples <- function(d) withr::with_seed(2, rsample::vfold_cv(d, v = 2))
  if (method == "grid") return(list(method = "grid", grid = data.frame(size = seq_len(candidates)), resamples = resamples))
  list(method = "bayes", initial = candidates, iter = iter, resamples = resamples,
    param_info = dials::parameters(dials::new_quant_param(type = "integer", range = c(1L, 6L), inclusive = c(TRUE, TRUE), label = c(size = "Size"))),
    control = tune::control_bayes(save_pred = TRUE, seed = 4))
}

# An audited search over the number of predictors. The engine's predictions
# ignore the weights, so a search without them is the same search.
audited_search <- function(audit, data, tuning, ..., size = quote(tune::tune("size")), compare = TRUE) {
  plain <- data[names(data) != "w"]
  base <- workflows::workflow() |> workflows::add_model(audit$spec) |>
    workflows::add_recipe(rlang::inject(recipes::step_poly(recipes::recipe(truth ~ ., plain), x, degree = !!size)))
  spec <- do.call(calibrated_workflow, list(base, "truth", tuning = tuning, seed = 1, ...), quote = TRUE)
  run <- function(spec, data) {
    audit$fits <- list()
    fitted <- suppressWarnings(generics::fit(spec, data))
    list(fitted = fitted, fits = audit$fits)
  }
  list(weighted = run(workflows::add_case_weights(spec, w), data), plain = if (compare) run(spec, plain))
}
# Every fit got the weights of its rows, and with `compare` all else is as without weights.
expect_audited <- function(audit, data, ..., info) {
  found <- audited_search(audit, data, ...)
  fits <- found$weighted$fits
  tuning <- venn_abers_tuning(found$weighted$fitted)
  testthat::expect_length(fits, tuning$cost$observed_base_fits)
  testthat::expect_true(all(vapply(fits, function(one) identical(one$weights, as.double(data$w)[match(one$id, data$id)]), NA)), info = info)
  testthat::expect_identical(setdiff(unlist(lapply(fits, `[[`, "columns")), c("id", paste0("x_poly_", 1:6))), character(), info = info)
  if (is.null(found$plain)) return(invisible(found))
  # Rows, candidates, scores, calibrators and predictions are those without weights.
  testthat::expect_identical(lapply(found$plain$fits, `[`, c("id", "y", "columns")), lapply(fits, `[`, c("id", "y", "columns")), info = info)
  searched <- function(x) if (is.list(x) && !is.data.frame(x)) {
    if (!is.null(x$candidates)) x[c("chosen", "selected", "candidates", "scores", "resamples", "stop_reason", "attempts", "cost")] else lapply(x, searched)
  }
  plain <- venn_abers_tuning(found$plain$fitted)
  testthat::expect_identical(searched(tuning[c("models", "calibration")]), searched(plain[c("models", "calibration")]), info = info)
  testthat::expect_identical(predict(found$weighted$fitted, data[1:9, c("id", "x")]), predict(found$plain$fitted, data[1:9, c("id", "x")]), info = info)
  invisible(found)
}

# Every outcome depends on x and z, and the weights change what a model learns.
tuned_data <- function(n = 240) withr::with_seed(7, {
  x <- stats::rnorm(n)
  z <- stats::rnorm(n)
  signal <- x^2 + x - z
  data.frame(x, z, w = hardhat::importance_weights(ifelse(x > .5, 6, seq_len(n) %% 4 / 2)),
    truth = factor(ifelse(stats::runif(n) < stats::plogis(signal - 1), "yes", "no"), levels = c("yes", "no")),
    class = factor(c("a", "b", "c")[1L + (signal > .3) + (signal > 2)]),
    y = signal + stats::rnorm(n))
})

# A search over the tune() ID `option`, the loss or `epsilon` of the calibration.
option_search <- function(method, option) {
  resamples <- function(d) withr::with_seed(5, rsample::vfold_cv(d, v = 2))
  if (method == "grid") return(list(method = "grid", resamples = resamples,
    grid = if (option == "loss") data.frame(option = c("log", "brier")) else data.frame(option = c(.2, .3))))
  parameter <- if (option == "loss") dials::new_qual_param(type = "character", values = c("log", "brier"), label = c(option = "Loss")) else
    dials::new_quant_param(type = "double", range = c(.2, .3), inclusive = c(TRUE, TRUE), label = c(option = "Moderation"))
  list(method = "bayes", initial = 2, iter = 1, resamples = resamples, param_info = dials::parameters(parameter),
    control = tune::control_bayes(save_pred = TRUE, seed = 4))
}
