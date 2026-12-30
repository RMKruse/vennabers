# A weighted search inside an outer resampling gives the same result serially
# and on two fresh workers.

weighted_replay_snapshot <- function(fit, new, schema = NULL) {
  tuning <- vennabers::venn_abers_tuning(fit)
  selection <- function(x) c(x[c("chosen", "selected", "candidates", "scores", "resamples", "steps", "notes", "stop_reason", "cost")],
    list(predictions = tune::collect_predictions(x$native)))
  list(prediction = predict(fit, new, type = "prob"), details = vennabers::venn_abers_details(fit, new),
    models = lapply(tuning$models, selection), calibration = if (!is.null(tuning$calibration)) selection(tuning$calibration),
    note = workflows::extract_fit_engine(fit)$case_weights)
}
environment(weighted_replay_snapshot) <- globalenv() # see helper-snapshots.R

check_weighted_replay <- function(method, strategy) {
  skip_if_no_integration("tune", "yardstick", "future")
  # Enough rows for both classes with positive weight in every nested training set.
  data <- tuned_data(900)[c("x", "z", "truth", "w")]
  recipe <- recipes::recipe(stats::as.formula("truth ~ x + z", env = globalenv()), data[1:3])
  base <- workflows::workflow() |> workflows::add_model(parsnip::logistic_reg(engine = "glm")) |>
    workflows::add_recipe(recipes::step_poly(recipe, x, degree = tune::tune("size")))
  tuning <- list(strategy = strategy, model = size_search(method), calibration = option_search("grid", "loss"), selection_prop = .4)
  spec <- calibrated_workflow(base, "truth", loss = tune::tune("option"), tuning = tuning, seed = 3) |> workflows::add_case_weights(w)
  outer <- withr::with_seed(82, rsample::vfold_cv(data, v = 2))
  saved <- tempfile(fileext = ".rds")
  on.exit(unlink(saved), add = TRUE)
  saveRDS(list(snapshot = weighted_replay_snapshot, replay = list(model = spec, outer = outer, new = data[1:7, 1:2], schema = NULL)), saved)
  # glm warns about non-integer successes, which tune keeps as notes.
  replay <- sub("nrow(tune::collect_notes(parallel)) == 0L", "all(grepl('non-integer #successes', tune::collect_notes(parallel)$note))",
    worker_replay("yardstick::metric_set(yardstick::mn_log_loss)", "vennabers"), fixed = TRUE)
  run_vennabers_process(c(paste0("s <- readRDS(", deparse(saved), ")"), replay,
    "stopifnot(all(vapply(found, function(x) is.list(s$snapshot(x$workflow, r$new)$note), NA)))"), info = paste(method, strategy))
}

testthat::test_that("a weighted Grid search is the same serially and with two outer workers", check_weighted_replay("grid", "joint"))
testthat::test_that("a weighted Bayes search is the same serially and with two outer workers", check_weighted_replay("bayes", "two_stage"))
