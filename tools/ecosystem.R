# Case weights and the tailor components with workflowsets, racing (finetune)
# and a real XGBoost model. None of these packages is in Suggests, so this runs
# outside the package tests and R CMD check. Run from the repository root:
#   Rscript --vanilla tools/ecosystem.R [<candidate-lib>] [<ecosystem-lib>]
# Both libraries are optional and are put before the site library. The second
# one holds workflowsets, finetune, xgboost, lme4 and BradleyTerry2; the last
# two do the statistics of the races.
#
# Every row has a weight of its own, so the weights of a fit name its rows. All
# expected values come from plain parsnip fits and the manual functions of
# vennabers. stacks is not tested.

libraries <- commandArgs(trailingOnly = TRUE)
if (length(libraries)) .libPaths(c(normalizePath(libraries, mustWork = TRUE), .libPaths()))
suppressPackageStartupMessages(library(vennabers))
outside <- c("workflowsets", "finetune", "xgboost", "lme4", "BradleyTerry2")
used <- c("vennabers", outside, "tune", "tailor", "parsnip", "workflows", "rsample", "recipes", "yardstick", "testthat")
for (package in used) if (!requireNamespace(package, quietly = TRUE)) stop("Missing package: ", package)
cat(R.version.string, "|", R.version$platform, "\n")
cat(paste(used, vapply(used, function(p) as.character(utils::packageVersion(p)), ""), collapse = ", "), "\n")
cat("vennabers from", find.package("vennabers"), "\n\n")
passed <- function(...) cat("ok   ", ..., "\n", sep = "")

fields <- c("Depends", "Imports", "LinkingTo", "Suggests", "Enhances")
declared <- unlist(utils::packageDescription("vennabers", fields = fields))
declared <- sub("[[:space:](].*", "", trimws(unlist(strsplit(declared[!is.na(declared)], ","))))
stopifnot("parsnip" %in% declared, !c(outside, "stacks") %in% declared)
passed("DESCRIPTION names none of ", toString(c(outside, "stacks")))

# Data, base workflows and resamples ------------------------------------------

set.seed(189)
n <- 480L
draws <- data.frame(x = stats::rnorm(n), z = stats::rnorm(n))
weighted <- function(d) {
  d$w <- hardhat::importance_weights(stats::runif(n, 0, 3))
  stopifnot(!anyDuplicated(as.double(d$w)), !anyDuplicated(d$x))
  d
}
classes <- factor(rep(c("a", "b", "c"), n / 3L))
data <- list(
  binary = weighted(transform(draws, y = factor(ifelse(stats::runif(n) < stats::plogis(x - z / 2), "yes", "no"),
                                                levels = c("yes", "no")))),
  multiclass = weighted(data.frame(x = 1.5 * draws$x + c(-1, 1, -1)[classes], z = 1.5 * draws$z + c(-1, -1, 1)[classes],
                                   y = classes)),
  regression = weighted(transform(draws, y = 2 * x + sin(3 * z) + stats::rnorm(n, sd = .5))))
folds <- list(binary = rsample::vfold_cv(data$binary, v = 5L, strata = "y"),
              multiclass = rsample::vfold_cv(data$multiclass, v = 5L, strata = "y"),
              regression = rsample::vfold_cv(data$regression, v = 5L))
proper <- yardstick::metric_set(yardstick::brier_class, yardstick::mn_log_loss)
metrics <- list(binary = proper, multiclass = proper, regression = yardstick::metric_set(yardstick::rmse, yardstick::mae))

base <- function(model, preprocessor = y ~ x + z) {
  workflow <- workflows::workflow()
  workflow <- if (inherits(preprocessor, "recipe")) workflows::add_recipe(workflow, preprocessor) else
    workflows::add_formula(workflow, preprocessor)
  workflows::add_model(workflow, model)
}
boosted <- function(mode, ...) {
  parsnip::set_engine(parsnip::boost_tree(mode, trees = 20L, ...), "xgboost", nthread = 1L)
}
with_weights <- function(workflow) workflows::add_case_weights(workflow, w)
calibrated <- function(workflow, ...) with_weights(calibrated_workflow(workflow, "y", ..., seed = 1L))
with_step <- function(workflow, step) with_weights(workflows::add_tailor(workflow, step(tailor::tailor())))

# glm warns about non-integer successes in every weighted fit; nothing else may
# be reported.
quiet <- function(expr) {
  withCallingHandlers(suppressMessages(expr), warning = function(w) {
    if (grepl("non-integer #successes", conditionMessage(w), fixed = TRUE)) invokeRestart("muffleWarning")
  })
}
no_notes <- function(result) {
  notes <- tune::collect_notes(result)$note
  notes <- notes[!grepl("non-integer #successes", notes, fixed = TRUE)]
  if (length(notes)) stop("Unexpected notes: ", paste(unique(notes), collapse = "\n"))
}
point_columns <- function(predictions) {
  columns <- grep("^\\.pred($|_)", names(predictions), value = TRUE)
  as.matrix(predictions[setdiff(columns, c(".pred_class", ".pred_va_lower", ".pred_va_upper"))])
}
close_to <- function(actual, expected) {
  stopifnot(identical(dim(actual), dim(expected)), identical(colnames(actual), colnames(expected)), !anyNA(actual),
            max(abs(actual - expected)) < 1e-8)
}
fails_with <- function(expr, message) {
  text <- tryCatch({ suppressWarnings(quiet(expr)); "no error" }, error = conditionMessage)
  grepl(message, text, fixed = TRUE)
}

# The calculation outside the package -----------------------------------------

# Venn-Abers on the scores that a plain fitted model gives the rows C.
manual <- function(model, calibration, new_data, method) {
  score <- function(d) {
    type <- if (is.factor(calibration$y)) "prob" else "numeric"
    point_columns(stats::predict(model, d[c("x", "z")], type = type))
  }
  held <- score(calibration)
  new <- score(new_data)
  if (!is.factor(calibration$y)) {
    return(cbind(.pred = stats::predict(venn_abers_regression(calibration$y, held[, 1L]), new[, 1L])$prediction))
  }
  labels <- levels(calibration$y)
  if (length(labels) == 2L) {
    event <- stats::predict(venn_abers(calibration$y == labels[1L], unname(held[, 1L])), unname(new[, 1L]))$probability
    values <- cbind(event, 1 - event)
  } else {
    colnames(held) <- colnames(new) <- labels
    values <- stats::predict(venn_abers(calibration$y, held, method = method), new)
  }
  colnames(values) <- paste0(".pred_", labels)
  values
}
weighted_model <- function(workflow, rows, d) quiet(parsnip::fit(with_weights(workflow), d[rows, ]))

# Runs `expr` and stores in every booster the rows it was trained on, after a
# check of the weights that came with them.
recording <- function(expr, d) {
  original <- parsnip::xgb_train
  testthat::with_mocked_bindings(force(expr), xgb_train = function(x, y, weights = NULL, ...) {
    rows <- match(x[, "x"], d$x)
    stopifnot(!anyNA(rows), identical(as.double(weights), as.double(d$w)[rows]), identical(colnames(x), c("x", "z")))
    booster <- original(x, y, weights = weights, ...)
    attr(booster, "rows") <- rows
    booster
  }, .package = "parsnip")
}
rows_of <- function(fitted, d) {
  engine <- workflows::extract_fit_engine(fitted)
  # Only glm keeps its weights.
  if (inherits(engine, "glm")) match(unname(engine$prior.weights), as.double(d$w)) else attr(engine, "rows")
}

# Weighted calibrated workflows -----------------------------------------------

# Inductive with one shared model, trained on the analysis rows of its split and
# calibrated on the others.
check_calibrated <- function(case, d, workflow, ..., method = "ovo") {
  fitted <- quiet(parsnip::fit(calibrated(workflow, ...), d))
  rows <- workflows::extract_fit_engine(fitted)$folds$Inductive1
  expected <- function(d) manual(weighted_model(workflow, rows$analysis, d), d[rows$assessment, ], new_data, method)
  type <- if (is.factor(d$y)) "prob" else "numeric"
  close_to(point_columns(stats::predict(fitted, new_data, type = type)), expected(d))
  # The weights matter in this case.
  stopifnot(max(abs(expected(transform(d, w = hardhat::importance_weights(rep(1, n)))) - expected(d))) > 1e-3)
  passed(case, ": equal to a plain weighted fit with the manual functions")
}
new_data <- data$multiclass[seq_len(60L), c("x", "z")] + .1
xgboost <- list(binary = base(boosted("classification")), multiclass = base(boosted("classification")),
                regression = base(boosted("regression")))
check_calibrated("calibrated XGBoost, binary", data$binary, xgboost$binary)
check_calibrated("calibrated XGBoost, OvO", data$multiclass, xgboost$multiclass, classification = "ovo")
check_calibrated("calibrated XGBoost, OvR", data$multiclass, xgboost$multiclass, classification = "ovr", method = "ovr")
check_calibrated("calibrated XGBoost, regression", data$regression, xgboost$regression)

# Pairwise with Cross: a matched fit keeps the models of the folds, a full one
# the model of all rows of the pair.
for (kept in c("matched", "full")) {
  fitted <- recording(quiet(parsnip::fit(calibrated(xgboost$multiclass, classification = "ovo", method = "cross", v = 2L,
    model_training = "pairwise", prediction_model = kept), data$multiclass)), data$multiclass)
  pairs <- workflows::extract_fit_engine(fitted)$pair_models
  stopifnot(length(pairs) == 3L)
  for (pair in pairs) {
    planned <- if (kept == "full") list(pair$rows) else lapply(pair$folds, function(fold) pair$rows[fold$analysis])
    stopifnot(identical(unname(lapply(pair$models, rows_of)), unname(planned)))
  }
  passed("calibrated XGBoost, pairwise Cross, ", kept, ": every model learned with the weights of its rows")
}

# Searches inside a weighted calibrated workflow -------------------------------

# recording() checks that every booster of a search learns with the weights of
# its rows and never sees the weight column. The search is over `tree_depth`,
# because of the defect with `trees` named under "Known limits".
depths <- c(1L, 3L)
tree <- function(depth) base(boosted("classification", tree_depth = depth))
# The first three quarters of the local rows train and the others calibrate.
ordered_split <- function(d) rsample::make_splits(list(analysis = seq_len(nrow(d) * 3 / 4),
                                                       assessment = seq(floor(nrow(d) * 3 / 4) + 1, nrow(d))), d)
halves <- function(d) withr::with_seed(191, rsample::vfold_cv(d, v = 2L))
log_loss <- function(points, truth) -mean(log(points[cbind(seq_along(truth), as.integer(truth))]))
search_depth <- function(d, strategy, ...) {
  model <- list(method = "grid", grid = data.frame(tree_depth = depths))
  pairwise <- identical(list(...)$model_training, "pairwise")
  tuning <- if (strategy == "joint" && pairwise) list(joint_resamples = halves) else NULL
  if (is.null(tuning)) model$resamples <- halves
  tuning <- c(list(strategy = strategy, model = model), tuning)
  fitted <- recording(quiet(parsnip::fit(calibrated(base(boosted("classification", tree_depth = tune::tune())), splits = ordered_split, tuning = tuning, ...), d)), d)
  list(state = workflows::extract_fit_engine(fitted), tuning = venn_abers_tuning(fitted))
}
# `score` gives the points of one depth for the rows `test` after learning from
# the rows `train`, without the search.
same_scores <- function(search, candidates, d, score) {
  for (i in seq_along(candidates)) for (j in seq_along(search$resamples)) {
    part <- search$resamples[[j]]
    test <- d[part$assessment, ]
    expected <- log_loss(score(d[part$analysis, ], test, depths[i]), test$y)
    stopifnot(abs(search$scores[[candidates[i]]][[j]] - expected) < 1e-6)
  }
}
plain_score <- function(train, test, depth) {
  point_columns(stats::predict(weighted_model(tree(depth), seq_len(nrow(train)), train), test[c("x", "z")], type = "prob"))
}
d <- data$multiclass
training <- d[seq_len(n * 3L / 4L), ]
found <- search_depth(d, "two_stage", classification = "ovo")
same_scores(found$tuning$models$Inductive1, 1:2, training, plain_score)
passed("search over tree_depth, OvO, two_stage: scores of plain weighted XGBoost models")
found <- search_depth(d, "two_stage", classification = "ovo", model_training = "pairwise")
for (pair in found$state$pair_models) {
  local <- droplevels(d[pair$rows, ])
  same_scores(found$tuning$models[[pair$pair_id]]$Inductive1, 1:2, local[pair$folds$Inductive1$analysis, ], plain_score)
}
passed("search over tree_depth, pairwise, two_stage: scores of plain weighted XGBoost models of each pair")
for (training_kind in c("shared", "pairwise")) {
  options <- list(classification = "ovo", model_training = training_kind)
  found <- do.call(search_depth, c(list(d, "joint"), options))
  fixed_score <- function(train, test, depth) {
    fixed <- do.call(calibrated, c(list(tree(depth), splits = ordered_split), options))
    point_columns(stats::predict(quiet(parsnip::fit(fixed, train)), test[c("x", "z")], type = "prob"))
  }
  if (training_kind == "shared") same_scores(found$tuning$models$Inductive1, 1:2, training, fixed_score) else {
    # Of the eight combinations, the first and the last have one depth for all pairs.
    same_scores(found$tuning$joint, c(1L, 8L), d, fixed_score)
    stopifnot(found$tuning$joint$cost$observed_base_fits == 12L, found$tuning$joint$budget$reused_base_fits == 36L)
  }
  passed("search over tree_depth, ", training_kind, ", joint: scores of fixed calibrated fits with the same weights")
}

# Calibrated workflows in a workflow set ---------------------------------------

# In a workflow set a calibrated workflow predicts what its own fits predict.
check_mapped <- function(case, set, id) {
  workflow <- workflowsets::extract_workflow(set, id)
  result <- workflowsets::extract_workflow_set_result(set, id)
  no_notes(result)
  stopifnot(nrow(result) == 5L)
  for (i in seq_len(nrow(result))) {
    split <- result$splits[[i]]
    new <- rsample::assessment(split)
    direct <- quiet(parsnip::fit(workflow, rsample::analysis(split)))
    stopifnot(identical(result$.predictions[[i]]$.row, rsample::complement(split)))
    close_to(point_columns(result$.predictions[[i]]),
             point_columns(stats::predict(direct, new, type = if (is.factor(new$y)) "prob" else "numeric")))
  }
  passed(case, ": ", id, " workflow equals its own fits")
}
cross <- workflowsets::as_workflow_set(
  glm = calibrated(base(parsnip::logistic_reg())),
  xgboost = calibrated(xgboost$binary, method = "cross", v = 3L, prediction_model = "full"),
  sigmoid = calibrated(xgboost$binary, postprocessing = list(method = "sigmoid", sigmoid_input = "probability",
                                                            strategy = "holdout", prop = .3)))
cross <- quiet(workflowsets::workflow_map(cross, "fit_resamples", resamples = folds$binary, seed = 189, metrics = proper,
                                          control = tune::control_resamples(save_pred = TRUE, save_workflow = TRUE)))
for (id in cross$wflow_id) check_mapped("workflow_map(\"fit_resamples\"), binary", cross, id)

# fit_best() has nothing to finalize in a calibrated workflow, so it is fit() on
# all rows. In a set it takes the best workflow.
same_fit <- function(actual, id) {
  direct <- quiet(parsnip::fit(workflowsets::extract_workflow(cross, id), data$binary))
  stopifnot(identical(venn_abers_details(actual, new_data), venn_abers_details(direct, new_data)))
}
for (id in cross$wflow_id) same_fit(quiet(tune::fit_best(workflowsets::extract_workflow_set_result(cross, id))), id)
passed("tune::fit_best() equals fit() for the calibrated workflows ", toString(cross$wflow_id))
best <- workflowsets::rank_results(cross, rank_metric = "brier_class", select_best = TRUE)$wflow_id[1L]
# workflowsets 1.1.1 finds select_best() only if tune is attached, for every set.
suppressPackageStartupMessages(library(tune))
same_fit(quiet(workflowsets::fit_best(cross, metric = "brier_class")), best)
detach("package:tune")
passed("workflowsets::fit_best() fits the best calibrated workflow of the set, ", best)

# Racing and workflow sets with a component -----------------------------------

# Every candidate is calculated again in every resample: a plain weighted fit on
# the rows B it learned from, and the manual functions on the rows C that tune
# held back from the same analysis set.
check_component <- function(case, result, d, method = "ovo") {
  no_notes(result)
  stopifnot(nrow(result) == 5L)
  for (i in seq_len(nrow(result))) {
    split <- result$splits[[i]]
    extracts <- result$.extracts[[i]]
    for (j in seq_len(nrow(extracts))) {
      fitted <- extracts$.extracts[[j]]
      predictions <- result$.predictions[[i]]
      predictions <- predictions[predictions$.config == extracts$.config[[j]], ]
      trained <- rows_of(fitted, d)
      held <- setdiff(split$in_id, trained)
      stopifnot(!anyNA(trained), trained %in% split$in_id, length(held) > 20L,
                identical(predictions$.row, rsample::complement(split)))
      model <- weighted_model(workflows::remove_case_weights(workflows::remove_tailor(fitted)), trained, d)
      close_to(point_columns(predictions), manual(model, d[held, ], d[predictions$.row, ], method))
    }
  }
  # A race drops candidates, but at least one of them saw every resample.
  seen <- table(unlist(lapply(result$.extracts, `[[`, ".config")))
  stopifnot(length(seen) > 1L, any(seen == nrow(result)))
  passed(case, ": ", sum(seen), " fits of ", length(seen), " candidates equal the calculation, ",
         sum(seen == nrow(result)), " candidates in all resamples")
}

race <- finetune::control_race(save_pred = TRUE, save_workflow = TRUE, extract = identity)
components <- list(
  binary = with_step(base(parsnip::logistic_reg(),
    recipes::step_poly(recipes::recipe(y ~ x + z + w, data$binary), x, degree = tune::tune())), adjust_venn_abers_probability),
  multiclass = with_step(base(boosted("classification", tree_depth = tune::tune(), learn_rate = tune::tune())),
                         adjust_venn_abers_probability),
  regression = with_step(base(boosted("regression", tree_depth = tune::tune())), adjust_venn_abers_numeric))
grids <- list(binary = data.frame(degree = 1:4),
              multiclass = data.frame(tree_depth = c(1L, 2L, 4L, 6L), learn_rate = c(.3, .1, .3, .01)),
              regression = data.frame(tree_depth = 1:4))
calibrations <- list(
  binary = calibrated(xgboost$binary), multiclass = calibrated(xgboost$multiclass, classification = "ovo"),
  regression = calibrated(xgboost$regression))

# Alone, and in a set with a calibrated workflow. workflow_map() races the
# component and resamples the calibrated workflow, which has nothing to tune.
raced <- list()
for (outcome in names(data)) {
  d <- data[[outcome]]
  set <- workflowsets::as_workflow_set(component = components[[outcome]], calibrated = calibrations[[outcome]])
  options <- list(resamples = folds[[outcome]], grid = grids[[outcome]], metrics = metrics[[outcome]], control = race)
  for (fun in c("tune_race_anova", "tune_race_win_loss")) {
    set.seed(190)
    raced[[outcome]] <- recording(quiet(do.call(getExportedValue("finetune", fun), c(list(components[[outcome]]), options))), d)
    check_component(paste0(fun, "(), ", outcome), raced[[outcome]], d)
    mapped <- recording(quiet(do.call(workflowsets::workflow_map, c(list(set, fun, seed = 190), options))), d)
    case <- paste0("workflow_map(\"", fun, "\"), ", outcome)
    check_component(case, workflowsets::extract_workflow_set_result(mapped, "component"), d)
    check_mapped(case, mapped, "calibrated")
    ranked <- workflowsets::rank_results(mapped, select_best = TRUE)
    stopifnot(setequal(ranked$wflow_id, set$wflow_id), ranked$n == 5L, is.finite(ranked$mean))
  }
}

# From a race to a final model ------------------------------------------------

for (outcome in names(data)) {
  d <- data[[outcome]]
  best <- tune::select_best(raced[[outcome]], metric = attr(metrics[[outcome]], "metrics") |> names() |> utils::head(1L))
  final <- tune::finalize_workflow(components[[outcome]], best)
  bare <- workflows::remove_case_weights(workflows::remove_tailor(final))
  learn <- seq_len(n) %% 4L != 0L
  fitted <- quiet(parsnip::fit(final, d[learn, ], data_calibration = d[!learn, ]))
  close_to(point_columns(stats::predict(fitted, new_data, type = if (is.factor(d$y)) "prob" else "numeric")),
           manual(weighted_model(bare, which(learn), d), d[!learn, ], new_data, "ovo"))
  last <- quiet(tune::last_fit(final, rsample::initial_split(d), metrics = metrics[[outcome]]))
  no_notes(last)
  stopifnot(is.finite(tune::collect_metrics(last)$.estimate))
  passed("winner of the race, ", outcome, ": fit(data_calibration = ) and last_fit() work")
  # The weights move from the base workflow to the calibrated one.
  stopifnot(fails_with(calibrated(with_weights(bare)), "The base workflow must not carry case weights"))
  do.call(check_calibrated, c(list(paste0("winner of the race, ", outcome, ", in calibrated_workflow()"), d, bare),
                              if (outcome == "multiclass") list(classification = "ovo")))
}

# Known limits ----------------------------------------------------------------

# Documented in vignettes/tuning.Rmd, "Workflow sets and racing". They do not
# fail this check, so that a repair elsewhere does not break it. "CHANGED" means
# that the limit is gone or shows another error: change the text there.
limit <- function(text, expr, message) {
  cat(if (fails_with(expr, message)) "limit   " else "CHANGED ", text, "\n", sep = "")
}
cat("\n")
limit("finetune: a race of one workflow without tuning parameters stops",
      finetune::tune_race_win_loss(calibrations$binary, folds$binary, metrics = proper), "n < m")
limit("tune: fit_best() has no calibration set for a tailor calibration",
      tune::fit_best(raced$binary), "`data_calibration`")
# parsnip asks xgboost for one tree too many, so a search over `trees` scores a
# slightly different model than the one it selects.
trees <- function(k) quiet(parsnip::fit(parsnip::set_args(boosted("regression"), trees = k), y ~ x + z, data$regression))
several <- vapply(parsnip::multi_predict(trees(20L), new_data, trees = 3L)$.pred, function(p) p$.pred, 0)
one_more <- isTRUE(all.equal(several, stats::predict(trees(4L), new_data)$.pred))
cat(if (one_more) "limit   " else "CHANGED ", "parsnip: multi_predict(trees = 3) uses 4 trees of an XGBoost model\n", sep = "")

cat("\nAll ecosystem checks passed.\n")
