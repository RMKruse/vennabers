# Check with real fits, not a measurement, that part performance releases the
# fit of each run (the warm-up and three measured runs) before the next run
# fits (RELEASE-ROADMAP.md §3.5.1). Needs a 1.x vennabers library, its
# tidymodels Suggests and /usr/bin/time; about 20 seconds:
#   Rscript --vanilla tools/test-performance-fit-release.R [LIBRARY]
# It prepares the inputs with performance.R --prepare-only and runs its
# measuring process for an ordinary, a pairwise and a frozen workflow, each in
# a fresh process with probes. Each fit-specific environment of an extracted
# engine (model formulas, family closures) carries a finalizer. Finalizers run
# only after a collection, and the measuring process collects fully right
# before each fit; so when the retained-model counter extracts a run's engine,
# every engine of an earlier run must already be collected. Engine-fit and
# retained-model counts must be those of the case, and the probe's own count
# must match the measured one.
local({
  args <- commandArgs(TRUE)
  script <- normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)))
  performance <- file.path(dirname(script), "performance.R")

  # Environments created by one fit, not shared with packages or the session.
  fit_environments <- function(x) {
    found <- list()
    keep <- function(e) {
      if (is.null(e) || isNamespace(e) || identical(e, globalenv()) || identical(e, baseenv()) ||
          identical(e, emptyenv()) || nzchar(environmentName(e))) return()
      if (!any(vapply(found, identical, FALSE, e))) found[[length(found) + 1L]] <<- e
    }
    walk <- function(x) {
      if (is.environment(x)) return(keep(x))
      if (is.function(x)) return(keep(environment(x)))
      for (a in setdiff(names(attributes(x)), "names")) walk(attr(x, a, exact = TRUE))
      if (is.list(x)) for (element in x) walk(element)
    }
    walk(x)
    found
  }

  if (length(args) && args[1L] == "--probe") {
    # Run the measuring process of one case in this process, with probes on
    # the counter's workflows::extract_fit_engine().
    worker <- c("--case", args[2:5])
    uncollected <- integer() # fit environments of each extracted engine not yet collected
    held <- integer()        # engines of earlier runs still uncollected at each count
    counted <- integer()     # retained models of each extracted engine
    # Built outside watch_engine(), so a finalizer never refers to an engine.
    collected <- function(i) function(e) uncollected[i] <<- uncollected[i] - 1L
    watch_engine <- function(engine) {
      i <- length(uncollected) + 1L
      environments <- fit_environments(engine)
      stopifnot(length(environments) > 0L)
      uncollected[i] <<- length(environments)
      for (e in environments) reg.finalizer(e, collected(i))
      counted[i] <<- if (!is.null(engine$pair_models)) {
        sum(vapply(engine$pair_models, function(x) length(x$models), 1L))
      } else length(engine$models)
    }
    loadNamespace("workflows")
    trace("extract_fit_engine", where = asNamespace("workflows"), print = FALSE,
          tracer = bquote(.(function() held[length(held) + 1L] <<- sum(uncollected > 0L))()),
          exit = bquote(.(watch_engine)(returnValue())))
    assign("commandArgs", function(trailingOnly = FALSE) {
      if (trailingOnly) worker else c("R", paste0("--file=", performance), "--args", worker)
    }, envir = globalenv())
    source(performance)
    measured <- read.csv(paste0(args[4L], "-runs.csv"))
    saveRDS(list(held = held, counted = counted, measured = measured$retained_models,
                 fit_count = measured$fit_count), args[6L])
    return(invisible(NULL))
  }

  lib <- if (length(args)) normalizePath(args[1L], mustWork = TRUE) else dirname(find.package("vennabers"))
  version <- read.dcf(file.path(lib, "vennabers", "DESCRIPTION"), fields = "Version")[[1L]]
  rscript <- file.path(R.home("bin"), "Rscript")
  env <- paste0("R_LIBS=", shQuote(paste(c(lib, Sys.getenv("R_LIBS")[nzchar(Sys.getenv("R_LIBS"))]),
                                         collapse = .Platform$path.sep)))
  out <- tempfile("fit-release-")
  dir.create(out)
  on.exit(unlink(out, recursive = TRUE), add = TRUE)
  run <- function(arguments, log) {
    status <- system2(rscript, c("--vanilla", arguments), env = env, stdout = log, stderr = log)
    if (status != 0L) stop("Command failed:\n", paste(readLines(log), collapse = "\n"))
  }
  run(c(shQuote(performance), shQuote(lib), shQuote(lib), shQuote(file.path(out, "output")),
        "--previous-version", version, "--smoke", "--prepare-only"), file.path(out, "prepare.log"))
  probe <- function(case) {
    result <- file.path(out, paste0(case, "-probe.rds"))
    run(c(shQuote(script), "--probe", shQuote(file.path(out, "output", paste0(case, "-input.rds"))), shQuote(lib),
          shQuote(file.path(out, case)), version, shQuote(result)), file.path(out, paste0(case, ".log")))
    readRDS(result)
  }

  # Ordinary trainable workflow: one GLM, retained once per run. Pairwise: three
  # pairs with five local folds each. Frozen: the counter reads the pre-trained
  # model without extracting an engine; the measuring process checks in every
  # run that it is still the earlier fit.
  trainable <- list(ordinary = probe("workflow_binary_inductive"),
                    pairwise = probe("workflow_pair_3_cross_matched"))
  frozen <- probe("workflow_binary_frozen")
  for (name in names(trainable)) {
    x <- trainable[[name]]
    cat(name, ": earlier engines still held at each count: ", paste(x$held, collapse = " "), "\n", sep = "")
    stopifnot(identical(x$held, rep(0L, 4L)), identical(x$counted, x$measured))
  }
  # Engine fits in the measured fit window: the frozen engine is fitted before it.
  stopifnot(identical(trainable$ordinary$fit_count, rep(1L, 4L)), identical(trainable$ordinary$measured, rep(1L, 4L)),
            identical(trainable$pairwise$fit_count, rep(15L, 4L)), identical(trainable$pairwise$measured, rep(15L, 4L)),
            identical(frozen$held, integer()), identical(frozen$fit_count, rep(0L, 4L)),
            identical(frozen$measured, rep(1L, 4L)))
  cat("Each run released its fit before the next one.\n")
})
