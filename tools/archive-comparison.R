# Archive comparison for release fidelity (RELEASE-ROADMAP-1.x.md §3.2). Run
# from the repository root:
#   Rscript --vanilla tools/archive-comparison.R <previous> <candidate.tar.gz> <temporary-out-dir>
# <previous> is a CRAN version such as 1.0.0 (taken from the CRAN archive, or
# from src/contrib while it is the current release), a source tarball URL, or
# a local source tarball such as the durable 1.0.0 candidate. Both versions
# are installed into their own libraries under <temporary-out-dir>; the
# integration packages of the workflow cases come from the caller's libraries.
# Keep <temporary-out-dir> outside .scratch and remove it after summarizing.
#
# Fresh processes run tools/archive-comparison-cases.R, one per version. For
# each case they record every prediction, venn_abers_details() of workflows,
# print() output, warnings, the classes and the stored object fields. This
# process then compares the two records bitwise with identical(), writes
# comparison.csv and summary.md, prints the summary and exits with status 1 on
# any difference, error or missing output. An error never counts as a match,
# even when both releases raise it alike. Stored fields that only the candidate
# has are listed as added and do not fail the run. Not part of R CMD check.

# Stored fields without what may differ between two releases or processes
# without a changed result: recorded package versions, the timings of engine
# fits (parsnip) and searches (vennabers), functions and environments
# (model_adapter() callbacks, formula environments).
archive_fields <- function(x) {
  if (is.function(x)) return("<function>")
  if (is.environment(x) || typeof(x) %in% c("externalptr", "weakref")) return(paste0("<", typeof(x), ">"))
  drop <- is.list(x) & names(x) %in% c("versions", "elapsed", "elapsed_seconds")
  if (any(drop)) {
    # `[` would also drop the class and every other attribute.
    kept <- attributes(x)
    x <- x[!drop]
    kept$names <- names(x)
    attributes(x) <- kept
  }
  if (is.list(x)) x[] <- lapply(x, archive_fields)
  # An engine's stored call can hold a formula with its environment.
  if (is.call(x)) for (i in seq_along(x)) if (is.call(x[[i]])) x[[i]] <- archive_fields(x[[i]])
  keep <- attributes(x)
  if (length(keep)) {
    keep <- keep[names(keep) != ".Environment"]
    attributes(x) <- if (length(keep)) lapply(keep, archive_fields)
  }
  x
}

# Classes of the fitted object and, for workflows, of the engine state, each as
# one string so that a difference names both. They are an output of their own:
# archive_object_fields() drops the outer class, so that a class change does
# not hide a difference in the fields.
archive_classes <- function(object) {
  classes <- function(x) paste(class(x), collapse = "/")
  c(list(object = classes(object)),
    if (inherits(object, "workflow")) list(engine_state = classes(workflows::extract_fit_engine(object))))
}

archive_object_fields <- function(object) {
  if (inherits(object, "workflow")) object <- workflows::extract_fit_engine(object)
  archive_fields(unclass(object))
}

# An output that could not be produced, with the operation that failed.
archive_error <- function(operation, message) {
  structure(list(operation = operation, message = message), class = "archive_error")
}

# All outputs of one case. Each output is evaluated on its own, so an error
# or a warning becomes part of the compared record instead of ending the run.
# A failed fit leaves every required output as that fit error.
archive_outputs <- function(case, candidate = FALSE) {
  options <- if (candidate) case$new_options else list(fit = list(), predict = list())
  warnings <- character()
  run <- function(operation, expr) withCallingHandlers(
    tryCatch(expr, error = function(e) archive_error(operation, conditionMessage(e))),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  predictions <- stats::setNames(case$predict, paste0("predict.", names(case$predict)))
  required <- c(names(predictions), if (case$details) "details", "print", "class", "fields")
  object <- run("fit", do.call(case$fit, options$fit))
  if (inherits(object, "archive_error")) {
    return(c(stats::setNames(rep(list(object), length(required)), required), list(warnings = warnings)))
  }
  outputs <- lapply(stats::setNames(nm = names(predictions)), function(output) {
    run(output, do.call(stats::predict, c(list(object, case$new), predictions[[output]], options$predict)))
  })
  # `[<-` keeps a NULL result as an output; `$<-` would drop it.
  if (case$details) outputs["details"] <- list(run("details", venn_abers_details(object, case$new)))
  c(outputs, list(print = run("print", utils::capture.output(print(object))),
                  class = run("class", archive_classes(object)),
                  fields = run("fields", archive_object_fields(object)), warnings = warnings))
}

# Where two values first differ, as "path: previous vs candidate".
archive_first_difference <- function(a, b, path = "") {
  if (identical(a, b, num.eq = FALSE, single.NA = FALSE)) return(NA_character_)
  show <- function(x) {
    if (is.double(x)) return(sprintf("%.17g", x))
    paste(utils::head(format(x), 1L), collapse = " ")
  }
  if (!identical(class(a), class(b)) || !identical(length(a), length(b)) || typeof(a) != typeof(b)) {
    return(sprintf("%s: %s[%d] vs %s[%d]", if (nzchar(path)) path else "value",
                   paste(class(a), collapse = "/"), length(a), paste(class(b), collapse = "/"), length(b)))
  }
  if (is.list(a)) {
    labels <- if (is.null(names(a))) paste0("[[", seq_along(a), "]]") else paste0("$", names(a))
    for (i in seq_along(a)) {
      found <- archive_first_difference(a[[i]], b[[i]], paste0(path, labels[i]))
      if (!is.na(found)) return(found)
    }
  } else if (is.atomic(a)) {
    va <- as.vector(a)
    vb <- as.vector(b)
    for (i in seq_along(va)) {
      if (!identical(va[i], vb[i], num.eq = FALSE, single.NA = FALSE)) {
        return(sprintf("%s[%d]: %s vs %s", path, i, show(va[i]), show(vb[i])))
      }
    }
  }
  sprintf("%s: attributes differ", if (nzchar(path)) path else "value")
}

# Why one side has no usable output, or NULL when it has one. An output that
# is absent or NULL is missing.
archive_failure <- function(outputs, output, label) {
  value <- outputs[[output]]
  if (is.null(value)) return(sprintf("%s: missing", label))
  if (inherits(value, "archive_error")) return(sprintf("%s: error in %s: %s", label, value$operation, value$message))
  NULL
}

# Splits the candidate's stored fields into those the previous release has too
# (`common`, for the comparison) and the paths of those it lacks (`added`). A
# field is a named element of a list, at any depth, also inside unnamed lists
# such as one entry per fold. Columns of a stored data frame and attributes
# belong to their field's value and stay in `common`.
archive_added_fields <- function(a, b, path = "") {
  unchanged <- list(common = b, added = character())
  fields <- function(x) is.list(x) && !is.data.frame(x)
  if (!fields(a) || !fields(b)) return(unchanged)
  # Plain lists, so that no class method for `[` or `[[` interferes.
  kept <- attributes(b)
  a <- unclass(a)
  b <- unclass(b)
  labels <- if (is.null(names(b))) sprintf("[[%d]]", seq_along(b)) else paste0("$", names(b), recycle0 = TRUE)
  comparable <- !is.null(names(b)) && (!length(a) || !is.null(names(a)))
  new <- if (comparable) nzchar(names(b)) & !names(b) %in% names(a) else logical(length(b))
  added <- paste0(path, labels[new], recycle0 = TRUE)
  b <- b[!new]
  labels <- labels[!new]
  # Other names or another length are a difference already.
  if (length(a) == length(b) && identical(names(a), names(b))) {
    for (i in seq_along(b)) {
      nested <- archive_added_fields(a[[i]], b[[i]], paste0(path, labels[i]))
      b[i] <- list(nested$common)
      added <- c(added, nested$added)
    }
  }
  if (!length(added)) return(unchanged)
  kept$names <- if (length(b) || !is.null(names(a))) names(b)
  attributes(b) <- kept
  list(common = b, added = added)
}

# One row per case and output. `status` is "failed" when either side has an
# error or lacks the output, even if both sides agree; otherwise "identical" or
# "different", compared bitwise (num.eq = FALSE). `detail` names each failing
# side with the operation and message, or the first difference. Each stored
# field that only the candidate has gets a further row of the output "fields"
# with status "added" and its path; the comparison covers the other fields.
archive_compare <- function(previous, candidate, releases = c(previous = "previous", candidate = "candidate")) {
  cases <- union(names(previous), names(candidate))
  rows <- lapply(cases, function(case) {
    a <- previous[[case]]
    b <- candidate[[case]]
    outputs <- union(names(a), names(b))
    compared <- lapply(outputs, function(output) {
      failure <- c(archive_failure(a, output, releases[["previous"]]),
                   archive_failure(b, output, releases[["candidate"]]))
      if (length(failure)) return(list(status = "failed", detail = paste(failure, collapse = "; ")))
      fields <- if (output == "fields") archive_added_fields(a[[output]], b[[output]]) else list(common = b[[output]])
      difference <- archive_first_difference(a[[output]], fields$common)
      list(status = c(if (is.na(difference)) "identical" else "different", rep("added", length(fields$added))),
           detail = c(difference, fields$added))
    })
    status <- lapply(compared, `[[`, "status")
    data.frame(case = rep(case, sum(lengths(status))), output = rep(as.character(outputs), lengths(status)),
               status = as.character(unlist(status)), detail = as.character(unlist(lapply(compared, `[[`, "detail"))))
  })
  do.call(rbind, rows)
}

# Exit status of the tool: 0 only when every output is identical, apart from
# added stored fields.
archive_status <- function(result) if (all(result$status %in% c("identical", "added"))) 0L else 1L

archive_summary <- function(result, previous, candidate) {
  record <- function(x) c(sprintf("| %s | %s | `%s` |", x$role, x$vennabers, x$source))
  packages <- paste(sprintf("%s %s", names(candidate$packages), candidate$packages), collapse = ", ")
  problems <- result[result$status != "identical", ]
  count <- function(status) sum(result$status == status)
  verdict <- if (count("failed")) "FAILED" else if (count("different")) "DIFFERENT" else "identical"
  # Keeps error messages on one table row and inside their code span.
  table_cell <- function(x) gsub("`", "'", gsub("|", "\\|", gsub("\\s*\n\\s*", " ", x), fixed = TRUE), fixed = TRUE)
  c("# Archive comparison",
    "",
    sprintf("- Platform: %s (%s)", candidate$platform, candidate$os),
    sprintf("- R: %s", candidate$r),
    sprintf("- Integration packages: %s", packages),
    sprintf("- Result: %s (%d cases, %d outputs, %d different, %d failed, %d added fields)",
            verdict, length(unique(result$case)), nrow(result) - count("added"), count("different"), count("failed"),
            count("added")),
    "",
    "| Role | vennabers | Source |",
    "| --- | --- | --- |",
    record(previous), record(candidate),
    if (nrow(problems)) c("",
      "| Case | Output | Status | Failure, first difference (previous vs candidate), or added field |",
      "| --- | --- | --- | --- |",
      sprintf("| %s | %s | %s | `%s` |", problems$case, problems$output, problems$status, table_cell(problems$detail))))
}

# A tarball path stays as it is; a URL or CRAN version is downloaded to `out`.
archive_source <- function(previous, out) {
  if (file.exists(previous)) return(normalizePath(previous))
  urls <- if (grepl("^https?://", previous)) previous else {
    file <- sprintf("vennabers_%s.tar.gz", previous)
    c(paste0("https://cran.r-project.org/src/contrib/Archive/vennabers/", file),
      paste0("https://cran.r-project.org/src/contrib/", file))
  }
  target <- file.path(out, basename(urls[[1L]]))
  for (url in urls) {
    ok <- tryCatch(utils::download.file(url, target, mode = "wb", quiet = TRUE) == 0L, error = function(e) FALSE,
                   warning = function(w) FALSE)
    if (ok) return(url)
  }
  stop("Cannot find ", previous, " at ", paste(urls, collapse = " or "), call. = FALSE)
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  script <- normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)))
  if (length(args) == 4L && args[[1L]] == "run") {
    # Worker mode in a fresh process: one version, one library.
    role <- args[[2L]]
    lib <- args[[3L]]
    out <- args[[4L]]
    .libPaths(c(lib, .libPaths()))
    source(file.path(dirname(script), "archive-comparison-cases.R"))
    cases <- archive_cases()
    loaded <- normalizePath(dirname(find.package("vennabers")))
    if (!identical(loaded, normalizePath(lib))) stop("vennabers loaded from ", loaded, ", not ", lib, call. = FALSE)
    outputs <- lapply(cases, archive_outputs, candidate = role == "candidate")
    integration <- c("parsnip", "workflows", "hardhat", "rsample", "tibble", "generics",
                     "recipes", "tailor", "probably", "tune", "dials", "yardstick")
    saveRDS(list(role = role, vennabers = format(utils::packageVersion("vennabers")),
                 r = R.version.string, platform = R.version$platform, os = utils::sessionInfo()$running,
                 packages = vapply(integration, function(p) format(utils::packageVersion(p)), ""),
                 outputs = outputs), file.path(out, paste0(role, ".rds")))
  } else {
    if (length(args) != 3L) {
      stop("Usage: Rscript --vanilla tools/archive-comparison.R <previous> <candidate.tar.gz> <temporary-out-dir>",
           call. = FALSE)
    }
    out <- args[[3L]]
    dir.create(out, showWarnings = FALSE, recursive = TRUE)
    out <- normalizePath(out)
    sources <- c(previous = archive_source(args[[1L]], out), candidate = normalizePath(args[[2L]]))
    tarballs <- c(previous = if (file.exists(sources[["previous"]])) sources[["previous"]] else
      file.path(out, basename(sources[["previous"]])), candidate = sources[["candidate"]])
    for (role in names(tarballs)) {
      lib <- file.path(out, paste0(role, "-lib"))
      log <- file.path(out, paste0(role, "-install.log"))
      dir.create(lib, showWarnings = FALSE)
      status <- system2(file.path(R.home("bin"), "R"),
        c("CMD", "INSTALL", "--no-docs", "--no-html", paste0("--library=", shQuote(lib)), shQuote(tarballs[[role]])),
        stdout = log, stderr = log)
      if (status != 0L) stop("Installing the ", role, " version failed; see ", log, call. = FALSE)
      log <- file.path(out, paste0(role, "-run.log"))
      status <- system2(file.path(R.home("bin"), "Rscript"),
        c("--vanilla", shQuote(script), "run", role, shQuote(lib), shQuote(out)), stdout = log, stderr = log)
      if (status != 0L) stop("The ", role, " run failed; see ", log, call. = FALSE)
    }
    records <- lapply(stats::setNames(names(tarballs), names(tarballs)), function(role) {
      record <- readRDS(file.path(out, paste0(role, ".rds")))
      record$source <- sources[[role]]
      record
    })
    releases <- vapply(records, function(x) paste(x$role, x$vennabers), "")
    result <- archive_compare(records$previous$outputs, records$candidate$outputs, releases)
    utils::write.csv(result, file.path(out, "comparison.csv"), row.names = FALSE)
    summary <- archive_summary(result, records$previous, records$candidate)
    writeLines(summary, file.path(out, "summary.md"))
    writeLines(summary)
    status <- archive_status(result)
    if (status != 0L) quit(status = status)
  }
}
