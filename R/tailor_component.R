# Venn-Abers as a step of a tailor (ADR 0003). The step sees predictions and the
# outcome, never the model: it is Inductive, and its calibration set C is the
# `data_calibration` of a workflow fit or the rows tune holds back.

.bound_columns <- c(lower = ".pred_va_lower", upper = ".pred_va_upper")

# The class of each step and the function that adds it.
.venn_abers_steps <- c(venn_abers_probability_calibration = "adjust_venn_abers_probability()",
                       venn_abers_numeric_calibration = "adjust_venn_abers_numeric()")

#' @export
adjust_venn_abers_probability <- function(x, ..., method = "ovo", loss = "log", precision = NULL, bounds = FALSE) {
  .validate_dots(...)
  .require_optional(.tailor_versions["tailor"], "adjust_venn_abers_probability()")
  if (!inherits(x, "tailor")) stop("`x` must be a tailor, as tailor::tailor() returns it.", call. = FALSE)
  .validate_choice(method, c("ovo", "ovr"), "method")
  .validate_choice(loss, c("log", "brier"), "loss")
  .validate_precision(precision)
  if (!isTRUE(bounds) && !isFALSE(bounds)) stop("`bounds` must be TRUE or FALSE.", call. = FALSE)
  layout <- .tailor_layout(x)
  if (layout$type == "regression") {
    stop("adjust_venn_abers_probability() calibrates class probabilities, but the tailor already adjusts numeric predictions.",
         call. = FALSE)
  }
  .refuse_second_calibration(layout$adjustments, "venn_abers_probability_calibration", 0L)
  if (any(vapply(layout$adjustments, .adjustment_output, "") == "class")) {
    stop("Add adjust_venn_abers_probability() before adjust_probability_threshold() and adjust_equivocal_zone(), ",
         "which act on its probabilities.", call. = FALSE)
  }
  # The outcome is unknown until the fit, so only an explicit method is stored.
  arguments <- list(method = if (!missing(method)) method, loss = loss, precision = precision, bounds = bounds)
  # tune 2.1.0 predicts the class, which every tailor needs, for a metric set of
  # probability metrics only if a step declares "everything" as its input.
  step <- .new_adjustment("venn_abers_probability_calibration", inputs = "everything",
                          outputs = "probability_class", arguments = arguments)
  .append_adjustment(x, step, "binary")
}

#' @exportS3Method generics::fit
fit.venn_abers_probability_calibration <- function(object, data, tailor = NULL, ...) {
  # tailor adds a calibration behind this step without asking it.
  .refuse_second_calibration(.tailor_layout(tailor)$adjustments, class(object)[1L], 1L)
  arguments <- .adjustment_arguments(object)
  columns <- .tailor_columns(tailor)
  truth <- data[[columns$outcome]]
  classes <- .validate_truth(truth, columns$outcome, "multiclass", "classification")
  binary <- length(classes) == 2L
  if (binary && !is.null(arguments$method)) {
    stop("`method` requires an outcome with at least three classes; ", sQuote(columns$outcome), " has two.", call. = FALSE)
  }
  if (!binary && arguments$bounds) {
    stop("`bounds = TRUE` requires a binary outcome; ", sQuote(columns$outcome), " has ", length(classes), " classes.",
         call. = FALSE)
  }
  probabilities <- .component_columns(columns$probabilities, classes)
  taken <- intersect(probabilities, .bound_columns)
  if (arguments$bounds && length(taken)) {
    stop("`bounds = TRUE` adds the column `", taken[1L], "`, which already holds the probability of a class; ",
         "rename the class.", call. = FALSE)
  }
  p <- .component_input(data, probabilities)
  usable <- .usable_rows(p, "Venn-Abers adjustment")
  if (!all(usable)) .warn_dropped(which(!usable), length(usable))
  truth <- truth[usable]
  p <- p[usable, , drop = FALSE]
  # The event is the first level, as for the threshold and equivocal zone of tailor.
  calibrator <- if (binary) venn_abers(truth == classes[1L], unname(p[, 1L]), precision = arguments$precision) else
    venn_abers(truth, p, precision = arguments$precision, method = if (is.null(arguments$method)) "ovo" else arguments$method)
  .trained_adjustment(object, list(fit = calibrator, probabilities = probabilities, namespaces = .component_namespaces()))
}

#' @export
predict.venn_abers_probability_calibration <- function(object, new_data, tailor, ...) {
  arguments <- .adjustment_arguments(object)
  probabilities <- .adjustment_results(object)$probabilities
  classes <- names(probabilities)
  binary <- length(classes) == 2L
  p <- .component_input(new_data, probabilities)
  usable <- !.missing_rows(p)
  # A row without a prediction stays without one.
  decision <- rep(NA_integer_, nrow(p))
  sides <- matrix(NA_real_, nrow(p), 2L, dimnames = list(NULL, names(.bound_columns)))
  if (any(usable)) {
    input <- p[usable, , drop = FALSE]
    values <- stats::predict(.adjustment_fit(object), if (binary) unname(input[, 1L]) else input, loss = arguments$loss)
    p[usable, ] <- if (binary) cbind(values$probability, 1 - values$probability) else values
    if (arguments$bounds) sides[usable, ] <- cbind(values$lower, values$upper)
    decision[usable] <- as.integer(.class_decision(p[usable, , drop = FALSE], classes, if (binary) classes[1L]))
  }
  for (j in seq_along(classes)) new_data[[probabilities[[j]]]] <- unname(p[, j])
  if (arguments$bounds) for (side in names(.bound_columns)) new_data[[.bound_columns[[side]]]] <- unname(sides[, side])
  estimate <- .tailor_columns(tailor)$estimate
  new_data[[estimate]] <- factor(classes[decision], levels = classes, ordered = is.ordered(new_data[[estimate]]))
  new_data
}

# message(), not cat(): workflows collects the messages of a tailor it prints.
#' @export
print.venn_abers_probability_calibration <- function(x, ...) {
  message("* Calibrate classification probabilities with Venn-Abers (Inductive, unweighted).",
          if (.adjustment_trained(x)) " [trained]")
  invisible(x)
}

# tune and workflows load these packages before they fit or predict.
#' @exportS3Method generics::required_pkgs
required_pkgs.venn_abers_probability_calibration <- function(x, ...) c("tailor", "vennabers")

# Nothing to tune; a tailor without steps shows the empty table tailor expects.
#' @exportS3Method generics::tunable
tunable.venn_abers_probability_calibration <- function(x, ...) generics::tunable(tailor::tailor())

#' @export
adjust_venn_abers_numeric <- function(x, ..., m = 1, epsilon = NULL) {
  .validate_dots(...)
  .require_optional(.tailor_versions["tailor"], "adjust_venn_abers_numeric()")
  if (!inherits(x, "tailor")) stop("`x` must be a tailor, as tailor::tailor() returns it.", call. = FALSE)
  # As in venn_abers_regression(), an explicit option counts as given even when NULL.
  given <- c(m = !missing(m), epsilon = !missing(epsilon))
  .validate_moderation(m, epsilon, given)
  layout <- .tailor_layout(x)
  if (layout$type %in% c("binary", "multiclass")) {
    stop("adjust_venn_abers_numeric() calibrates numeric predictions, but the tailor already adjusts class predictions.",
         call. = FALSE)
  }
  .refuse_second_calibration(layout$adjustments, "venn_abers_numeric_calibration", 0L)
  if (any(vapply(layout$adjustments, .adjustment_output, "") == "numeric")) {
    stop("Add adjust_venn_abers_numeric() before adjust_numeric_range(), which limits its predictions.", call. = FALSE)
  }
  arguments <- list(m = if (given[["m"]]) m, epsilon = if (given[["epsilon"]]) epsilon)
  step <- .new_adjustment("venn_abers_numeric_calibration", inputs = "numeric", outputs = "numeric", arguments = arguments)
  .append_adjustment(x, step, "regression")
}

#' @exportS3Method generics::fit
fit.venn_abers_numeric_calibration <- function(object, data, tailor = NULL, ...) {
  .refuse_second_calibration(.tailor_layout(tailor)$adjustments, class(object)[1L], 1L)
  arguments <- .adjustment_arguments(object)
  columns <- .tailor_columns(tailor)
  if (columns$estimate %in% .bound_columns) {
    stop("adjust_venn_abers_numeric() adds the column `", columns$estimate, "`, which already holds the prediction; ",
         "rename it.", call. = FALSE)
  }
  truth <- data[[columns$outcome]]
  .validate_truth(truth, columns$outcome, mode = "regression")
  prediction <- .validate_base_numeric(data[[columns$estimate]], .numeric_label)
  usable <- .usable_rows(prediction, "Venn-Abers adjustment")
  if (!all(usable)) .warn_dropped(which(!usable), length(usable))
  calibrator <- .venn_abers_regression(truth[usable], prediction[usable], arguments$m, arguments$epsilon)
  .trained_adjustment(object, list(fit = calibrator, namespaces = .component_namespaces()))
}

#' @export
predict.venn_abers_numeric_calibration <- function(object, new_data, tailor, ...) {
  estimate <- .tailor_columns(tailor)$estimate
  prediction <- .validate_base_numeric(new_data[[estimate]], .numeric_label)
  usable <- !.missing_rows(prediction)
  # A row without a prediction stays without one.
  values <- matrix(NA_real_, length(prediction), 3L, dimnames = list(NULL, c("prediction", names(.bound_columns))))
  if (any(usable)) values[usable, ] <- as.matrix(stats::predict(.adjustment_fit(object), prediction[usable]))
  new_data[[estimate]] <- unname(values[, "prediction"])
  for (side in names(.bound_columns)) new_data[[.bound_columns[[side]]]] <- unname(values[, side])
  new_data
}

#' @export
print.venn_abers_numeric_calibration <- function(x, ...) {
  message("* Calibrate numeric predictions with Venn-Abers (Inductive, unweighted).",
          if (.adjustment_trained(x)) " [trained]")
  invisible(x)
}

#' @exportS3Method generics::required_pkgs
required_pkgs.venn_abers_numeric_calibration <- function(x, ...) c("tailor", "vennabers")

#' @exportS3Method generics::tunable
tunable.venn_abers_numeric_calibration <- function(x, ...) generics::tunable(tailor::tailor())

.numeric_label <- "Venn-Abers adjustment base regression prediction"

# predict() on a restored workflow finds the methods of tailor and vennabers
# only if both are loaded, and workflows loads neither. A function from a
# namespace is saved as a reference to it, so readRDS() loads the two.
.component_namespaces <- function() list(tailor::tailor, adjust_venn_abers_probability)

# All calibrations of a tailor learn on the same rows, so C would not be held
# out for the second one. `kind` is the class of the step that asks, `allowed`
# counts it.
.refuse_second_calibration <- function(adjustments, kind, allowed) {
  kinds <- vapply(adjustments, function(step) class(step)[1L], "")
  # tailor recognizes calibrations by the same ending.
  if (sum(endsWith(kinds, "calibration")) <= allowed) return(invisible())
  stop("A tailor with ", .venn_abers_steps[[kind]], " cannot hold a second calibration: both would learn on the same rows. ",
       "To calibrate a postprocessed model, use calibrated_workflow(postprocessing = ), which holds out separate rows.",
       call. = FALSE)
}

# The probability column of each class. parsnip and tune name them
# `.pred_<class>`; a data frame of predictions may use the class alone.
.component_columns <- function(given, classes) {
  expected <- paste0(".pred_", classes)
  for (columns in list(expected, classes)) if (setequal(given, columns)) return(stats::setNames(columns, classes))
  stop("The Venn-Abers adjustment needs one probability column per class, ", paste(sQuote(expected), collapse = ", "),
       "; received ", if (length(given)) paste(sQuote(given), collapse = ", ") else "none", ".", call. = FALSE)
}

# One column per class; a row without a complete prediction is NA throughout.
.component_input <- function(data, columns) {
  classes <- names(columns)
  p <- as.data.frame(data)[columns]
  names(p) <- paste0(".pred_", classes)
  p <- as.matrix(.validate_base_probabilities(p, nrow(p), classes, "Venn-Abers adjustment"))
  storage.mode(p) <- "double"
  dimnames(p) <- list(NULL, classes)
  p
}
