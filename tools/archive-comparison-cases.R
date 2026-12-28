# Fixed case catalog of the archive comparison (RELEASE-ROADMAP-1.x.md §3.2),
# sourced by tools/archive-comparison.R in each version's own R process.
#
# A case is archive_case(fit, new, predict = ...): `fit()` builds the object,
# and every `predict` entry names one set of arguments after `new`. Omitted
# options take their default in both versions, so existing cases already cover
# the default of every new option. To also cover an explicitly passed default,
# a later minor adds it under `new_options`: the candidate passes `fit` options
# to `fit()` and `predict` options to every prediction, the predecessor
# (which lacks them) passes nothing. Add a case with a new name; never change
# an existing one except under the defect exception of §3.2.

archive_case <- function(fit, new, predict = list(default = list()), details = FALSE,
                         new_options = list(fit = list(), predict = list())) {
  list(fit = fit, new = new, predict = predict, details = details, new_options = new_options)
}

archive_cases <- function() {
  library(vennabers)
  # Fixed generators with an explicit RNG kind; the scores are rounded so that
  # every kernel meets tied scores.
  set.seed(20261027, kind = "Mersenne-Twister", normal.kind = "Inversion", sample.kind = "Rejection")
  n <- 120L
  p <- round(stats::runif(n), 2)
  y <- stats::runif(n) < p
  classes <- c("a", "b", "c")
  pm <- matrix(round(stats::runif(3L * n), 2) + .01, n, dimnames = list(NULL, classes))
  pm <- pm / rowSums(pm)
  ym <- factor(classes[apply(pm + matrix(stats::runif(3L * n, 0, .6), n), 1L, which.max)], classes)
  x <- round(stats::rnorm(n), 2)
  truth <- 3 + x + stats::rnorm(n, sd = .5)
  fold <- rep(1:4, length.out = n)
  ids <- as.character(1:4)

  # New scores include both ends, ties with calibration scores and new values.
  new_p <- c(0, .005, p[1:3], .5, .995, 1)
  new_pm <- rbind(pm[1:3, ], c(1, 0, 0), c(1, 1, 1) / 3)
  new_x <- c(min(x) - 1, x[1:3], 0, max(x) + 1)
  per_fold <- function(values) matrix(rep(values, 4L), length(values), dimnames = list(NULL, ids))
  per_fold_matrix <- function(values) stats::setNames(rep(list(values), 4L), ids)

  # Drawn after everything above, so that the older cases keep their data.
  full <- archive_full_data()

  probability <- list(log = list(), brier = list(loss = "brier"), class = list(type = "class"))
  cross_probability <- c(probability, list(details = list(type = "details")))
  regression <- list(default = list())
  cross_regression <- list(default = list(), details = list(type = "details"))

  list(
    binary_inductive = archive_case(function(...) venn_abers(y, p, ...), new_p, probability),
    binary_inductive_precision = archive_case(function(...) venn_abers(y, p, precision = 1, ...), new_p, probability),
    binary_cross = archive_case(function(...) cross_venn_abers(y, p, fold, ...), per_fold(new_p), cross_probability),
    binary_cross_precision = archive_case(function(...) cross_venn_abers(y, p, fold, precision = 1, ...),
      per_fold(new_p), cross_probability),
    ovo_inductive = archive_case(function(...) venn_abers(ym, pm, ...), new_pm, cross_probability),
    ovr_inductive = archive_case(function(...) venn_abers(ym, pm, method = "ovr", ...), new_pm, cross_probability),
    ovo_inductive_precision = archive_case(function(...) venn_abers(ym, pm, precision = 1, ...),
      new_pm, cross_probability),
    ovr_inductive_precision = archive_case(function(...) venn_abers(ym, pm, precision = 1, method = "ovr", ...),
      new_pm, cross_probability),
    ovo_cross = archive_case(function(...) cross_venn_abers(ym, pm, fold, ...), per_fold_matrix(new_pm),
      cross_probability),
    ovr_cross = archive_case(function(...) cross_venn_abers(ym, pm, fold, method = "ovr", ...),
      per_fold_matrix(new_pm), cross_probability),
    ovo_cross_precision = archive_case(function(...) cross_venn_abers(ym, pm, fold, precision = 1, ...),
      per_fold_matrix(new_pm), cross_probability),
    ovr_cross_precision = archive_case(function(...) cross_venn_abers(ym, pm, fold, precision = 1, method = "ovr", ...),
      per_fold_matrix(new_pm), cross_probability),
    ivar = archive_case(function(...) venn_abers_regression(truth, x, ...), new_x, regression),
    ivar_m = archive_case(function(...) venn_abers_regression(truth, x, m = 5, ...), new_x, regression),
    ivar_epsilon = archive_case(function(...) venn_abers_regression(truth, x, epsilon = .1, ...), new_x, regression),
    cvar = archive_case(function(...) cross_venn_abers_regression(truth, x, fold, ...), per_fold(new_x),
      cross_regression),
    cvar_m = archive_case(function(...) cross_venn_abers_regression(truth, x, fold, m = 3, ...), per_fold(new_x),
      cross_regression),
    cvar_epsilon = archive_case(function(...) cross_venn_abers_regression(truth, x, fold, epsilon = .1, ...),
      per_fold(new_x), cross_regression),
    # Row sums overflow here, so .regression_mean_rows() takes its scalar fallback.
    cvar_overflow = archive_case(function(...) cross_venn_abers_regression(truth * 2e307, x, fold, ...),
      per_fold(new_x), cross_regression),
    workflow_binary = archive_workflow_case("binary", p, y, x, truth, pm, ym, method = "inductive"),
    workflow_ovo = archive_workflow_case("ovo", p, y, x, truth, pm, ym, method = "cross", precision = 1),
    workflow_ovr = archive_workflow_case("ovr", p, y, x, truth, pm, ym, method = "inductive"),
    workflow_regression = archive_workflow_case("regression", p, y, x, truth, pm, ym, method = "cross", m = 3),
    # The full model and the averaging of a postprocessing ensemble. A plan
    # function fixes the inner folds for Q and for all rows alike.
    workflow_regression_full_ensemble = archive_workflow_case("regression", p, y, x, truth, pm, ym, method = "cross",
      prediction_model = "full", postprocessing = list(method = "isotonic_numeric", strategy = "ensemble",
                                                       splits = function(data) archive_folds(data, 3L))),
    workflow_pairwise = archive_pairwise_case(full$multiclass),
    workflow_tuned = archive_tuned_case(full$regression),
    workflow_tailor = archive_tailor_case(full$binary),
    workflow_frozen = archive_frozen_case(full$binary),
    workflow_sigmoid_probability = archive_sigmoid_case(full$multiclass, "probability", classification = "ovo",
      model_training = "pairwise", postprocessing = list(strategy = "ensemble", v = 2L)),
    workflow_sigmoid_link = archive_sigmoid_case(full$binary, "glm_link", method = "cross", v = 3L,
      prediction_model = "full", postprocessing = list(strategy = "holdout", prop = .4)))
}

# A fixed fold plan: the rows of `data` go to the `v` folds in turn.
archive_folds <- function(data, v) {
  rows <- seq_len(nrow(data))
  held <- split(rows, rep(seq_len(v), length.out = length(rows)))
  rsample::manual_rset(lapply(held, function(h) {
    rsample::make_splits(list(analysis = setdiff(rows, h), assessment = h), data)
  }), paste0("Fold", seq_len(v)))
}

# A workflow case starts where the engine hands over its scores: a
# model_adapter() returns the fixed score columns as they are, and explicit
# splits fix the fold assignment. Engine fits and dependencies stay outside
# the comparison (§3.2); everything from the scores on is vennabers.
archive_workflow_case <- function(target, p, y, x, truth, pm, ym, method, ...) {
  rows <- seq_along(p)
  data <- switch(target,
    binary = data.frame(s = p, truth = factor(ifelse(y, "yes", "no"), c("yes", "no"))),
    regression = data.frame(s = x, truth = truth),
    data.frame(sa = pm[, "a"], sb = pm[, "b"], sc = pm[, "c"], truth = ym))
  fit_data <- data[rows <= 100L, ]
  new_data <- data[rows > 100L, setdiff(names(data), "truth"), drop = FALSE]
  adapter <- if (target == "regression") {
    model_adapter("regression", fit = function(x, y) NULL, predict = function(object, new_data) new_data$s)
  } else if (target == "binary") {
    model_adapter("classification", fit = function(x, y) levels(y),
      predict = function(object, new_data) matrix(c(new_data$s, 1 - new_data$s), ncol = 2L,
                                                  dimnames = list(NULL, object)))
  } else {
    model_adapter("classification", fit = function(x, y) levels(y),
      predict = function(object, new_data) matrix(as.matrix(new_data[c("sa", "sb", "sc")]), ncol = 3L,
                                                  dimnames = list(NULL, object)))
  }
  base <- workflows::workflow() |>
    workflows::add_formula(stats::reformulate(setdiff(names(data), "truth"), "truth")) |>
    workflows::add_model(adapter)
  splits <- if (method == "cross") {
    archive_folds(fit_data, 4L)
  } else {
    rsample::make_splits(list(analysis = 1:70, assessment = 71:100), fit_data)
  }
  options <- c(list(method = method, splits = splits), list(...),
               if (target %in% c("ovo", "ovr")) list(classification = target))
  predict <- if (target == "regression") list(numeric = list(type = "numeric")) else
    list(prob = list(type = "prob"), brier = list(type = "prob", loss = "brier"), class = list(type = "class"))
  archive_case(function(...) {
    generics::fit(do.call(calibrated_workflow, c(list(base, "truth"), options, list(...))), fit_data)
  }, new_data, predict, details = TRUE)
}

# The cases below start from a full workflow fit instead: vennabers makes
# the splits from a seed, runs recipes and engines, tunes and postprocesses.
# Both versions use the same installed dependencies, and the engines
# (stats::glm() and stats::lm()) draw no random numbers, so a difference still
# comes from vennabers.
archive_full_data <- function(n = 240L) {
  x <- round(stats::rnorm(n), 2)
  s <- round(stats::runif(n), 2)
  noise <- stats::rnorm(n)
  outcomes <- list(
    binary = factor(ifelse(x + s + noise > .5, "yes", "no"), c("yes", "no")),
    multiclass = cut(x + s + noise, c(-Inf, 0, 1, Inf), c("a", "b", "c")),
    regression = 3 + x - x^2 / 2 + s + noise / 2)
  lapply(outcomes, function(truth) data.frame(x = x, s = s, truth = truth))
}
archive_fit_rows <- function(data) data[1:200, ]
archive_new_rows <- function(data) data[201:240, c("x", "s")]
archive_probabilities <- list(prob = list(type = "prob"), brier = list(type = "prob", loss = "brier"),
                              class = list(type = "class"))

# Pairwise OvO with a full model. The recipe is retargeted to each class pair;
# its blueprint is not the default one, so losing it changes the stored fields.
archive_pairwise_case <- function(data) {
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ ., data) |> recipes::step_normalize(recipes::all_numeric_predictors()),
      blueprint = hardhat::default_recipe_blueprint(allow_novel_levels = TRUE)) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  archive_case(function(...) {
    generics::fit(calibrated_workflow(base, "truth", classification = "ovo", model_training = "pairwise",
      method = "cross", v = 3L, prediction_model = "full", seed = 177, ...), archive_fit_rows(data))
  }, archive_new_rows(data), archive_probabilities, details = TRUE)
}

# Both searches in one fit: Bayes chooses the degree of a recipe step, Grid the
# moderation `m`. The degree is a whole number, so the last bits of the
# Gaussian process behind Bayes do not reach the result.
archive_tuned_case <- function(data) {
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ ., data) |> recipes::step_poly(x, degree = tune::tune("degree"))) |>
    workflows::add_model(parsnip::linear_reg(engine = "lm"))
  folds <- function(data) archive_folds(data, 2L)
  tuning <- list(strategy = "joint", selection_prop = .4,
    model = list(method = "bayes", initial = 2L, iter = 1L, resamples = folds,
                 param_info = dials::parameters(list(degree = dials::degree_int(c(1L, 5L))))),
    calibration = list(method = "grid", grid = data.frame(m = c(1, 2)), resamples = folds))
  archive_case(function(...) {
    generics::fit(calibrated_workflow(base, "truth", calibration_prop = .3, m = tune::tune("m"), tuning = tuning,
      seed = 177, ...), archive_fit_rows(data))
  }, archive_new_rows(data), list(numeric = list(type = "numeric")), details = TRUE)
}

# A Tailor supplied with the base workflow learns on a holdout of each fold.
archive_tailor_case <- function(data) {
  base <- workflows::workflow() |>
    workflows::add_formula(truth ~ x + s) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm")) |>
    workflows::add_tailor(archive_logistic_tailor())
  archive_case(function(...) {
    generics::fit(calibrated_workflow(base, "truth", method = "cross", v = 3L, seed = 177,
      postprocessing = list(method = "tailor_logistic", strategy = "holdout", prop = .4), ...), archive_fit_rows(data))
  }, archive_new_rows(data), archive_probabilities, details = TRUE)
}

archive_logistic_tailor <- function() {
  tailor::tailor() |> tailor::adjust_probability_calibration(method = "logistic", smooth = FALSE)
}

# A fitted workflow with a trained recipe and Tailor, adopted unchanged.
archive_frozen_case <- function(data) {
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ ., data) |> recipes::step_normalize(recipes::all_numeric_predictors())) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm")) |>
    workflows::add_tailor(archive_logistic_tailor())
  archive_case(function(...) {
    fitted <- generics::fit(base, data[1:80, ], data_calibration = data[81:130, ])
    calibrate_workflow(fitted, data[131:200, ], "truth", ...)
  }, archive_new_rows(data), archive_probabilities, details = TRUE)
}

# Sigmoid postprocessing on each of the inputs that 1.1.0 knows.
archive_sigmoid_case <- function(data, input, postprocessing, ...) {
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ ., data) |> recipes::step_normalize(recipes::all_numeric_predictors())) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  options <- list(..., postprocessing = c(list(method = "sigmoid", sigmoid_input = input), postprocessing))
  archive_case(function(...) {
    generics::fit(do.call(calibrated_workflow, c(list(base, "truth", seed = 177), options, list(...))),
      archive_fit_rows(data))
  }, archive_new_rows(data), archive_probabilities, details = TRUE)
}
