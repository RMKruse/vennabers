# Objects saved with an earlier 1.x release keep working (RELEASE-ROADMAP-1.x.md
# §5). Run from the repository root:
#   Rscript --vanilla tools/saved-fits.R <previous-lib> <candidate-lib> <deps-lib> <new-temporary-out-dir>
# A fresh process of the previous release saves the fits of migration-v09.R and
# some unfitted specifications, with their predictions, details, tuning records
# and printed output. A fresh candidate process reads them and must reproduce
# all of it exactly; the specifications are fitted there first.
saved_fits_output <- function(case) {
  if (!is.null(case$data)) case$object <- withr::with_seed(1, generics::fit(case$object, case$data))
  c(migration_prediction(case), list(printed = utils::capture.output(print(case$object))))
}

saved_fits_specifications <- function() {
  d <- withr::with_seed(8, {
    x <- stats::rnorm(300)
    data.frame(x = x, z = stats::rnorm(300), truth = factor(ifelse(stats::runif(300) < stats::plogis(x), "yes", "no")))
  })
  base <- function(model) workflows::workflow() |> workflows::add_formula(truth ~ x + z) |> workflows::add_model(model)
  glm <- parsnip::logistic_reg(engine = "glm")
  case <- function(...) list(object = calibrated_workflow(..., outcome = "truth", seed = 11), data = d,
                             new = d[1:5, c("x", "z")], type = "prob")
  list(specification_inductive = case(base(glm)),
       specification_cross_full = case(base(glm), method = "cross", v = 3, prediction_model = "full"),
       specification_sigmoid = case(base(glm), postprocessing = list(method = "sigmoid", strategy = "holdout",
                                                                      prop = .3, sigmoid_input = "glm_link")))
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  source(file.path("tools", "migration-v09.R"))
  if (args[[1L]] %in% c("save", "read")) {
    library(vennabers)
    file <- file.path(args[[2L]], "saved.rds")
    if (args[[1L]] == "save") {
      cases <- c(migration_cases(), saved_fits_specifications())
      saveRDS(list(version = format(utils::packageVersion("vennabers")), cases = cases,
                   outputs = lapply(cases, saved_fits_output)), file)
    } else {
      library(workflows) # As for every saved workflow: predict() dispatches on its class.
      saved <- readRDS(file)
      result <- do.call(rbind, lapply(names(saved$cases), function(name) {
        now <- tryCatch(saved_fits_output(saved$cases[[name]]), error = function(e) list(error = conditionMessage(e)))
        before <- saved$outputs[[name]]
        same <- vapply(names(before), function(part) identical(before[[part]], now[[part]]), NA)
        data.frame(case = name, saved_with = saved$version, identical = all(same) && is.null(now$error),
                   different = paste(c(names(before)[!same], now$error), collapse = "; "))
      }))
      print(result, row.names = FALSE)
      cat("Read with vennabers", format(utils::packageVersion("vennabers")), "\n")
      if (!all(result$identical)) quit(status = 1L)
    }
  } else {
    stopifnot(length(args) == 4L, dir.create(args[[4L]], recursive = TRUE))
    libs <- normalizePath(args[1:3])
    for (step in c("save", "read")) {
      lib <- paste(c(libs[[if (step == "save") 1L else 2L]], libs[[3L]]), collapse = .Platform$path.sep)
      status <- system2(file.path(R.home("bin"), "Rscript"),
        c("--vanilla", "tools/saved-fits.R", step, shQuote(normalizePath(args[[4L]]))), env = paste0("R_LIBS=", lib))
      if (status != 0L) quit(status = 1L)
    }
  }
}
