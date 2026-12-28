# Small runnable check: Rscript --vanilla tools/test-archive-comparison.R
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
tools <- dirname(normalizePath(script))
source(file.path(tools, "archive-comparison.R"))

# Stored fields keep the data and drop versions, timings, functions and environments.
fit <- list(calibrator = list(knots = c(.1, .4), upper = c(.2, .5, 1)), versions = c(vennabers = "1.0.0"),
            model = list(elapsed = list(elapsed = 0.001), predict = function(x) x, formula = y ~ x),
            cost = list(observed_base_fits = 3L, elapsed_seconds = 0.2))
fields <- archive_fields(fit)
stopifnot(identical(names(fields), c("calibrator", "model", "cost")),
  identical(fields$calibrator, fit$calibrator), identical(fields$cost, list(observed_base_fits = 3L)),
  identical(names(fields$model), c("predict", "formula")),
  identical(fields$model$predict, "<function>"),
  is.null(attr(fields$model$formula, ".Environment")),
  identical(archive_fields(local(y ~ x)), archive_fields(y ~ x)),
  identical(archive_fields(list(e = new.env())), list(e = "<environment>")),
  identical(archive_fields(structure(list(a = 1, versions = "1.0.0"), class = "venn_abers", n = 2L)),
            structure(list(a = 1), class = "venn_abers", n = 2L)))
# So does a formula inside a stored call, as in glm(); the rest of the call counts.
engine_call <- function(formula, data = quote(d[, 1])) as.call(list(quote(stats::glm), formula = formula, data = data))
stopifnot(!identical(engine_call(local(y ~ x)), engine_call(y ~ x)),
  identical(archive_fields(engine_call(local(y ~ x))), archive_fields(engine_call(y ~ x))),
  !identical(archive_fields(engine_call(y ~ x)), archive_fields(engine_call(y ~ z))),
  !identical(archive_fields(engine_call(y ~ x)), archive_fields(engine_call(y ~ x, quote(d[, 2])))))

# A one-ulp change in one stored value is reported with case, output and path.
record <- list(binary = list(predict.log = data.frame(probability = c(.25, 1 / 3)), fields = fields),
               ivar = list(predict.default = data.frame(prediction = 2), print = "<venn_abers_regression>"))
changed <- record
changed$binary$fields$calibrator$upper[2] <- .5 * (1 + .Machine$double.eps)
same <- archive_compare(record, record)
different <- archive_compare(record, changed)
stopifnot(identical(names(same), c("case", "output", "status", "detail")),
  identical(nrow(same), 4L), all(same$status == "identical"), all(is.na(same$detail)),
  identical(different$status, c("identical", "different", "identical", "identical")),
  identical(different$case[different$status != "identical"], "binary"),
  identical(different$output[different$status != "identical"], "fields"),
  identical(different$detail[different$status != "identical"],
            "$calibrator$upper[2]: 0.5 vs 0.50000000000000011"))

# A stored field that only the candidate has is reported as "added", each with
# its path, and does not fail the comparison. All other fields still count.
stored <- function(...) list(case = list(print = "x", fields = list(...)))
base <- stored(calibrator = structure(list(knots = 1), class = "va"), options = list())
grown <- stored(truth = 1:2, calibrator = structure(list(knots = 1, folds = list(a = 1)), class = "va"),
                options = list(level = .9))
added <- archive_compare(base, grown)
stopifnot(identical(added$output, c("print", rep("fields", 4L))),
  identical(added$status, c("identical", "identical", rep("added", 3L))),
  identical(added$detail, c(NA, NA, "$truth", "$calibrator$folds", "$options$level")),
  identical(archive_status(added), 0L))
fields_of <- function(a, b) {
  result <- archive_compare(a, b)
  result[result$output == "fields", c("status", "detail")]
}
# A changed value next to an added field, a removed, renamed or reordered
# field, a new column of a stored data frame and a new attribute all fail.
grown$case$fields$calibrator$knots <- 2
stopifnot(identical(fields_of(base, grown)$status, c("different", rep("added", 3L))),
  identical(fields_of(base, grown)$detail[1], "$calibrator$knots[1]: 1 vs 2"),
  identical(archive_status(archive_compare(base, grown)), 1L),
  identical(fields_of(stored(a = 1, b = 2), stored(a = 1))$status, "different"),
  identical(fields_of(stored(a = 1, b = 2), stored(a = 1, c = 2))$status, c("different", "added")),
  identical(fields_of(stored(a = 1, b = 2), stored(b = 2, a = 1))$status, "different"),
  identical(fields_of(stored(1), stored(a = 1))$status, "different"),
  identical(fields_of(stored(d = data.frame(a = 1)), stored(d = data.frame(a = 1, b = 2)))$status, "different"),
  identical(fields_of(stored(a = 1), stored(a = structure(1, unit = "s")))$status, "different"),
  identical(fields_of(stored(a = NULL, b = 1), stored(a = NULL, b = 1, c = NULL))$detail, c(NA, "$c")),
  identical(fields_of(stored(folds = list(list(m = 1), list(m = 2))),
                      stored(folds = list(list(m = 1, truth = 0), list(m = 2, truth = 1))))$detail,
            c(NA, "$folds[[1]]$truth", "$folds[[2]]$truth")),
  identical(fields_of(stored(folds = list(1)), stored(folds = list(1, 2)))$status, "different"))
# Only stored fields can be added: a new column in a prediction is a change.
stopifnot(identical(archive_compare(list(case = list(details = list(a = 1))),
                                    list(case = list(details = list(a = 1, b = 2))))$status, "different"))

# Bitwise: signed zero differs, and so does NA from NaN.
stopifnot(!is.na(archive_first_difference(0, -0)),
  identical(archive_first_difference(c(1, NA), c(1, NaN)), "[2]: NA vs NaN"),
  identical(archive_first_difference(c(1, NaN), c(1, NA)), "[2]: NaN vs NA"),
  is.na(archive_first_difference(c(NA, NaN), c(NA, NaN))),
  identical(archive_first_difference(c(a = 1), list(a = 1)), "value: numeric[1] vs list[1]"))

# Errors and missing outputs fail even when both releases agree on them; the
# other cases stay in the result.
labels <- c(previous = "previous 1.0.0", candidate = "candidate 1.1.0")
fit_error <- archive_error("fit", "no fit")
failed_both <- list(binary = list(predict.log = fit_error, print = fit_error, warnings = "ties"), ivar = record$ivar)
both <- archive_compare(failed_both, failed_both, labels)
stopifnot(identical(both$status, c("failed", "failed", "identical", "identical", "identical")),
  identical(both$detail[1], "previous 1.0.0: error in fit: no fit; candidate 1.1.0: error in fit: no fit"),
  identical(both$output[both$status == "failed"], c("predict.log", "print")))
one_side <- record
one_side$ivar$predict.default <- archive_error("predict.default", "bad scores")
one_side$binary$fields <- NULL
mixed <- archive_compare(record, one_side, labels)
stopifnot(identical(mixed$status, c("identical", "failed", "failed", "identical")),
  identical(mixed$detail[2], "candidate 1.1.0: missing"),
  identical(mixed$detail[3], "candidate 1.1.0: error in predict.default: bad scores"))
# An output that came back NULL counts as missing too, even on both sides.
empty <- list(case = list(details = NULL, print = "x"))
stopifnot(identical(archive_compare(empty, empty, labels)$status, c("failed", "identical")),
  identical(archive_compare(empty, empty, labels)$detail[1], "previous 1.0.0: missing; candidate 1.1.0: missing"))
missing_case <- archive_compare(record, record["binary"], labels)
stopifnot(identical(missing_case$status, c("identical", "identical", "failed", "failed")),
  identical(missing_case$detail[3:4], rep("candidate 1.1.0: missing", 2L)))

# Outputs record errors and warnings; new options reach the candidate only.
case <- list(fit = function(...) stats::lm(y ~ x, data.frame(x = 1:4, y = c(1, 3, 2, 4)), ...),
  new = data.frame(x = 5), details = FALSE, new_options = list(fit = list(), predict = list(interval = "none")),
  predict = list(plain = list(), level = list(level = .9), broken = list(newdata = "no")))
outputs <- archive_outputs(case)
stopifnot(identical(names(outputs), c("predict.plain", "predict.level", "predict.broken", "print", "class", "fields",
                                      "warnings")),
  is.double(outputs$predict.plain), length(outputs$predict.plain) == 1L, inherits(outputs$predict.broken, "archive_error"),
  is.null(attr(outputs$fields$terms, ".Environment")), identical(outputs$warnings, character()))
warned <- archive_outputs(modifyList(case, list(fit = function(...) { warning("ties"); stats::lm(y ~ x, data.frame(x = 1:2, y = 1:2)) })))
stopifnot(identical(warned$warnings, "ties"))
explicit <- archive_outputs(modifyList(case, list(new_options = list(fit = list(), predict = list(interval = "wrong")))),
                            candidate = TRUE)
stopifnot(inherits(explicit$predict.plain, "archive_error"), !inherits(archive_outputs(case, candidate = TRUE)$predict.plain, "archive_error"))
stopifnot(identical(outputs$predict.broken$operation, "predict.broken"))
# A class-only difference is reported once, by its own output.
reclassed <- function(case, change) {
  fit <- case$fit
  modifyList(case, list(fit = function(...) change(fit(...))))
}
subclass <- function(object) structure(object, class = c("lm_v2", class(object)))
class_only <- archive_compare(list(case = outputs), list(case = archive_outputs(reclassed(case, subclass))), labels)
stopifnot(identical(outputs$class, list(object = "lm")),
  identical(class_only$output[class_only$status == "different"], "class"),
  identical(class_only$detail[class_only$output == "class"], "$object[1]: lm vs lm_v2/lm"),
  identical(archive_status(class_only), 1L))
# A NULL result stays in the record instead of dropping its output.
venn_abers_details <- function(object, new) NULL
nothing <- archive_outputs(modifyList(case, list(details = TRUE)))
rm(venn_abers_details)
stopifnot("details" %in% names(nothing), is.null(nothing$details))
# A failed fit still yields every required output, each naming the fit as the
# failing operation, so the comparison cannot pass on matching errors.
failed <- archive_outputs(modifyList(case, list(fit = function(...) { warning("ties"); stop("no fit") },
                                                details = TRUE)))
stopifnot(identical(names(failed), c("predict.plain", "predict.level", "predict.broken", "details", "print", "class",
                                     "fields", "warnings")),
  all(vapply(failed[names(failed) != "warnings"], function(x) inherits(x, "archive_error") &&
    identical(x$operation, "fit") && identical(x$message, "no fit"), logical(1))),
  identical(failed$warnings, "ties"))
failed_compare <- archive_compare(list(case = failed), list(case = failed), labels)
stopifnot(identical(failed_compare$status, c(rep("failed", 7L), "identical")),
  all(grepl("previous 1.0.0: error in fit: no fit; candidate 1.1.0: error in fit: no fit",
            failed_compare$detail[1:7], fixed = TRUE)))

# The summary names platform, R, both package versions and each difference or failure.
info <- function(role) list(role = role, vennabers = "1.0.0", source = paste0(role, ".tar.gz"),
  r = R.version.string, platform = R.version$platform, os = "test OS", packages = c(parsnip = "1.6.0"))
summary <- archive_summary(different, info("previous"), info("candidate"))
stopifnot(any(grepl("Result: DIFFERENT (2 cases, 4 outputs, 1 different, 0 failed, 0 added fields)", summary, fixed = TRUE)),
  any(grepl(R.version.string, summary, fixed = TRUE)), any(grepl("parsnip 1.6.0", summary, fixed = TRUE)),
  any(grepl("| previous | 1.0.0 | `previous.tar.gz` |", summary, fixed = TRUE)),
  any(grepl("| binary | fields | different | `$calibrator$upper[2]", summary, fixed = TRUE)))
summary <- archive_summary(failed_compare, info("previous"), info("candidate"))
stopifnot(any(grepl("Result: FAILED (1 cases, 8 outputs, 0 different, 7 failed, 0 added fields)", summary, fixed = TRUE)),
  any(grepl("| case | predict.plain | failed | `previous 1.0.0: error in fit: no fit;", summary, fixed = TRUE)))
summary <- archive_summary(added, info("previous"), info("candidate"))
stopifnot(any(grepl("Result: identical (1 cases, 2 outputs, 0 different, 0 failed, 3 added fields)", summary, fixed = TRUE)),
  any(grepl("| case | fields | added | `$calibrator$folds` |", summary, fixed = TRUE)))
# Messages cannot break the table.
odd <- archive_compare(list(a = list(print = archive_error("print", "x | `y`\nz"))), list(a = list(print = 1)),
                       labels)
stopifnot(any(grepl("| a | print | failed | `previous 1.0.0: error in print: x \\| 'y' z` |",
                    archive_summary(odd, info("previous"), info("candidate")), fixed = TRUE)))
stopifnot(identical(archive_status(same), 0L), identical(archive_status(different), 1L),
  identical(archive_status(both), 1L))

# A local tarball is used where it is.
tarball <- tempfile(fileext = ".tar.gz")
invisible(file.create(tarball))
stopifnot(identical(archive_source(tarball, tempdir()), normalizePath(tarball)))
unlink(tarball)

# The catalog covers every manual kernel, one workflow per target and one full
# workflow fit each for pairwise training, tuning, Tailor, a frozen workflow and
# the Sigmoid inputs of 1.1.0.
needed <- c("vennabers", "workflows", "rsample", "recipes", "tailor", "probably", "tune", "dials", "yardstick")
unavailable <- needed[!vapply(needed, requireNamespace, logical(1), quietly = TRUE)]
if (!length(unavailable)) {
  source(file.path(tools, "archive-comparison-cases.R"))
  cases <- archive_cases()
  stopifnot(!anyDuplicated(names(cases)),
    all(c("binary_inductive", "binary_cross", "ovo_inductive", "ovr_inductive", "ovo_cross", "ovr_cross",
          "ivar_m", "ivar_epsilon", "cvar_m", "cvar_epsilon", "workflow_binary", "workflow_ovo",
          "workflow_ovr", "workflow_regression") %in% names(cases)),
    all(vapply(cases, function(case) identical(names(case), c("fit", "new", "predict", "details", "new_options")) &&
      !is.null(names(case$predict)) && !anyDuplicated(names(case$predict)), logical(1))))
  # Every numeric function that 1.1 changed or that carries its changes is
  # reached by a case; a missing one would leave the comparison silent on it.
  namespace <- asNamespace("vennabers")
  reached <- function(case, names) {
    calls <- new.env()
    for (name in names) {
      suppressMessages(trace(name, bquote(assign(.(name), TRUE, envir = .(calls))), print = FALSE, where = namespace))
    }
    on.exit(for (name in names) suppressMessages(untrace(name, where = namespace)))
    archive_outputs(case)
    names %in% ls(calls, all.names = TRUE)
  }
  changed <- c(".upper_scan", ".event_sums", ".row_totals", ".pair_probability", ".couple_ovo",
               ".regression_mean_rows", ".regression_mean", ".fit_component_full", "predict.vennabers_ensemble")
  absent <- setdiff(changed, ls(namespace, all.names = TRUE))
  if (length(absent)) {
    stop("The installed vennabers ", utils::packageVersion("vennabers"), " has no ", paste(absent, collapse = ", "),
         "; install the candidate sources, or update this list if they changed.", call. = FALSE)
  }
  coverage <- vapply(cases, reached, logical(length(changed)), names = changed)
  missed <- changed[!apply(coverage, 1L, any)]
  if (length(missed)) stop("No catalog case reaches ", paste(missed, collapse = ", "), ".", call. = FALSE)
  # Each full workflow case reaches the code of its own path, so moving that
  # code or fitting it with weights cannot leave the comparison silent.
  paths <- list(workflow_pairwise = c(".fit_pairwise", ".fit_component_full", ".couple_pairs"),
    workflow_tuned = c(".bayes_select", ".grid_select"),
    workflow_tailor = c(".configure_tailor_workflow", ".fit_tailor_workflow", "predict.vennabers_tailor_workflow"),
    workflow_frozen = c(".frozen_tailor_adjustments", ".frozen_data"),
    workflow_sigmoid_probability = c(".fit_sigmoid_workflow", ".sigmoid_input", "predict.vennabers_sigmoid"),
    workflow_sigmoid_link = c(".fit_sigmoid_workflow", ".sigmoid_input", "predict.vennabers_sigmoid"))
  stopifnot(all(names(paths) %in% names(cases)))
  for (name in names(paths)) {
    missed <- paths[[name]][!reached(cases[[name]], paths[[name]])]
    if (length(missed)) stop("Case ", name, " does not reach ", paste(missed, collapse = ", "), ".", call. = FALSE)
    # Its engine fits are deterministic: no output depends on the session's
    # random numbers, and no fit warns.
    runs <- lapply(1:2, function(seed) {
      set.seed(seed)
      list(case = archive_outputs(cases[[name]]))
    })
    repeated <- archive_compare(runs[[1L]], runs[[2L]])
    if (archive_status(repeated) || length(runs[[1L]]$case$warnings)) {
      stop("Case ", name, " is not deterministic or warns: ",
           paste(c(repeated$detail[repeated$status != "identical"], runs[[1L]]$case$warnings), collapse = "; "), call. = FALSE)
    }
  }
  # Both searches choose between candidates instead of taking the only usable one.
  tuned <- venn_abers_tuning(cases$workflow_tuned$fit())
  stopifnot(identical(tuned$calibration$candidates$status, rep("eligible", 2L)),
    sum(tuned$models$Inductive1$candidates$status == "eligible") >= 2L)
  # Every manual probability kernel runs with and without `precision`.
  kernels <- c(outer(c("binary", "ovo", "ovr"), c("inductive", "cross"), paste, sep = "_"))
  stopifnot(all(c(kernels, paste0(kernels, "_precision")) %in% names(cases)))
  # Workflows record the class of the engine state besides their own.
  workflow <- cases$workflow_binary
  recorded <- archive_outputs(workflow)
  class_differences <- function(change) {
    result <- archive_compare(list(case = recorded), list(case = archive_outputs(reclassed(workflow, change))), labels)
    result[result$status != "identical", c("output", "detail")]
  }
  extra <- function(object) structure(object, class = c("extra", class(object)))
  outer <- class_differences(extra)
  engine <- class_differences(function(object) {
    object$fit$fit$fit <- extra(object$fit$fit$fit)
    object
  })
  stopifnot(identical(names(recorded$class), c("object", "engine_state")),
    identical(recorded$class$engine_state, "vennabers_fit"),
    identical(outer$output, "class"), startsWith(outer$detail, "$object[1]: "),
    identical(engine$output, "class"),
    identical(engine$detail, "$engine_state[1]: vennabers_fit vs extra/vennabers_fit"))
} else {
  cat("Catalog checks skipped, not installed: ", paste(unavailable, collapse = ", "), ".\n", sep = "")
}
cat("Archive comparison checks passed.\n")
