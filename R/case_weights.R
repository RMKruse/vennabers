# Case weights are declared on the outer workflow and reach only the fits of
# preprocessing and base model (ADR 0005). `weights` holds one plain number per
# development row, or is NULL. parsnip strips the class: importance weights
# arrive as doubles and frequency weights as integers.
.validate_case_weights <- function(weights, base_workflow) {
  if (is.null(weights)) return(invisible(NULL))
  if (is.integer(weights)) {
    stop("`frequency_weights()` are not supported: calibration counts every row once, whatever its weight. ",
         "Expand the data to one row per observation, or use `importance_weights()` if the weights ",
         "only express how strongly a row influences the model fit.", call. = FALSE)
  }
  invalid <- which(!is.finite(weights) | weights < 0)
  if (length(invalid)) {
    stop("Case weights must be finite and not negative; invalid in ", .row_list(invalid), ".", call. = FALSE)
  }
  spec <- workflows::extract_spec_parsnip(base_workflow)
  if (!parsnip::case_weights_allowed(spec)) {
    stop("Engine ", sQuote(spec$engine), " of ", class(spec)[1L], "() does not support case weights. ",
         "Choose another engine, or fit without the weights.", call. = FALSE)
  }
  # No fit uses the weights yet, and none may ignore them.
  stop("calibrated_workflow() does not use case weights yet. Fit without `add_case_weights()` ",
       "and without the weight column.", call. = FALSE)
}
