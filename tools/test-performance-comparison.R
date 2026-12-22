# Small runnable check without any measurement:
#   Rscript --vanilla tools/test-performance-comparison.R
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
tools <- dirname(normalizePath(script))
source(file.path(tools, "performance-comparison.R"))
source(file.path(tools, "benchmark-v11.R"))
error_of <- function(expr) tryCatch({ expr; "" }, error = conditionMessage)

# /usr/bin/time: macOS -l reports bytes, GNU -v kilobytes.
bsd <- c("        0.00 real         0.00 user         0.00 sys",
         "             2048000  maximum resident set size",
         "                   0  average shared memory size",
         "             1261856  peak memory footprint")
gnu <- c("Command exited with non-zero status 3",
         "\tCommand being timed: \"sh -c exit 3\"",
         "\tElapsed (wall clock) time (h:mm:ss or m:ss): 0:00.00",
         "\tMaximum resident set size (kbytes): 1536",
         "\tAverage resident set size (kbytes): 0",
         "\tExit status: 3")
stopifnot(identical(pc_parse_time(bsd), 2048000), identical(pc_parse_time(gnu), 1536 * 1024),
  is.na(pc_parse_time(bsd[-2L])), is.na(pc_parse_time(character())),
  identical(pc_time_flag("Darwin"), "-l"), identical(pc_time_flag("Linux"), "-v"))

# One list of thread variables, all set to 1; the shell runner sources the same
# file (checked with the runner below).
threads <- pc_thread_env(tools)
stopifnot(setequal(names(threads), c("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS",
                                     "VECLIB_MAXIMUM_THREADS", "BLIS_NUM_THREADS")),
  all(threads == "1"))

# Flags: ratio above 1.10 and at least 0.01 s or 1 MiB difference; counters on
# equality only; never in a smoke run.
pair <- function(previous, candidate, unit = "seconds", metric = "fit_seconds") {
  data.frame(part = "new", case = "x", library = rep(c("previous", "candidate"), c(length(previous), length(candidate))),
             run = c(seq_along(previous), seq_along(candidate)), metric = metric, value = c(previous, candidate),
             unit = unit)
}
compare <- function(..., smoke = FALSE) pc_compare(pair(...), smoke)
flag <- function(...) compare(...)$flag
mib <- 1048576
stopifnot(identical(flag(1, 1.1), ""), identical(flag(0.5, 0.55), ""), identical(flag(1, 1.101), "> 1.10"),
  identical(flag(0.05, 0.06), "> 1.10"), identical(flag(0.05, 0.0599), ""),
  identical(flag(10 * mib, 12 * mib, "bytes", "process_peak_bytes"), "> 1.10"),
  identical(flag(5 * mib, 6 * mib, "bytes", "fit_heap_bytes"), "> 1.10"),
  identical(flag(mib, 1.9 * mib, "bytes", "rds_bytes"), ""),
  identical(flag(0, 1), ""), is.na(compare(0, 1)$ratio),
  identical(flag(c(4, 4, 4), c(4, 5, 4), "count", "fits"), "counters differ"),
  is.na(compare(c(4, 4, 4), c(4, 5, 4), "count", "fits")$ratio),
  identical(flag(c(4, 4), c(4, 4), "count", "fits"), ""),
  identical(compare(1, 2, smoke = TRUE)$flag, ""), identical(compare(4, 5, "count", "fits", smoke = TRUE)$flag, ""),
  identical(compare(0.005, 0.02)$note, "below 10 ms"), identical(compare(0.005, 0.02)$flag, "> 1.10"),
  identical(compare(0.01, 0.01)$note, ""),
  identical(compare(c(1, 3, 2), c(2, 9, 2))$median_candidate, 2), identical(compare(c(1, 3, 2), c(2, 9, 2))$ratio, 1))

# Improvements: ratio below 0.90 and at least 0.01 s or 1 MiB less; no flag,
# no counters, never in a smoke run. Fixture: one case below 0.90, one just
# above, one below the absolute floor.
improved <- function(..., smoke = FALSE) nrow(pc_improvements(compare(..., smoke = smoke), smoke)) == 1L
fixture <- rbind(transform(pair(1, 0.85), case = "below"), transform(pair(1, 0.901), case = "above"),
                 transform(pair(0.05, 0.0405), case = "small"))
fixture_improved <- pc_improvements(pc_compare(fixture, FALSE), FALSE)
stopifnot(identical(fixture_improved$case, "below"), identical(fixture_improved$ratio, 0.85),
  identical(pc_compare(fixture, FALSE)$flag, c("", "", "")),
  improved(1, 0.899), !improved(1, 0.9), improved(0.05, 0.04), !improved(0.05, 0.0401),
  improved(10 * mib, 8 * mib, "bytes", "process_peak_bytes"), !improved(5 * mib, 4.5 * mib, "bytes", "fit_heap_bytes"),
  !improved(c(5, 5), c(4, 4), "count", "fits"), !improved(1, 0.5, smoke = TRUE), !improved(0, 0),
  identical(nrow(pc_improvements(pc_compare(pair(1, 1)[0L, ], FALSE), FALSE)), 0L))
# Both limits apply to the medians, never to the ratio rounded for display:
# 0.8999502 and 1.1000498 show as 0.9 and 1.1 and still count, exactly 0.90
# and 1.10 do not. A difference just below 0.01 s or 1 MiB is not enough.
shown <- function(...) compare(...)$ratio
stopifnot(improved(2.009, 1.808), identical(shown(2.009, 1.808), 0.9),
  improved(100, 89.999), !improved(100, 90), !improved(100, 90.001), !improved(0.3, 0.27),
  improved(c(2.009, 1, 3), c(1.808, 1, 3)),
  improved(1000 * mib, 899.99 * mib, "bytes", "process_peak_bytes"),
  !improved(1000 * mib, 900 * mib, "bytes", "process_peak_bytes"),
  !improved(1000 * mib, 900.01 * mib, "bytes", "process_peak_bytes"),
  improved(0.03, 0.02), !improved(0.03, 0.02001),
  improved(5 * mib, 4 * mib, "bytes", "rds_bytes"), !improved(5 * mib, 4 * mib + 1, "bytes", "rds_bytes"),
  !improved(0, 1), !improved(2.009, 1.808, smoke = TRUE),
  identical(flag(2.009, 2.21), "> 1.10"), identical(shown(2.009, 2.21), 1.1),
  identical(flag(100, 110.001), "> 1.10"), identical(flag(100, 110), ""), identical(flag(100, 109.999), ""),
  identical(flag(1000 * mib, 1100.01 * mib, "bytes", "process_peak_bytes"), "> 1.10"),
  identical(flag(1000 * mib, 1100 * mib, "bytes", "process_peak_bytes"), ""),
  identical(flag(1000 * mib, 1099.99 * mib, "bytes", "process_peak_bytes"), ""),
  identical(flag(0.03, 0.04), "> 1.10"), identical(flag(0.03, 0.03999), ""),
  identical(flag(5 * mib, 6 * mib - 1, "bytes", "rds_bytes"), ""))

# Machine: a GitHub Actions job is the GitHub runner, a Linux WSL2 kernel the
# maintainer's machine, anything else another machine.
wsl <- "5.15.167.4-microsoft-standard-WSL2"
stopifnot(identical(pc_machine("Linux", "true", "6.8.0-1017-azure"), "github"),
  identical(pc_machine("Linux", "", wsl), "maintainer"),
  identical(pc_machine("Linux", "", "6.8.0-49-generic"), "other"),
  identical(pc_machine("Linux", "", "4.4.0-19041-Microsoft"), "other"),
  identical(pc_machine("Darwin", "", character()), "other"),
  identical(pc_machine("Darwin", "true", character()), "github"))

# Run kind and eligibility: only Linux x86_64 on the maintainer's machine or a
# GitHub runner, with all parts at measurement size, may become a reference
# run; whether it does depends on its results (see the qualified runs below).
kind <- function(..., machine = "maintainer") pc_run_kind(..., machine = machine)
eligible <- function(...) pc_eligible(kind(...))
stopifnot(identical(names(kind("Linux", "x86_64", pc_parts, FALSE)),
                    c("platform", "linux_x86_64", "machine", "parts", "size")),
  is.null(kind("Linux", "x86_64", pc_parts, FALSE)$reference),
  eligible("Linux", "x86_64", pc_parts, FALSE), eligible("Linux", "amd64", pc_parts, FALSE),
  eligible("Linux", "x86_64", pc_parts, FALSE, machine = "github"),
  !eligible("Linux", "x86_64", pc_parts, FALSE, machine = "other"),
  !pc_eligible(within(unclass(kind("Linux", "x86_64", pc_parts, FALSE)), machine <- NULL)),
  !eligible("Linux", "x86_64", "new", FALSE), !eligible("Linux", "x86_64", pc_parts, TRUE),
  !eligible("Linux", "aarch64", pc_parts, FALSE), !eligible("Darwin", "arm64", pc_parts, FALSE),
  identical(kind("Linux", "aarch64", pc_parts, FALSE)$linux_x86_64, "FALSE"),
  identical(kind("Darwin", "arm64", pc_parts, FALSE)$platform, "macOS arm64"),
  identical(kind("Linux", "x86_64", pc_parts, TRUE)$size, "quick"))

# Headline: from the derived fields reference, failed and missing; it names
# the machine of every Linux x86_64 run.
headline <- function(..., reference = "FALSE", failed = "none", missing = "none") {
  pc_headline(c(kind(...), list(reference = reference, failed = failed, missing = missing)))
}
stopifnot(identical(headline("Linux", "x86_64", pc_parts, FALSE, reference = "TRUE"),
                    "Reference run – maintainer's machine (WSL2)"),
  identical(headline("Linux", "x86_64", pc_parts, FALSE, machine = "github", reference = "TRUE"),
            "Reference run – GitHub runner (fallback)"),
  identical(headline("Linux", "x86_64", pc_parts, FALSE, failed = "v09"),
            "Not acceptance evidence (Linux x86_64, maintainer's machine (WSL2), parts: new,performance,shared,v09, incomplete)"),
  identical(headline("Linux", "x86_64", pc_parts, FALSE, missing = "v09 (not run)"),
            "Not acceptance evidence (Linux x86_64, maintainer's machine (WSL2), parts: new,performance,shared,v09, incomplete)"),
  identical(headline("Linux", "x86_64", pc_parts, FALSE, machine = "other"),
            "Not acceptance evidence (Linux x86_64, other machine, parts: new,performance,shared,v09)"),
  identical(headline("Linux", "x86_64", "new", FALSE, machine = "github"),
            "Not acceptance evidence (Linux x86_64, GitHub runner, parts: new)"),
  identical(headline("Darwin", "arm64", "new", FALSE, machine = "other"), "Not acceptance evidence (macOS arm64, parts: new)"),
  identical(headline("Linux", "x86_64", pc_parts, TRUE, failed = "v09"), "Smoke run – not a measurement"))

# Arguments: parts run in their fixed order, all by default.
parsed <- pc_parse_args(c("--parts", "new", "--quick", "p.tar.gz", "c.tar.gz", "deps", "out"))
stopifnot(identical(parsed$parts, "new"), isTRUE(parsed$quick), identical(parsed$out, "out"),
  isFALSE(pc_parse_args(c("--parts", "new", "p", "c", "d", "o"))$quick),
  identical(pc_parse_args(c("--summarize", "out")), list(summarize = TRUE, out = "out")),
  identical(pc_parse_args(c("--parts", "performance,new", "p", "c", "d", "o"))$parts, c("new", "performance")),
  identical(pc_parse_args(c("p", "c", "d", "o"))$parts, pc_parts),
  identical(pc_parse_args(c("--parts", "v09,shared", "--quick", "p", "c", "d", "o"))$parts, c("shared", "v09")),
  grepl("Unknown part", error_of(pc_parse_args(c("--parts", "old", "p", "c", "d", "o")))),
  grepl("Usage", error_of(pc_parse_args(c("--parts", "new", "p", "c", "d")))),
  grepl("Usage", error_of(pc_parse_args(c("--parts", "new", "--fast", "p", "c", "d", "o")))),
  identical(pc_parse_args(c("--combine", "o", "a", "b")),
            list(summarize = FALSE, combine = TRUE, out = "o", runs = c("a", "b"))),
  grepl("Usage", error_of(pc_parse_args(c("--combine", "o")))))

# Remeasurement: a "> 1.10" flag is confirmed only if the remeasurement flags
# it again; counters are not measured again.
passes <-function(first, again, unit = "seconds", metric = "fit_seconds") {
  pc_compare_passes(rbind(data.frame(pair(first[[1L]], first[[2L]], unit, metric), pass = "first"),
                          if (length(again)) data.frame(pair(again[[1L]], again[[2L]], unit, metric), pass = "remeasure")),
                    smoke = FALSE)
}
stopifnot(identical(passes(list(1, 1.2), list(1, 1.3))$status, "confirmed"),
  identical(passes(list(1, 1.2), list(1, 1.3))$remeasure_ratio, 1.3),
  identical(passes(list(1, 1.2), list(1, 1.05))$status, "not confirmed"),
  identical(passes(list(1, 1.2), list(1, 1.05))$remeasure_flag, ""),
  identical(passes(list(1, 1.2), NULL)$status, "not remeasured"), is.na(passes(list(1, 1.2), NULL)$remeasure_ratio),
  identical(passes(list(1, 1.05), NULL)$status, ""),
  # A one-sided remeasurement (1.0 -> 1.3 s, then a repeat on one release
  # only) is no repeat: the first-pass flag stays, without a repeat ratio.
  identical(passes(list(1, 1.3), list(1, numeric()))$status, "not remeasured"),
  is.na(passes(list(1, 1.3), list(1, numeric()))$remeasure_ratio),
  is.na(passes(list(1, 1.3), list(1, numeric()))$remeasure_flag),
  identical(passes(list(1, 1.3), list(1, numeric()))$flag, "> 1.10"),
  identical(passes(list(1, 1.3), list(numeric(), 1.05))$status, "not remeasured"),
  is.na(passes(list(1, 1.3), list(numeric(), 1.05))$remeasure_ratio),
  identical(passes(list(1, 1.3), list(1, NA))$status, "not remeasured"),
  identical(passes(list(1, 1.3), list(NA, 1.3))$status, "not remeasured"),
  identical(passes(list(1, 1.3), list(NA, NA))$status, "not remeasured"),
  is.na(passes(list(1, 1.3), list(NA, NA))$remeasure_ratio),
  identical(passes(list(1, 1.3), list(1, 1.05))$status, "not confirmed"),
  identical(passes(list(4, 5), list(4, 5), "count", "fits")$status, ""),
  identical(pc_remeasure_cases(pc_compare(rbind(pair(1, 1.2), transform(pair(1, 1.3), case = "y"),
                                                transform(pair(1, 1), case = "z"),
                                                transform(pair(4, 5, "count", "fits"), case = "w")), FALSE)),
            c("x", "y")))

# Part performance: performance.R takes the starter's libraries, candidate
# first; outside Linux x86_64 it gets --smoke, and --quick changes nothing.
part_context <- function(linux, quick = FALSE, part = "performance") {
  list(previous_lib = "/o/previous-lib", candidate_lib = "/o/candidate-lib", deps = "/deps", dir = file.path("/o", part),
       quick = quick, linux_x86_64 = linux, tools = "/t", previous_version = "1.0.0")
}
mac <- pc_performance_command(part_context(FALSE))
linux <- pc_performance_command(part_context(TRUE))
stopifnot(identical(mac$args, c("--vanilla", shQuote("/t/performance.R"), shQuote("/o/candidate-lib"),
                                shQuote("/o/previous-lib"), shQuote("/o/performance/output"),
                                "--previous-version", "1.0.0", "--smoke")),
  identical(mac$env, paste0("R_LIBS=", shQuote(paste("/o/candidate-lib", "/deps", sep = .Platform$path.sep)))),
  identical(linux$args, mac$args[-length(mac$args)]), identical(linux$env, mac$env),
  identical(pc_performance_command(part_context(TRUE, quick = TRUE)), linux),
  identical(pc_performance_command(part_context(FALSE, quick = TRUE)), mac),
  identical(pc_performance_failed(c("Release evidence: FALSE ", "current binary_inductive ", "current 3_cross_ovo ",
                                    "Error: Command failed; see /o/current-3_cross_ovo-process.log")), "3_cross_ovo"),
  identical(pc_performance_failed("Error: OUTPUT must be empty."), character()),
  identical(pc_performance_command(c(part_context(TRUE), list(cases = c("binary_cross", "3_cross_ovo"))))$args,
            c(linux$args, "--cases", "binary_cross,3_cross_ovo")))

# A case has only the phases its input runs: outer resampling for unfrozen
# workflows, schema and encoding with a schema.
applicable <- function(...) pc_performance_metrics(list(...))
core <- c("fit_seconds", "predict_seconds", "rds_bytes", pc_performance_counters)
stopifnot(identical(applicable(method = "binary"), core),
  identical(applicable(integration = TRUE), c(core[1:2], "outer_seconds", core[-(1:2)])),
  identical(applicable(integration = TRUE, frozen = TRUE), core),
  identical(applicable(integration = TRUE, frozen = TRUE, schema = list(outcome = "truth")),
            c(core[1:2], "schema_seconds", "encode_seconds", "decode_seconds", core[-(1:2)])),
  identical(length(applicable(integration = TRUE, schema = list())), 10L))

# Its reader takes the single values per iteration from <release>-<case>-runs.csv
# in plan order, without the warm-up; the process peak counts once per case.
fixtures <- file.path(tools, "performance-comparison-fixtures")
long <- read_part_performance(file.path(fixtures, "performance"))
peaks <- long[long$metric == "process_peak_bytes", ]
workflow <- long[long$case == "workflow_binary_inductive", ]
stopifnot(identical(names(long), c("part", pc_long_columns)), identical(unique(long$part), "performance"),
  identical(unique(long$case), c("workflow_binary_inductive", "binary_inductive")),
  identical(nrow(long), 2L * (7L * 3L + 1L) + 2L * (6L * 3L + 1L)), identical(sort(unique(long$run)), 1:3),
  identical(unique(workflow$metric), c(applicable(integration = TRUE), "process_peak_bytes")),
  !any(c("outer_seconds", "schema_seconds") %in% long$metric[long$case == "binary_inductive"]),
  identical(unique(long$library), c("previous", "candidate")),
  identical(peaks$value, c(3e8, 4e8, 1.5e8, 1.51e8)), all(is.na(peaks$run)), identical(unique(peaks$unit), "bytes"),
  identical(workflow$value[workflow$library == "candidate" & workflow$metric == "fit_seconds"], c(0.25, 0.26, 0.27)),
  identical(workflow$value[workflow$library == "previous" & workflow$metric == "retained_models"], c(1, 1, 1)),
  identical(unique(long$unit[long$metric %in% c("fit_count", "retained_models", "outer_fit_count")]), "count"),
  identical(unique(long$unit[endsWith(long$metric, "_seconds")]), "seconds"),
  identical(unique(long$unit[long$metric == "rds_bytes"]), "bytes"),
  identical(nrow(read_part_performance(tempfile())), 0L))

# run-benchmarks-v09.sh, with a stub Rscript that fails the candidate's
# pairwise-fixed: each part runs only its cases, previous before candidate;
# BENCH_QUICK=1 sets BENCH_REPS=1 and skips the tuned cases; a failed case
# makes the exit status 1; /usr/bin/time reports the process peak.
stub <- tempfile()
dir.create(stub)
writeLines(c("#!/bin/sh", 'echo "$R_LIBS ${BENCH_REPS:-unset} $*"',
             'case "$R_LIBS $*" in cand:*" pairwise fixed "*) exit 3 ;; esac'), file.path(stub, "Rscript"))
Sys.chmod(file.path(stub, "Rscript"), "755")
runner <- function(part, quick, cases = "") {
  out <- tempfile()
  lines <- suppressWarnings(system2("sh", c(shQuote(file.path(tools, "run-benchmarks-v09.sh")), "cand", "prev", "deps",
                                            shQuote(out), part), stdout = TRUE, stderr = TRUE,
    env = c(paste0("PATH=", shQuote(paste(stub, Sys.getenv("PATH"), sep = ":"))), paste0("BENCH_QUICK=", quick),
            paste0("BENCH_CASES=", cases))))
  list(lines = as.vector(lines), status = attr(lines, "status") %||% 0L, out = out)
}
labels <- function(part, cases) paste0(part, "-", c("previous", "candidate"), "-", rep(cases, each = 2L))
fixed <- c("ivap-fixed", "binary-fixed", "pairwise-fixed", "ovo-fixed", "ovr-fixed", "regression-fixed")
v09 <- paste0(rep(c("binary", "pairwise", "ovo", "regression"), each = 4L), "-",
              rep(c("holdout", "ensemble"), each = 2L), "-", c("matched", "full"))
shared_quick <- runner("shared", 1)
shared_full <- runner("shared", 0)
v09_quick <- runner("v09", 1)
v09_full <- runner("v09", 0)
# BENCH_CASES keeps only the named cases, in the runner's order.
shared_some <- runner("shared", 0, "ovo-fixed,binary-grid")
v09_some <- runner("v09", 0, "tuned-ensemble-full")
stopifnot(identical(shared_some$lines, paste("done", labels("shared", c("binary-grid", "ovo-fixed")))),
  identical(shared_some$status, 0L), identical(v09_some$lines, paste("done", labels("v09", "tuned-ensemble-full"))))
expected <- paste("done", labels("shared", fixed))
expected[expected == "done shared-candidate-pairwise-fixed"] <- "FAILED shared-candidate-pairwise-fixed"
stopifnot(identical(shared_quick$lines, expected), identical(shared_quick$status, 1L),
  identical(length(shared_full$lines), 24L), identical(shared_full$status, 1L),
  identical(sum(grepl("-(grid|bayes)$", shared_full$lines)), 12L),
  identical(v09_quick$lines, paste("done", labels("v09", v09))), identical(v09_quick$status, 0L),
  identical(v09_full$lines, paste("done", labels("v09", c(v09, "tuned-ensemble-full")))), identical(v09_full$status, 0L),
  identical(readLines(file.path(shared_quick$out, "shared-previous-binary-fixed.log")),
            paste("prev:deps 1 --vanilla tools/benchmark-shared-v09.R binary fixed",
                  file.path(shared_quick$out, "shared-previous-binary-fixed.rds"))),
  identical(sub("^(\\S+) \\S+ ", "\\1 ", readLines(file.path(v09_full$out, "v09-candidate-tuned-ensemble-full.log"))),
            paste("cand:deps --vanilla tools/benchmark-v09.R tuned ensemble full",
                  file.path(v09_full$out, "v09-candidate-tuned-ensemble-full.rds"))),
  !is.na(pc_parse_time(readLines(file.path(v09_quick$out, "v09-candidate-ovo-holdout-full.time")))),
  grepl("Unknown part", paste(runner("new", 0)$lines, collapse = " ")))
# The catalog of expected cases matches what the runner runs per part and size.
ran <- function(result, part, library) pc_runner_cases(grep(paste0("-", library, "-"), result$lines, value = TRUE), part)
stopifnot(identical(pc_expected_cases("shared", FALSE), ran(shared_full, "shared", "previous")),
  identical(pc_expected_cases("shared", TRUE), ran(shared_quick, "shared", "previous")),
  identical(pc_expected_cases("v09", FALSE), ran(v09_full, "v09", "candidate")),
  identical(pc_expected_cases("v09", TRUE), ran(v09_quick, "v09", "candidate")))

# A first pass ignores a BENCH_CASES filter inherited from the caller; a
# remeasurement runs only its flagged cases, on both releases.
run_from_starter <- function(part, cases = NULL) {
  context <- modifyList(part_context(FALSE, part = part), list(tools = tools, dir = tempfile()))
  context$cases <- cases
  command <- pc_runner_command(context, part)
  env <- command$env
  env[startsWith(env, "PATH=")] <- paste0("PATH=", shQuote(paste(stub, Sys.getenv("PATH"), sep = ":")))
  lines <- suppressWarnings(system2("sh", command$args, stdout = TRUE, stderr = TRUE, env = env))
  unlink(context$dir, recursive = TRUE)
  lines
}
Sys.setenv(BENCH_CASES = "binary-grid")
stale_shared <- run_from_starter("shared")
stale_v09 <- run_from_starter("v09")
flagged <- run_from_starter("shared", c("binary-grid", "ovo-fixed"))
Sys.unsetenv("BENCH_CASES")
stopifnot(identical(length(grep("^(done|FAILED) shared-previous-", stale_shared)), 12L),
  identical(length(grep("^(done|FAILED) shared-candidate-", stale_shared)), 12L),
  identical(length(grep("^done v09-previous-", stale_v09)), 17L),
  identical(length(grep("^done v09-candidate-", stale_v09)), 17L),
  identical(flagged, paste("done", labels("shared", c("binary-grid", "ovo-fixed")))))
# Every measuring process of the runner gets exactly the thread list of
# single-thread.env, whatever the caller's environment holds.
env_stub <- tempfile()
dir.create(env_stub)
writeLines(c("#!/bin/sh", "env | grep '_THREADS=' | sort"), file.path(env_stub, "Rscript"))
Sys.chmod(file.path(env_stub, "Rscript"), "755")
env_out <- tempfile()
env_status <- system2("sh", c(shQuote(file.path(tools, "run-benchmarks-v09.sh")), "cand", "prev", "deps", shQuote(env_out),
                              "shared"), stdout = FALSE, stderr = FALSE,
  env = c(paste0("PATH=", shQuote(paste(env_stub, Sys.getenv("PATH"), sep = ":"))), "BENCH_QUICK=1",
          "BENCH_CASES=ivap-fixed", "BLIS_NUM_THREADS=8", "OMP_NUM_THREADS=8"))
stopifnot(identical(env_status, 0L),
  identical(readLines(file.path(env_out, "shared-candidate-ivap-fixed.log")),
            sort(paste0(names(threads), "=", threads))))
unlink(c(env_stub, env_out), recursive = TRUE)
# Workers start under the library setup the probe checked (--vanilla): a user
# profile that prepends a library changes nothing. A real Rscript runs a stand-in
# for benchmark-shared-v09.R that records the first library on its path.
profile_dir <- tempfile()
dir.create(file.path(profile_dir, "tools"), recursive = TRUE)
dir.create(file.path(profile_dir, "fake"))
dir.create(file.path(profile_dir, "previous-lib"))
dir.create(file.path(profile_dir, "candidate-lib"))
writeLines('args <- commandArgs(trailingOnly = TRUE); saveRDS(.libPaths()[[1L]], args[[length(args)]])',
           file.path(profile_dir, "tools", "benchmark-shared-v09.R"))
writeLines(sprintf('.libPaths(c("%s", .libPaths()))', file.path(profile_dir, "fake")), file.path(profile_dir, "profile.R"))
profile_out <- file.path(profile_dir, "out")
owd <- setwd(profile_dir)
profile_status <- system2("sh", c(shQuote(file.path(tools, "run-benchmarks-v09.sh")), shQuote(file.path(profile_dir, "candidate-lib")),
                                  shQuote(file.path(profile_dir, "previous-lib")), shQuote(profile_dir), shQuote(profile_out),
                                  "shared"), stdout = FALSE, stderr = FALSE,
  env = c(paste0("PATH=", shQuote(paste(R.home("bin"), Sys.getenv("PATH"), sep = ":"))), "BENCH_QUICK=1",
          "BENCH_CASES=ivap-fixed", paste0("R_PROFILE_USER=", shQuote(file.path(profile_dir, "profile.R")))))
setwd(owd)
stopifnot(identical(profile_status, 0L),
  identical(normalizePath(readRDS(file.path(profile_out, "shared-previous-ivap-fixed.rds"))),
            normalizePath(file.path(profile_dir, "previous-lib"))),
  identical(normalizePath(readRDS(file.path(profile_out, "shared-candidate-ivap-fixed.rds"))),
            normalizePath(file.path(profile_dir, "candidate-lib"))))
unlink(profile_dir, recursive = TRUE)
unlink(c(stub, shared_quick$out, shared_full$out, v09_quick$out, v09_full$out, shared_some$out, v09_some$out),
       recursive = TRUE)

# The full catalog: 9 new, 64 performance, 12 shared and 17 v09 cases; a smoke
# run keeps the documented exclusions (the tuned cases of shared and v09).
catalog <- lapply(stats::setNames(nm = pc_parts), pc_expected_cases, quick = FALSE)
smoke_catalog <- lapply(stats::setNames(nm = pc_parts), pc_expected_cases, quick = TRUE)
stopifnot(identical(lengths(catalog), c(new = 9L, performance = 64L, shared = 12L, v09 = 17L)),
  identical(lengths(smoke_catalog), c(new = 9L, performance = 64L, shared = 6L, v09 = 16L)),
  !any(vapply(catalog, anyDuplicated, 0L) > 0L), identical(catalog$new, pc_new_cases$case),
  all(utils::read.csv(file.path(fixtures, "performance", "output", "plan.csv"))$case %in%
        catalog$performance),
  all(c("workflow_pair_10_cross_full", "regression_cross_epsilon01", "3_cross_ovo_brier_p2",
        "workflow_ovr_frozen_encoded", "workflow_regression_cross_full") %in% catalog$performance))

# Coverage compares the cases measured on each release with the expected ones
# as sets: an empty part misses every case on both releases, a case measured
# only on one release is missing on the other, and a duplicate does not hide
# an omission.
measured <- function(previous, candidate) {
  data.frame(case = c(previous, candidate), library = rep(c("previous", "candidate"), c(length(previous), length(candidate))),
             run = 1L, metric = "fit_seconds", value = 1, unit = "seconds")
}
stopifnot(identical(pc_missing_cases(pc_empty_long()[-1L], c("a", "b")),
                    list(previous = c("a", "b"), candidate = c("a", "b"))),
  identical(pc_missing_cases(measured(c("a", "b"), "a"), c("a", "b")), list(previous = character(), candidate = "b")),
  identical(pc_missing_cases(measured(c("a", "a", "b"), c("a", "b", "c")), c("a", "b", "c")),
            list(previous = "c", candidate = character())),
  identical(pc_missing_cases(measured(c("b", "a", "x"), c("a", "b")), c("a", "b")),
            list(previous = character(), candidate = character())))

# The starter runs the runner from the repository root with its own Rscript
# first on PATH, only the part's cases, and BENCH_QUICK under --quick. A first
# pass sets BENCH_CASES empty, so an inherited filter never applies.
command <- pc_runner_command(part_context(FALSE, part = "shared"), "shared")
stopifnot(identical(command$args, c(shQuote("/t/run-benchmarks-v09.sh"), shQuote("/o/candidate-lib"),
                                    shQuote("/o/previous-lib"), shQuote("/deps"), shQuote("/o/shared/output"),
                                    "shared")),
  identical(command$env, c(paste0("PATH=", shQuote(paste(R.home("bin"), Sys.getenv("PATH"), sep = .Platform$path.sep))),
                           "BENCH_QUICK=0", "BENCH_CASES=")),
  identical(pc_runner_command(part_context(TRUE, quick = TRUE, part = "v09"), "v09")$env[[2L]], "BENCH_QUICK=1"),
  identical(pc_runner_command(part_context(TRUE, part = "v09"), "v09")$args[[6L]], "v09"),
  identical(pc_runner_command(c(part_context(TRUE, part = "shared"), list(cases = c("binary-grid", "ovo-fixed"))),
                              "shared")$env, c(command$env[1:2], "BENCH_CASES=binary-grid,ovo-fixed")),
  identical(pc_runner_cases(c("done shared-previous-binary-grid", "FAILED shared-candidate-binary-grid",
                              "FAILED shared-previous-ovo-fixed", "FAILED shared-candidate-ovo-fixed",
                              "FAILED v09-candidate-ovo-holdout-full", "Unknown part: x"), "shared", "FAILED"),
            c("binary-grid", "ovo-fixed")),
  identical(pc_runner_cases(c("done v09-previous-tuned-ensemble-full", "FAILED v09-candidate-binary-holdout-full"),
                            "v09"), c("tuned-ensemble-full", "binary-holdout-full")))

# Readers of parts shared and v09: the single values of each case and library
# from its RDS, in log order; the process peak from its .time file (BSD bytes
# or GNU kilobytes) once per case and library; no row for a phase or counter
# the case does not have.
shared <- read_part_shared(file.path(fixtures, "shared"))
ivap <- shared[shared$case == "ivap-fixed", ]
grid <- shared[shared$case == "binary-grid", ]
stopifnot(identical(names(shared), c("part", pc_long_columns)), identical(unique(shared$part), "shared"),
  identical(unique(shared$case), c("ivap-fixed", "binary-grid")), identical(unique(shared$library), c("previous", "candidate")),
  identical(unique(grid$metric), c("fit_seconds", "predict_seconds", "outer_seconds", "rds_bytes", "base_fits",
                                   "retained", "process_peak_bytes")),
  identical(unique(ivap$metric), c("fit_seconds", "predict_seconds", "rds_bytes", "process_peak_bytes")),
  identical(nrow(shared), 2L * (3L * 3L + 1L) + 2L * (6L * 3L + 1L)),
  identical(grid$value[grid$library == "candidate" & grid$metric == "fit_seconds"], c(1.3, 1.25, 1.2)),
  identical(grid$run[grid$library == "candidate" & grid$metric == "fit_seconds"], 1:3),
  identical(grid$value[grid$metric == "process_peak_bytes"], c(314572800, 1536 * 1024 * 200)),
  all(is.na(shared$run[shared$metric == "process_peak_bytes"])),
  identical(unique(shared$unit[shared$metric %in% c("base_fits", "retained")]), "count"),
  identical(unique(shared$unit[shared$metric == "rds_bytes"]), "bytes"),
  identical(nrow(read_part_shared(tempfile())), 0L))
v09_long <- read_part_v09(file.path(fixtures, "v09"))
holdout <- v09_long[v09_long$case == "binary-holdout-matched", ]
tuned <- v09_long[v09_long$case == "tuned-ensemble-full", ]
v09_counters <- c("composition_base_fits", "postprocessor_fits", "retained_pairs")
stopifnot(identical(names(v09_long), c("part", pc_long_columns)), identical(unique(v09_long$part), "v09"),
  identical(unique(v09_long$case), c("binary-holdout-matched", "tuned-ensemble-full")),
  identical(unique(holdout$metric), c("fit_seconds", "predict_seconds", "outer_seconds", "fit_heap_bytes",
                                      "predict_heap_bytes", "outer_heap_bytes", "rds_bytes", v09_counters,
                                      "process_peak_bytes")),
  identical(unique(tuned$metric), c(unique(holdout$metric)[1:10], "tuning_observed_base_fits", "process_peak_bytes")),
  identical(holdout$value[holdout$library == "previous" & holdout$metric == "fit_heap_bytes"], c(50.3, 50.4, 50.3) * 1048576),
  identical(unique(v09_long$unit[endsWith(v09_long$metric, "_heap_bytes")]), "bytes"),
  identical(unique(v09_long$unit[v09_long$metric %in% c(v09_counters, "tuning_observed_base_fits")]), "count"),
  identical(tuned$value[tuned$metric == "tuning_observed_base_fits"], c(16, 16, 16, 20, 20, 20)),
  identical(holdout$value[holdout$metric == "process_peak_bytes"], c(2e8, 2048 * 1024 * 100)),
  identical(nrow(read_part_v09(tempfile())), 0L))
# Every case of parts shared and v09 must have loaded vennabers from its own
# release's library, <out>/<release>-lib/vennabers, in the version run.csv
# records for that archive. The path is compared by its last two parts, so a
# run that was moved (such as a CI output; the fixtures were "measured" in /o)
# still reads. A mismatch, or an RDS without these fields, is skipped like an
# unreadable output and named with its file.
loaded <- function(part, file) readRDS(file.path(fixtures, part, "output", file))[c("package", "library")]
loaded_error <- function(part, file, edit) {
  out <- tempfile()
  dir.create(out)
  on.exit(unlink(out, recursive = TRUE))
  file.copy(file.path(fixtures, c("run.csv", part)), out, recursive = TRUE)
  path <- file.path(out, part, "output", file)
  saveRDS(edit(readRDS(path)), path, version = 3L)
  error_of(pc_part_steps[[part]]$read(file.path(out, part)))
}
set_loaded <- function(package = NULL, library = NULL) function(x) {
  if (!is.null(package)) x$package <- package
  if (!is.null(library)) x$library <- library
  x
}
stopifnot(identical(loaded("shared", "shared-candidate-ivap-fixed.rds"),
                    list(package = "1.1.0", library = "/o/candidate-lib/vennabers")),
  identical(loaded("v09", "v09-previous-tuned-ensemble-full.rds"),
            list(package = "1.0.0", library = "/o/previous-lib/vennabers")),
  identical(loaded_error("shared", "shared-candidate-ivap-fixed.rds", set_loaded(library = "/home/me/R/library/vennabers")),
            "shared-candidate-ivap-fixed.rds: loaded vennabers 1.1.0 from /home/me/R/library/vennabers, not 1.1.0 from candidate-lib"),
  identical(loaded_error("v09", "v09-candidate-binary-holdout-matched.rds", set_loaded(library = "/o/previous-lib/vennabers")),
            "v09-candidate-binary-holdout-matched.rds: loaded vennabers 1.1.0 from /o/previous-lib/vennabers, not 1.1.0 from candidate-lib"),
  identical(loaded_error("v09", "v09-previous-tuned-ensemble-full.rds", set_loaded(package = "1.1.0")),
            "v09-previous-tuned-ensemble-full.rds: loaded vennabers 1.1.0 from /o/previous-lib/vennabers, not 1.0.0 from previous-lib"),
  identical(loaded_error("shared", "shared-previous-binary-grid.rds", function(x) x[setdiff(names(x), c("package", "library"))]),
            "shared-previous-binary-grid.rds: loaded vennabers unknown from unknown, not 1.0.0 from previous-lib"),
  identical(loaded_error("shared", "shared-previous-binary-grid.rds", set_loaded(library = "/o/previous-lib/other")),
            "shared-previous-binary-grid.rds: loaded vennabers 1.0.0 from /o/previous-lib/other, not 1.0.0 from previous-lib"))

# Sizes: --quick divides the rows by 100; the CVAR prediction keeps 1e4 calibration rows.
quick <- v11_sizes(pc_new_cases, quick = TRUE)
full <- v11_sizes(pc_new_cases, quick = FALSE)
predict_case <- pc_new_cases$method == "cvar_predict"
stopifnot(identical(nrow(pc_new_cases), 9L), !anyDuplicated(pc_new_cases$case),
  identical(quick$rows, pc_new_cases$rows / 100), identical(full$rows, pc_new_cases$rows),
  identical(quick$rows[predict_case], c(1e3, 1e4)), all(quick$calibration_rows[predict_case] == 1e4),
  all(full$calibration_rows[predict_case] == 1e4),
  identical(quick$calibration_rows[!predict_case], quick$rows[!predict_case]))

# Plan: fixed seeds, one RDS per case with its SHA-256, knots from the input.
tiny <- v11_sizes(data.frame(case = c("binary", "cross", "ties", "predict"),
                             method = c("ivap", "cvar", "ivap_ties", "cvar_predict"), rows = c(200, 200, 2000, 50)),
                  quick = FALSE)
dir <- tempfile()
dir.create(dir)
plan <- v11_write_plan(tiny, dir)
inputs <- file.path(dir, "inputs", paste0(plan$case, ".rds"))
stopifnot(identical(plan$case, tiny$case), identical(plan$rows, as.integer(tiny$rows)),
  identical(plan$knots, c(200L, 200L, length(unique(readRDS(inputs[[3L]])$score)), 10000L)), plan$knots[[3L]] < 1000L,
  identical(plan$sha256, unname(tools::sha256sum(inputs))),
  identical(utils::read.csv(file.path(dir, "plan.csv"))$sha256, plan$sha256),
  identical(readRDS(inputs[[1L]]), v11_input("ivap", 200, 200)),
  identical(sort(unique(readRDS(inputs[[2L]])$fold)), 1:5), identical(as.vector(table(readRDS(inputs[[2L]])$fold)), rep(40L, 5)),
  isTRUE(all(readRDS(inputs[[3L]])$score == round(readRDS(inputs[[3L]])$score, 3))),
  identical(dim(readRDS(inputs[[4L]])$new), c(50L, 5L)), identical(colnames(readRDS(inputs[[4L]])$new), as.character(1:5)),
  identical(length(readRDS(inputs[[4L]])$truth), 10000L),
  grepl("2 distinct scores, expected 3", error_of(v11_knots("x", "ivap", c(.1, .1, .2))), fixed = TRUE),
  identical(v11_knots("x", "ivap_ties", c(.1, .1, .2)), 2L))
unlink(dir, recursive = TRUE)

# --summarize on example raw outputs of part new rebuilds the summary byte for byte.
summarize_copy <- function(edit = function(out) NULL) {
  out <- tempfile()
  dir.create(out)
  file.copy(list.files(fixtures, full.names = TRUE), out, recursive = TRUE)
  edit(out)
  pc_summarize(out)
  out
}
read_bytes <- function(path) readBin(path, "raw", file.size(path))
rebuilt <- c("measurements.csv", "comparison.csv", "summary.md", "run.csv")
out <- summarize_copy()
first <- lapply(file.path(out, rebuilt), read_bytes)
pc_summarize(out)
stopifnot(identical(first, lapply(file.path(out, rebuilt), read_bytes)))
run <- pc_read_keys(file.path(out, "run.csv"))
comparison <- utils::read.csv(file.path(out, "comparison.csv"), na.strings = "")
summary <- readLines(file.path(out, "summary.md"))
case_rows <- grep("^\\| `", summary, value = TRUE)
peak <- comparison[comparison$case == "cvar-predict-1e5" & comparison$metric == "process_peak_bytes", ]
stopifnot(identical(run$wall_seconds_new, "750.5"), identical(run$exit_new, "0"), identical(run$failed_cases_new, ""),
  identical(run$end_utc, "2026-10-28T10:12:35.500Z"), identical(run$wall_seconds_total, "755.5"),
  identical(unique(utils::read.csv(file.path(out, "measurements.csv"))$part), "new"),
  identical(peak$flag, "> 1.10"), identical(peak$ratio, round(400 / 300, 4)),
  identical(comparison$metric[!is.na(comparison$flag)], c("predict_heap_bytes", "process_peak_bytes")),
  identical(comparison$note[comparison$case == "ivap-ties-1e7" & comparison$metric == "fit_seconds"], "below 10 ms"),
  "**Not acceptance evidence (macOS arm64, parts: new, incomplete)**" %in% summary,
  any(grepl("Wall time: new 0:12:30 (exit 0); total 0:12:36", summary, fixed = TRUE)),
  "- Failed: none" %in% summary,
  # The flagged case was never remeasured: missing work, which run.csv records alike.
  "- Missing: new remeasure (flagged but not remeasured: cvar-predict-1e5)" %in% summary,
  identical(run$missing, "new remeasure (flagged but not remeasured: cvar-predict-1e5)"),
  identical(run$failed, "none"), identical(run$reference, "FALSE"), identical(run$coverage_new, "checked"),
  identical(run$coverage_remeasure_new, ""),
  identical(length(case_rows), 9L), identical(sub("^\\| `([^`]+)`.*$", "\\1", case_rows), pc_new_cases$case),
  any(grepl("^\\| `cvar-predict-1e5` \\| 100,000 \\| 10,000 \\| 4\\.100 \\| 0\\.110 \\| 0\\.03 \\| 300\\.0 \\| 400\\.0 \\| 1\\.33 \\|.*\\| – \\| > 1\\.10 \\(heap not remeasured, peak not remeasured\\) \\|$",
            case_rows)),
  any(grepl("^\\| `ivap-1e6` \\| 1,000,000 \\| 1,000,000 \\| 1\\.000 \\| 0\\.510 \\| 0\\.51 \\|.*\\| 16\\.0 \\|  \\|$", case_rows)),
  any(grepl("^\\| `ivar-1e7` \\| – \\| – \\| – \\|", case_rows)),
  any(grepl("below 10 ms", case_rows[grepl("ivap-ties-1e7", case_rows)])),
  !any(grepl("Historical parts", summary)))

# A smoke run has no flags; a failed part is named with its cases.
smoke <- summarize_copy(function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run$size <- "quick"
  pc_write_keys(run, file.path(out, "run.csv"))
  status <- pc_read_keys(file.path(out, "new", "status.csv"))
  status$exit <- "1"
  status$failed_cases <- "ivap-1e7;ivar-1e7"
  pc_write_keys(status, file.path(out, "new", "status.csv"))
})
summary <- readLines(file.path(smoke, "summary.md"))
stopifnot("**Smoke run – not a measurement**" %in% summary,
  all(is.na(utils::read.csv(file.path(smoke, "comparison.csv"), na.strings = "")$flag)),
  "- Failed: new (cases: ivap-1e7, ivar-1e7)" %in% summary,
  identical(pc_read_keys(file.path(smoke, "run.csv"))$exit_new, "1"))
# --summarize over parts new and performance: the historical part shows its
# count and only its flagged rows.
both <- summarize_copy(function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run$parts <- "new,performance"
  pc_write_keys(run, file.path(out, "run.csv"))
})
run <- pc_read_keys(file.path(both, "run.csv"))
comparison <- utils::read.csv(file.path(both, "comparison.csv"), na.strings = "")
historical <- comparison[comparison$part == "performance", ]
flagged <- historical[!is.na(historical$flag), ]
summary <- readLines(file.path(both, "summary.md"))
stopifnot(identical(run$exit_performance, "0"), identical(run$wall_seconds_performance, "444"),
  identical(run$wall_seconds_total, "1200"),
  identical(unique(utils::read.csv(file.path(both, "measurements.csv"))$part), c("new", "performance")),
  identical(unique(historical$case), c("workflow_binary_inductive", "binary_inductive")),
  identical(flagged$metric, c("fit_seconds", "process_peak_bytes", "outer_fit_count")),
  identical(flagged$flag, c("> 1.10", "> 1.10", "counters differ")),
  all(flagged$case == "workflow_binary_inductive"),
  identical(historical$note[historical$case == "binary_inductive" & historical$metric == "predict_seconds"], "below 10 ms"),
  identical(sum(!is.na(historical$note)), 1L),
  "**Not acceptance evidence (macOS arm64, parts: new,performance, incomplete)**" %in% summary,
  any(grepl("Wall time: new 0:12:30 (exit 0), performance 0:07:24 (exit 0); total 0:20:00", summary, fixed = TRUE)),
  "- performance: 2 cases, 1 flagged, 0 confirmed, 1 improved" %in% summary,
  "| performance | `workflow_binary_inductive` | fit_seconds | 0.210 s | 0.260 s | 1.24 | > 1.10 | – | not remeasured |" %in% summary,
  "### Improvements" %in% summary,
  identical(grep("^\\| performance \\| `binary_inductive`", summary, value = TRUE),
            "| performance | `binary_inductive` | fit_seconds | 0.051 s | 0.041 s | 0.80 |"),
  "| performance | `workflow_binary_inductive` | process_peak_bytes | 286.1 MiB | 381.5 MiB | 1.33 | > 1.10 | – | not remeasured |" %in% summary,
  "| performance | `workflow_binary_inductive` | outer_fit_count | 3 | 3 | – | counters differ | – |  |" %in% summary,
  identical(length(grep("^\\| `", summary)), 9L))
# --summarize over all parts: shared and v09 show their counts, flagged rows
# and failed cases like part performance.
all_parts <- summarize_copy(function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run$parts <- paste(pc_parts, collapse = ",")
  pc_write_keys(run, file.path(out, "run.csv"))
})
run <- pc_read_keys(file.path(all_parts, "run.csv"))
measurements <- utils::read.csv(file.path(all_parts, "measurements.csv"), na.strings = "")
comparison <- utils::read.csv(file.path(all_parts, "comparison.csv"), na.strings = "")
summary <- readLines(file.path(all_parts, "summary.md"))
stopifnot(identical(unique(measurements$part), pc_parts),
  identical(unique(comparison$part), pc_parts),
  identical(run$exit_shared, "0"), identical(run$exit_v09, "1"), identical(run$failed_cases_v09, "ovo-holdout-full"),
  identical(run$wall_seconds_total, "1620"),
  identical(comparison$flag[comparison$part %in% c("shared", "v09") & !is.na(comparison$flag)],
            c("> 1.10", "counters differ")),
  "- shared: 2 cases, 1 flagged, 0 confirmed, 0 improved" %in% summary,
  "- v09: 2 cases, 1 flagged, 0 confirmed, 0 improved" %in% summary,
  identical(length(grep("^\\| [a-z0-9]+ \\| `[^`]+` \\| [a-z_]+ \\| [^|]+ \\| [^|]+ \\| [0-9.]+ \\|$", summary)), 1L),
  "| shared | `binary-grid` | fit_seconds | 1.000 s | 1.250 s | 1.25 | > 1.10 | – | not remeasured |" %in% summary,
  "| v09 | `tuned-ensemble-full` | tuning_observed_base_fits | 16 | 20 | – | counters differ | – |  |" %in% summary,
  "- Failed: v09 (cases: ovo-holdout-full)" %in% summary,
  any(grepl("shared 0:02:00 (exit 0), v09 0:05:00 (exit 1); total 0:27:00", summary, fixed = TRUE)))
# Without part new the table of the nine new cases stays, empty.
alone <- summarize_copy(function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run$parts <- "performance"
  pc_write_keys(run, file.path(out, "run.csv"))
  unlink(file.path(out, "new"), recursive = TRUE)
})
summary <- readLines(file.path(alone, "summary.md"))
stopifnot("- performance: 2 cases, 1 flagged, 0 confirmed, 1 improved" %in% summary,
  identical(length(grep("^\\| `[^`]+` \\| – \\| – \\| – \\|", summary)), 9L))

# The starter measures a part, then once more only its "> 1.10" cases into
# <part>-remeasure/, with their names in its status.csv; a smoke run never
# remeasures. Stub parts stand in for the measuring scripts.
original <- pc_part_steps
seen <- list()
pc_part_steps$new$run <- function(context) {
  seen[[length(seen) + 1L]] <<- context
  list(exit = 0L, failed_cases = character())
}
pc_part_steps$new$read <- function(dir) {
  rbind(pair(1, 1.2), transform(pair(1, 1), case = "y"), transform(pair(4, 5, "count", "fits"), case = "z"))
}
stage <- tempfile()
quick_stage <- tempfile()
dir.create(stage)
dir.create(quick_stage)
context <- part_context(FALSE)
context$dir <- NULL
cases <- suppressMessages(pc_run_with_remeasure("new", context, stage))
none <- suppressMessages(pc_run_with_remeasure("new", modifyList(context, list(quick = TRUE)), quick_stage))
status <- pc_read_keys(file.path(stage, "new-remeasure", "status.csv"))
stopifnot(identical(cases, "x"), identical(length(seen), 3L),
  identical(seen[[1L]]$dir, file.path(stage, "new")), is.null(seen[[1L]]$cases),
  identical(seen[[2L]]$dir, file.path(stage, "new-remeasure")), identical(seen[[2L]]$cases, "x"),
  identical(status$cases, "x"), identical(status$exit, "0"),
  is.null(pc_read_keys(file.path(stage, "new", "status.csv"))$cases),
  identical(none, character()), !dir.exists(file.path(quick_stage, "new-remeasure")))
# The stub measured none of the nine new cases: the first pass is incomplete.
first_status <- pc_read_keys(file.path(stage, "new", "status.csv"))
stopifnot(identical(first_status$exit, "1"),
  identical(first_status$missing_previous, paste(pc_new_cases$case, collapse = ";")),
  identical(first_status$missing_candidate, first_status$missing_previous),
  identical(status$missing_previous, ""), identical(status$missing_candidate, ""))
pc_part_steps <- original

# Coverage in the part result: shared lacks binary-grid on the candidate and
# its remeasurement lacks the flagged case on the previous release; v09 still
# runs after it and is complete. The run exits nonzero and the summary names
# the missing case with its release.
original <- pc_part_steps
ran_parts <- character()
pc_part_steps$shared$run <- function(context) {
  ran_parts <<- c(ran_parts, if (length(context$cases)) "shared-remeasure" else "shared")
  list(exit = 0L, failed_cases = character())
}
pc_part_steps$shared$read <- function(dir) {
  if (endsWith(dir, "-remeasure")) return(data.frame(part = "shared", measured("ivap-fixed", character())))
  cases <- pc_expected_cases("shared", FALSE)
  long <- measured(cases, setdiff(cases, "binary-grid"))
  long$value[long$case == "ivap-fixed" & long$library == "candidate"] <- 2
  data.frame(part = "shared", long)
}
pc_part_steps$v09$run <- function(context) {
  ran_parts <<- c(ran_parts, "v09")
  list(exit = 0L, failed_cases = character())
}
pc_part_steps$v09$read <- function(dir) {
  data.frame(part = "v09", measured(pc_expected_cases("v09", FALSE), pc_expected_cases("v09", FALSE)))
}
coverage <- tempfile()
dir.create(coverage)
context <- part_context(FALSE)
context$dir <- NULL
for (part in c("shared", "v09")) suppressMessages(pc_run_with_remeasure(part, context, coverage))
shared_status <- pc_read_keys(file.path(coverage, "shared", "status.csv"))
again_status <- pc_read_keys(file.path(coverage, "shared-remeasure", "status.csv"))
v09_status <- pc_read_keys(file.path(coverage, "v09", "status.csv"))
pc_write_keys(c(kind("Linux", "x86_64", c("shared", "v09"), FALSE),
                pc_read_keys(file.path(fixtures, "run.csv"))[-(1:5)]), file.path(coverage, "run.csv"))
summary <- suppressMessages(pc_summarize(coverage))
run <- pc_read_keys(file.path(coverage, "run.csv"))
stopifnot(identical(ran_parts, c("shared", "shared-remeasure", "v09")),
  identical(shared_status$exit, "1"), identical(shared_status$missing_previous, ""),
  identical(shared_status$missing_candidate, "binary-grid"),
  identical(again_status$cases, "ivap-fixed"), identical(again_status$exit, "1"),
  identical(again_status$missing_previous, ""), identical(again_status$missing_candidate, "ivap-fixed"),
  identical(v09_status$exit, "0"), identical(v09_status$missing_previous, ""),
  identical(run$missing_candidate_shared, "binary-grid"), identical(run$missing_candidate_remeasure_shared, "ivap-fixed"),
  identical(run$missing_previous_v09, ""),
  "- Failed: shared (missing on candidate: binary-grid); shared remeasure (missing on candidate: ivap-fixed)" %in% summary,
  identical(run$failed, "shared (missing on candidate: binary-grid); shared remeasure (missing on candidate: ivap-fixed)"),
  identical(run$missing, "none"), identical(run$coverage_shared, "checked"),
  identical(run$coverage_remeasure_shared, "checked"), identical(run$coverage_remeasure_v09, ""),
  !pc_run_ok(run))
pc_part_steps <- original
unlink(coverage, recursive = TRUE)

# --summarize with a remeasurement: the peak of cvar-predict-1e5 stays above
# 1.10 (confirmed), its heap does not (not confirmed).
remeasure <- function(exit) function(out) {
  dir <- file.path(out, "new-remeasure")
  dir.create(dir)
  long <- utils::read.csv(file.path(out, "new", "measurements.csv"))
  long <- long[long$case == "cvar-predict-1e5", ]
  long$value[long$library == "candidate" & long$metric == "predict_heap_bytes"] <- 66060288
  utils::write.csv(long, file.path(dir, "measurements.csv"), row.names = FALSE, na = "")
  pc_write_keys(list(start_utc = "2026-10-28T10:12:40.000Z", end_utc = "2026-10-28T10:13:40.000Z", wall_seconds = "60",
                     exit = exit, failed_cases = "", missing_previous = "", missing_candidate = "",
                     cases = "cvar-predict-1e5"), file.path(dir, "status.csv"))
}
again <- summarize_copy(remeasure("0"))
comparison <- utils::read.csv(file.path(again, "comparison.csv"), na.strings = "")
measurements <- utils::read.csv(file.path(again, "measurements.csv"), na.strings = "")
run <- pc_read_keys(file.path(again, "run.csv"))
summary <- readLines(file.path(again, "summary.md"))
row <- function(metric) comparison[comparison$case == "cvar-predict-1e5" & comparison$metric == metric, ]
stopifnot(identical(row("process_peak_bytes")$status, "confirmed"), identical(row("process_peak_bytes")$remeasure_flag, "> 1.10"),
  identical(row("predict_heap_bytes")$status, "not confirmed"), identical(row("predict_heap_bytes")$remeasure_ratio, 1.05),
  is.na(row("predict_seconds")$status), identical(row("predict_seconds")$remeasure_ratio, round(0.11 / 4.1, 4)),
  all(is.na(comparison$remeasure_ratio[comparison$case != "cvar-predict-1e5"])),
  identical(names(measurements), c("part", pc_long_columns, "pass")),
  identical(sum(measurements$pass == "remeasure"), 14L), identical(unique(measurements$part), "new"),
  identical(run$remeasured_new, "cvar-predict-1e5"), identical(run$exit_remeasure_new, "0"),
  identical(run$wall_seconds_remeasure_new, "60"), identical(run$wall_seconds_total, "820"),
  "- Remeasured: new 0:01:00 (exit 0; cases: cvar-predict-1e5)" %in% summary, "- Failed: none" %in% summary,
  "- Missing: none" %in% summary, identical(run$coverage_remeasure_new, "checked"),
  any(grepl("| > 1.10 (heap not confirmed, peak confirmed) |", summary, fixed = TRUE)))
failed_again <- summarize_copy(remeasure("1"))
failed_case <- summarize_copy(function(out) {
  remeasure("1")(out)
  status <- pc_read_keys(file.path(out, "new-remeasure", "status.csv"))
  status$failed_cases <- "cvar-predict-1e5"
  pc_write_keys(status, file.path(out, "new-remeasure", "status.csv"))
})
stopifnot("- Failed: new remeasure" %in% readLines(file.path(failed_again, "summary.md")),
  "- Failed: new remeasure (cases: cvar-predict-1e5)" %in% readLines(file.path(failed_case, "summary.md")))
unlink(failed_case, recursive = TRUE)

# A remeasurement with values on one release only confirms nothing: each
# flagged metric without a pair is "not remeasured", with an empty remeasure
# ratio, in comparison.csv and summary.md alike, and a rebuild keeps them.
# A case missing on a release fails the remeasurement as before; a single
# metric missing in a covered case is missing work.
drop_remeasured <- function(library, metrics = NULL) function(out) {
  path <- file.path(out, "new-remeasure", "measurements.csv")
  long <- utils::read.csv(path)
  gone <- long$library == library & (if (is.null(metrics)) TRUE else long$metric %in% metrics)
  utils::write.csv(long[!gone, ], path, row.names = FALSE, na = "")
}
one_sided <- function(library, missing) {
  out <- summarize_copy(function(out) {
    remeasure("1")(out)
    drop_remeasured(library)(out)
    status <- pc_read_keys(file.path(out, "new-remeasure", "status.csv"))
    status[[missing]] <- "cvar-predict-1e5"
    pc_write_keys(status, file.path(out, "new-remeasure", "status.csv"))
  })
  first <- lapply(file.path(out, rebuilt), read_bytes)
  pc_summarize(out)
  list(out = out, comparison = utils::read.csv(file.path(out, "comparison.csv"), na.strings = ""),
       run = pc_read_keys(file.path(out, "run.csv")), summary = readLines(file.path(out, "summary.md")),
       rebuilt = identical(first, lapply(file.path(out, rebuilt), read_bytes)))
}
only_previous <- one_sided("candidate", "missing_candidate")
only_candidate <- one_sided("previous", "missing_previous")
for (result in list(only_previous, only_candidate)) {
  flagged <- result$comparison[result$comparison$case == "cvar-predict-1e5" & !is.na(result$comparison$flag), ]
  stopifnot(identical(flagged$metric, c("predict_heap_bytes", "process_peak_bytes")),
    identical(flagged$flag, c("> 1.10", "> 1.10")), identical(flagged$status, c("not remeasured", "not remeasured")),
    all(is.na(flagged$remeasure_ratio)), all(is.na(flagged$remeasure_flag)),
    all(is.na(result$comparison$remeasure_ratio)), result$rebuilt,
    any(grepl("| > 1.10 (heap not remeasured, peak not remeasured) |", result$summary, fixed = TRUE)),
    identical(result$run$exit_remeasure_new, "1"), identical(result$run$missing, "none"),
    identical(result$run$reference, "FALSE"), !pc_run_ok(result$run),
    paste("- Failed:", result$run$failed) %in% result$summary, "- Missing: none" %in% result$summary)
}
stopifnot(identical(only_previous$run$failed, "new remeasure (missing on candidate: cvar-predict-1e5)"),
  identical(only_candidate$run$failed, "new remeasure (missing on previous: cvar-predict-1e5)"))
one_metric <- summarize_copy(function(out) {
  remeasure("0")(out)
  drop_remeasured("candidate", "predict_heap_bytes")(out)
})
one_metric_first <- lapply(file.path(one_metric, rebuilt), read_bytes)
pc_summarize(one_metric)
one_metric_comparison <- utils::read.csv(file.path(one_metric, "comparison.csv"), na.strings = "")
one_metric_run <- pc_read_keys(file.path(one_metric, "run.csv"))
one_metric_summary <- readLines(file.path(one_metric, "summary.md"))
one_metric_row <- function(metric) one_metric_comparison[one_metric_comparison$case == "cvar-predict-1e5" & one_metric_comparison$metric == metric, ]
stopifnot(identical(one_metric_row("process_peak_bytes")$status, "confirmed"),
  identical(one_metric_row("process_peak_bytes")$remeasure_ratio, round(400 / 300, 4)),
  identical(one_metric_row("predict_heap_bytes")$status, "not remeasured"), is.na(one_metric_row("predict_heap_bytes")$remeasure_ratio),
  identical(one_metric_row("predict_heap_bytes")$flag, "> 1.10"),
  any(grepl("| > 1.10 (heap not remeasured, peak confirmed) |", one_metric_summary, fixed = TRUE)),
  identical(one_metric_run$failed, "none"), identical(one_metric_run$exit_remeasure_new, "0"),
  identical(one_metric_run$missing, "new remeasure (flagged metrics not remeasured: cvar-predict-1e5 predict_heap_bytes)"),
  paste("- Missing:", one_metric_run$missing) %in% one_metric_summary, !pc_run_ok(one_metric_run),
  identical(one_metric_first, lapply(file.path(one_metric, rebuilt), read_bytes)))
# A case the remeasurement names as failed is reported under Failed only,
# even when some of its metrics were remeasured.
failed_metric <- summarize_copy(function(out) {
  remeasure("1")(out)
  drop_remeasured("candidate", "predict_heap_bytes")(out)
  status <- pc_read_keys(file.path(out, "new-remeasure", "status.csv"))
  status$failed_cases <- "cvar-predict-1e5"
  pc_write_keys(status, file.path(out, "new-remeasure", "status.csv"))
})
failed_metric_run <- pc_read_keys(file.path(failed_metric, "run.csv"))
stopifnot(identical(failed_metric_run$failed, "new remeasure (cases: cvar-predict-1e5)"),
  identical(failed_metric_run$missing, "none"), !pc_run_ok(failed_metric_run))
# A remeasured time of 0 s on the previous release gives no ratio and so no
# usable comparison: "not remeasured" and missing work, also after a rebuild.
# 0 s on the candidate does give one: the slowdown is "not confirmed".
zero_again <- function(library) {
  out <- summarize_copy(function(out) {
    first <- file.path(out, "new", "measurements.csv")
    long <- utils::read.csv(first)
    time <- long$case == "cvar-predict-1e5" & long$metric == "predict_seconds"
    long$value[time] <- ifelse(long$library[time] == "previous", 0.005, 0.02)
    utils::write.csv(long, first, row.names = FALSE, na = "")
    remeasure("0")(out)
    again <- file.path(out, "new-remeasure", "measurements.csv")
    long <- utils::read.csv(again)
    long$value[long$library == library & long$metric == "predict_seconds"] <- 0
    utils::write.csv(long, again, row.names = FALSE, na = "")
  })
  first <- lapply(file.path(out, rebuilt), read_bytes)
  pc_summarize(out)
  comparison <- utils::read.csv(file.path(out, "comparison.csv"), na.strings = "")
  result <- list(time = comparison[comparison$case == "cvar-predict-1e5" & comparison$metric == "predict_seconds", ],
                 run = pc_read_keys(file.path(out, "run.csv")), summary = readLines(file.path(out, "summary.md")),
                 rebuilt = identical(first, lapply(file.path(out, rebuilt), read_bytes)))
  unlink(out, recursive = TRUE)
  result
}
zero_previous <- zero_again("previous")
zero_candidate <- zero_again("candidate")
stopifnot(identical(zero_previous$time$flag, "> 1.10"), identical(zero_previous$time$status, "not remeasured"),
  is.na(zero_previous$time$remeasure_ratio), is.na(zero_previous$time$remeasure_flag), zero_previous$rebuilt,
  any(grepl("(time not remeasured, heap not confirmed, peak confirmed)", zero_previous$summary, fixed = TRUE)),
  identical(zero_previous$run$missing, "new remeasure (flagged metrics not remeasured: cvar-predict-1e5 predict_seconds)"),
  paste("- Missing:", zero_previous$run$missing) %in% zero_previous$summary, !pc_run_ok(zero_previous$run),
  identical(zero_candidate$time$status, "not confirmed"), identical(as.numeric(zero_candidate$time$remeasure_ratio), 0),
  identical(zero_candidate$run$missing, "none"), zero_candidate$rebuilt)
unlink(c(only_previous$out, only_candidate$out, one_metric, failed_metric), recursive = TRUE)

# A part that remeasures its flagged cases: a copy of its first pass, so every
# flag is confirmed, with the cases and a clean status.
remeasured <- function(part, cases, exit = "0") function(out) {
  dir <- file.path(out, paste0(part, "-remeasure"))
  dir.create(dir)
  file.copy(list.files(file.path(out, part), full.names = TRUE), dir, recursive = TRUE)
  pc_write_keys(list(start_utc = "2026-10-28T10:27:00.000Z", end_utc = "2026-10-28T10:28:00.000Z", wall_seconds = "60",
                     exit = exit, failed_cases = "", missing_previous = "", missing_candidate = "",
                     cases = paste(cases, collapse = ";")), file.path(dir, "status.csv"))
}
# The example outputs as a complete run of all parts on `machine`: v09 ends
# with exit 0 and each part with a flagged case remeasures it.
complete <- function(machine = "maintainer", size = "measurement", edit = function(out) NULL) function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run[c("platform", "linux_x86_64", "machine", "parts", "size")] <-
    list("Linux x86_64", "TRUE", machine, paste(pc_parts, collapse = ","), size)
  pc_write_keys(run, file.path(out, "run.csv"))
  status <- pc_read_keys(file.path(out, "v09", "status.csv"))
  status[c("exit", "failed_cases")] <- list("0", "")
  pc_write_keys(status, file.path(out, "v09", "status.csv"))
  if (size == "measurement") {
    remeasure("0")(out)
    remeasured("performance", "workflow_binary_inductive")(out)
    remeasured("shared", "binary-grid")(out)
  }
  edit(out)
}
qualified <- function(...) {
  out <- summarize_copy(complete(...))
  list(out = out, run = pc_read_keys(file.path(out, "run.csv")), summary = readLines(file.path(out, "summary.md")))
}
# The headline and run.csv must say the same.
agree <- function(result) {
  identical(startsWith(result$summary[[3L]], "**Reference run"), identical(result$run$reference, "TRUE")) &&
    paste("- Failed:", result$run$failed) %in% result$summary && paste("- Missing:", result$run$missing) %in% result$summary
}

# A local run of all parts at measurement size on the maintainer's machine,
# every part and required remeasurement complete, is a reference run; a
# summary rebuild keeps it one.
local_run <- qualified()
first <- lapply(file.path(local_run$out, rebuilt), read_bytes)
pc_summarize(local_run$out)
stopifnot(identical(local_run$run$reference, "TRUE"), agree(local_run), pc_run_ok(local_run$run),
  identical(local_run$summary[[3L]], "**Reference run – maintainer's machine (WSL2)**"),
  identical(local_run$run$failed, "none"), identical(local_run$run$missing, "none"),
  identical(local_run$run$remeasured_shared, "binary-grid"),
  identical(first, lapply(file.path(local_run$out, rebuilt), read_bytes)))
# Exit 0 does not override coverage: a case recorded as missing, or a status
# without coverage results, keeps the run from reference status.
uncovered <- qualified(edit = function(out) {
  status <- pc_read_keys(file.path(out, "v09", "status.csv"))
  status$missing_candidate <- "tuned-ensemble-full"
  pc_write_keys(status, file.path(out, "v09", "status.csv"))
})
unchecked <- qualified(edit = function(out) {
  status <- pc_read_keys(file.path(out, "shared-remeasure", "status.csv"))
  pc_write_keys(status[setdiff(names(status), c("missing_previous", "missing_candidate"))],
                file.path(out, "shared-remeasure", "status.csv"))
})
not_remeasured <- qualified(edit = function(out) unlink(file.path(out, "performance-remeasure"), recursive = TRUE))
stopifnot(identical(uncovered$run$exit_v09, "0"), identical(uncovered$run$reference, "FALSE"), agree(uncovered),
  identical(uncovered$run$failed, "v09 (missing on candidate: tuned-ensemble-full)"), !pc_run_ok(uncovered$run),
  identical(uncovered$summary[[3L]],
            "**Not acceptance evidence (Linux x86_64, maintainer's machine (WSL2), parts: new,performance,shared,v09, incomplete)**"),
  identical(unchecked$run$reference, "FALSE"), agree(unchecked), !pc_run_ok(unchecked$run),
  identical(unchecked$run$coverage_remeasure_shared, "not checked"),
  identical(unchecked$run$missing, "shared remeasure (coverage not checked)"),
  identical(not_remeasured$run$reference, "FALSE"), agree(not_remeasured), !pc_run_ok(not_remeasured$run),
  identical(not_remeasured$run$missing, "performance remeasure (flagged but not remeasured: workflow_binary_inductive)"))
# Coverage per case does not cover each metric: in the first pass a metric
# without a value on a release, or with an NA run value, is missing work, so
# the run is no reference run, also after a rebuild. It has no median, so no
# ratio and no flag would show it otherwise.
edit_long <- function(path, change) {
  long <- utils::read.csv(path, na.strings = "")
  utils::write.csv(change(long), path, row.names = FALSE, na = "")
}
no_candidate_time <- qualified(edit = function(out) {
  edit_long(file.path(out, "new", "measurements.csv"), function(long) {
    long[!(long$case == "ivap-1e6" & long$library == "candidate" & long$metric == "fit_seconds"), ]
  })
})
no_candidate_peak <- qualified(edit = function(out) {
  writeLines("garbled", file.path(out, "shared", "output", "shared-candidate-ivap-fixed.time"))
})
na_candidate_run <- qualified(edit = function(out) {
  edit_long(file.path(out, "performance", "output", "current-binary_inductive-runs.csv"), function(runs) {
    runs$fit_seconds[runs$iteration == 1L] <- NA
    runs
  })
})
both_sides <- qualified(edit = function(out) {
  edit_long(file.path(out, "new", "measurements.csv"), function(long) {
    long[!(long$case == "ivap-1e6" & long$library == "previous" & long$metric == "fit_seconds") &
           !(long$case == "ivap-ties-1e7" & long$library == "candidate" & long$metric %in% c("fit_seconds", "rds_bytes")), ]
  })
})
for (result in list(no_candidate_time, no_candidate_peak, na_candidate_run, both_sides)) {
  first <- lapply(file.path(result$out, rebuilt), read_bytes)
  pc_summarize(result$out)
  stopifnot(identical(result$run$reference, "FALSE"), agree(result), !pc_run_ok(result$run),
    identical(result$run$failed, "none"), startsWith(result$summary[[3L]], "**Not acceptance evidence"),
    identical(first, lapply(file.path(result$out, rebuilt), read_bytes)))
}
stopifnot(identical(no_candidate_time$run$missing, "new (metrics missing on candidate: ivap-1e6 fit_seconds)"),
  identical(no_candidate_peak$run$missing, "shared (metrics missing on candidate: ivap-fixed process_peak_bytes)"),
  identical(na_candidate_run$run$missing, "performance (metrics missing on candidate: binary_inductive fit_seconds)"),
  identical(both_sides$run$missing, paste("new (metrics missing on previous: ivap-1e6 fit_seconds;",
                                          "metrics missing on candidate: ivap-ties-1e7 fit_seconds, ivap-ties-1e7 rds_bytes)")))
# A case the first pass already names as failed or missing on a release is
# reported under Failed only, not once more for each of its metrics.
no_candidate_case <- qualified(edit = function(out) {
  edit_long(file.path(out, "new", "measurements.csv"), function(long) {
    long[!(long$case == "ivap-1e6" & long$library == "candidate"), ]
  })
  status <- pc_read_keys(file.path(out, "new", "status.csv"))
  status$missing_candidate <- "ivap-1e6"
  pc_write_keys(status, file.path(out, "new", "status.csv"))
})
failed_case_metrics <- qualified(edit = function(out) {
  writeLines("garbled", file.path(out, "shared", "output", "shared-candidate-ivap-fixed.time"))
  status <- pc_read_keys(file.path(out, "shared", "status.csv"))
  status[c("exit", "failed_cases")] <- list("1", "ivap-fixed")
  pc_write_keys(status, file.path(out, "shared", "status.csv"))
})
stopifnot(identical(no_candidate_case$run$failed, "new (missing on candidate: ivap-1e6)"),
  identical(no_candidate_case$run$missing, "none"), identical(no_candidate_case$run$reference, "FALSE"),
  identical(failed_case_metrics$run$failed, "shared (cases: ivap-fixed)"),
  identical(failed_case_metrics$run$missing, "none"), identical(failed_case_metrics$run$reference, "FALSE"))
unlink(c(no_candidate_time$out, no_candidate_peak$out, na_candidate_run$out, both_sides$out, no_candidate_case$out,
         failed_case_metrics$out), recursive = TRUE)
# Valid rehearsals stay usable: another machine, a smoke run and a partial run
# exit 0 without reference status.
elsewhere <- qualified(machine = "other")
smoke_run <- qualified(size = "quick")
partial <- summarize_copy(remeasure("0"))
partial_run <- pc_read_keys(file.path(partial, "run.csv"))
stopifnot(identical(elsewhere$run$reference, "FALSE"), pc_run_ok(elsewhere$run), agree(elsewhere),
  identical(elsewhere$summary[[3L]], "**Not acceptance evidence (Linux x86_64, other machine, parts: new,performance,shared,v09)**"),
  identical(smoke_run$run$reference, "FALSE"), pc_run_ok(smoke_run$run), agree(smoke_run),
  identical(smoke_run$run$missing, "none"), identical(smoke_run$summary[[3L]], "**Smoke run – not a measurement**"),
  identical(partial_run$reference, "FALSE"), pc_run_ok(partial_run))
# One unreadable raw output does not cost the summary. A truncated .rds costs
# shared only that case on that release; a pass whose reader fails keeps none
# of its values. Either is named under Failed, so the run is no reference run,
# and every other measurement stays as in the complete run. The metrics the
# torn case lost on its release are also listed as missing.
truncate <- function(path) writeBin(readBin(path, "raw", 20L), path)
torn <- qualified(edit = function(out) truncate(file.path(out, "shared", "output", "shared-candidate-ivap-fixed.rds")))
corrupt <- qualified(edit = function(out) {
  writeLines(c("case,library,run,metric,value,unit", "x,previous,notanint,m,1,seconds"),
             file.path(out, "new-remeasure", "measurements.csv"))
})
csv_of <- function(result) utils::read.csv(file.path(result$out, "measurements.csv"), na.strings = "")
without <- function(long, drop) {
  long <- long[!drop(long), ]
  rownames(long) <- NULL
  long
}
torn_lost <- function(long) long$part == "shared" & long$pass == "first" & long$case == "ivap-fixed" &
  long$library == "candidate"
corrupt_lost <- function(long) long$part == "new" & long$pass == "remeasure"
stopifnot(identical(torn$run$reference, "FALSE"), agree(torn), !pc_run_ok(torn$run),
  identical(torn$run$failed, "shared (unreadable output: shared-candidate-ivap-fixed.rds: error reading from connection)"),
  identical(torn$run$missing, paste("shared (metrics missing on candidate: ivap-fixed fit_seconds,",
                                     "ivap-fixed predict_seconds, ivap-fixed rds_bytes, ivap-fixed process_peak_bytes)")),
  any(torn_lost(csv_of(local_run))), !any(torn_lost(csv_of(torn))),
  identical(csv_of(torn), without(csv_of(local_run), torn_lost)),
  identical(corrupt$run$reference, "FALSE"), agree(corrupt), !pc_run_ok(corrupt$run),
  identical(corrupt$run$failed, "new remeasure (unreadable output: scan() expected 'an integer', got 'notanint')"),
  any(corrupt_lost(csv_of(local_run))), identical(csv_of(corrupt), without(csv_of(local_run), corrupt_lost)))
# The same torn output in a run: the part keeps the cases it could read, and
# only the torn case counts as missing on its release.
original <- pc_part_steps
pc_part_steps$shared$run <- function(context) {
  file.copy(file.path(fixtures, "shared", "output"), context$dir, recursive = TRUE)
  truncate(file.path(context$dir, "output", "shared-candidate-ivap-fixed.rds"))
  list(exit = 0L, failed_cases = character())
}
# A run's parts sit beside its run.csv, which the reader checks the libraries against.
torn_out <- tempfile()
dir.create(torn_out)
invisible(file.copy(file.path(fixtures, "run.csv"), torn_out))
torn_part <- modifyList(part_context(FALSE, part = "shared"),
                        list(dir = file.path(torn_out, "shared"), cases = c("binary-grid", "ivap-fixed")))
torn_result <- suppressMessages(pc_run_part("shared", torn_part))
torn_status <- pc_read_keys(file.path(torn_part$dir, "status.csv"))
pc_part_steps <- original
stopifnot(identical(torn_status$exit, "1"), identical(torn_status$missing_previous, ""),
  identical(torn_status$missing_candidate, "ivap-fixed"),
  identical(unique(paste(torn_result$long$case, torn_result$long$library)),
            c("binary-grid previous", "binary-grid candidate", "ivap-fixed previous")))
unlink(c(torn$out, corrupt$out, torn_out), recursive = TRUE)
# A case that loaded vennabers from another library fails its part in the same
# way: that case and release are dropped and named, the rest stays.
foreign <- qualified(edit = function(out) {
  path <- file.path(out, "shared", "output", "shared-candidate-ivap-fixed.rds")
  recorded <- readRDS(path)
  recorded$library <- "/home/me/R/library/vennabers"
  saveRDS(recorded, path, version = 3L)
})
stopifnot(identical(foreign$run$reference, "FALSE"), agree(foreign), !pc_run_ok(foreign$run),
  identical(foreign$run$failed, paste("shared (unreadable output: shared-candidate-ivap-fixed.rds: loaded vennabers 1.1.0",
                                      "from /home/me/R/library/vennabers, not 1.1.0 from candidate-lib)")),
  identical(csv_of(foreign), without(csv_of(local_run), torn_lost)))
unlink(foreign$out, recursive = TRUE)

# --combine joins one run per CI job into one run with the same measurements
# and comparison as a single run of all parts and the host of each part. It
# qualifies like a single run: the jobs of a failed v09 part and of parts
# without their remeasurement make no reference run; the combiner writes the
# summary with every measurement, names the work, and exits nonzero.
job <- function(parts, cpu, packages = "1.6.0", machine = "github") function(out) {
  run <- pc_read_keys(file.path(out, "run.csv"))
  run[c("platform", "linux_x86_64", "machine", "parts", "cpu")] <-
    list("Linux x86_64", "TRUE", machine, paste(parts, collapse = ","), cpu)
  pc_write_keys(run, file.path(out, "run.csv"))
  utils::write.csv(data.frame(package = "parsnip", version = packages), file.path(out, "packages.csv"), row.names = FALSE)
  others <- setdiff(pc_parts, parts)
  unlink(file.path(out, c(others, paste0(others, "-remeasure"))), recursive = TRUE)
}
combine <- function(runs) {
  out <- file.path(tempfile(), "combined")
  exit <- NULL
  utils::capture.output(exit <- pc_main(c("--combine", out, runs), tools))
  list(out = out, exit = exit, run = pc_read_keys(file.path(out, "run.csv")),
       summary = readLines(file.path(out, "summary.md")))
}
job_new <- summarize_copy(job("new", "CPU A"))
job_rest <- summarize_copy(job(c("performance", "shared", "v09"), "CPU B"))
failed_jobs <- combine(c(job_rest, job_new))
combined <- failed_jobs$out
run <- failed_jobs$run
summary <- failed_jobs$summary
csv <- function(dir, file) utils::read.csv(file.path(dir, file), na.strings = "")
stopifnot(identical(failed_jobs$exit, 1L), identical(run$parts, paste(pc_parts, collapse = ",")),
  identical(run$reference, "FALSE"), agree(failed_jobs),
  identical(summary[[3L]],
            "**Not acceptance evidence (Linux x86_64, GitHub runner, parts: new,performance,shared,v09, incomplete)**"),
  identical(run$machine, "github"), identical(run$combined_runs, "2"), identical(run$packages, "identical"),
  identical(run$cpu, "CPU B | CPU A"), identical(run$cpu_new, "CPU A"), identical(run$cpu_v09, "CPU B"),
  identical(run$exit_v09, "1"), identical(run$failed_cases_v09, "ovo-holdout-full"), identical(run$wall_seconds_total, "1620"),
  !pc_run_ok(run),
  identical(csv(combined, "measurements.csv"), csv(all_parts, "measurements.csv")),
  identical(csv(combined, "comparison.csv"), csv(all_parts, "comparison.csv")),
  any(startsWith(summary, "- Combined from 2 runs, each measuring both libraries: new on CPU A, 8 cores, 16 GiB; performance on CPU B")),
  "- Failed: v09 (cases: ovo-holdout-full)" %in% summary,
  paste("- Missing: new remeasure (flagged but not remeasured: cvar-predict-1e5);",
        "performance remeasure (flagged but not remeasured: workflow_binary_inductive);",
        "shared remeasure (flagged but not remeasured: binary-grid)") %in% summary,
  identical(length(grep("^\\| `", summary)), 9L),
  identical(summary[which(summary == "## Historical parts"):length(summary)],
            local({ s <- readLines(file.path(all_parts, "summary.md")); s[which(s == "## Historical parts"):length(s)] })),
  "| performance | `binary_inductive` | fit_seconds | 0.051 s | 0.041 s | 0.80 |" %in% summary,
  file.exists(file.path(combined, "runs", c("new", "performance+shared+v09"), "measurements.csv")),
  file.exists(file.path(combined, "new", "plan.csv")), identical(csv(combined, "packages.csv")$version, "1.6.0"))
first <- lapply(file.path(combined, rebuilt), read_bytes)
pc_summarize(combined)
stopifnot(identical(first, lapply(file.path(combined, rebuilt), read_bytes)))
# The complete jobs of all four parts make a reference run on the GitHub
# runner, the fallback, and the combiner exits 0; a summary rebuild keeps it.
# A failed rerun or a missing part prevents it.
complete_job <- function(parts, cpu, edit = function(out) NULL) {
  summarize_copy(function(out) {
    complete(machine = "github")(out)
    edit(out)
    job(parts, cpu)(out)
  })
}
good_new <- complete_job("new", "CPU A")
good_rest <- complete_job(c("performance", "shared", "v09"), "CPU B")
fallback <- combine(c(good_new, good_rest))
first <- lapply(file.path(fallback$out, rebuilt), read_bytes)
pc_summarize(fallback$out)
stopifnot(identical(fallback$exit, 0L), identical(fallback$run$reference, "TRUE"), agree(fallback),
  identical(fallback$summary[[3L]], "**Reference run – GitHub runner (fallback)**"),
  identical(fallback$run$failed, "none"), identical(fallback$run$missing, "none"),
  identical(fallback$run$remeasured_new, "cvar-predict-1e5"), identical(fallback$run$exit_remeasure_shared, "0"),
  identical(first, lapply(file.path(fallback$out, rebuilt), read_bytes)),
  identical(pc_read_keys(file.path(fallback$out, "run.csv"))$reference, "TRUE"))
rerun_failed <- combine(c(good_new, complete_job(c("performance", "shared", "v09"), "CPU B", function(out) {
  status <- pc_read_keys(file.path(out, "shared-remeasure", "status.csv"))
  status[c("exit", "failed_cases")] <- list("1", "binary-grid")
  pc_write_keys(status, file.path(out, "shared-remeasure", "status.csv"))
})))
# A job whose remeasurement lacks one flagged metric on one release: the
# combined run and a single run of the same outputs report it alike.
one_metric_job <- complete_job("new", "CPU A", drop_remeasured("candidate", "predict_heap_bytes"))
one_metric_combined <- combine(c(one_metric_job, good_rest))
one_metric_single <- qualified(edit = drop_remeasured("candidate", "predict_heap_bytes"))
one_metric_heap <- function(dir) {
  comparison <- csv(dir, "comparison.csv")
  comparison[comparison$case == "cvar-predict-1e5" & comparison$metric == "predict_heap_bytes", ]
}
stopifnot(identical(one_metric_combined$exit, 1L), identical(one_metric_combined$run$reference, "FALSE"), agree(one_metric_combined),
  identical(one_metric_single$run$reference, "FALSE"), agree(one_metric_single),
  identical(one_metric_heap(one_metric_combined$out)$status, "not remeasured"), is.na(one_metric_heap(one_metric_combined$out)$remeasure_ratio),
  identical(csv(one_metric_combined$out, "comparison.csv"), csv(one_metric_single$out, "comparison.csv")),
  identical(one_metric_combined$run$missing, "new remeasure (flagged metrics not remeasured: cvar-predict-1e5 predict_heap_bytes)"),
  identical(one_metric_single$run$missing, one_metric_combined$run$missing), identical(one_metric_combined$run$failed, "none"),
  any(grepl("| > 1.10 (heap not remeasured, peak confirmed) |", one_metric_combined$summary, fixed = TRUE)))
unlink(c(one_metric_job, dirname(one_metric_combined$out), one_metric_single$out), recursive = TRUE)
# A case that improves from 2.009 s to 1.808 s (shown as 0.90) and in its
# process peak counts once and lists both metrics, alike in a single run, its
# rebuild and a combined run. It is not remeasured and the exit status stays 0.
near_cutoff <- function(out) {
  for (release in c("previous", "current")) {
    path <- file.path(out, "performance", "output", paste0(release, "-binary_inductive-runs.csv"))
    runs <- utils::read.csv(path)
    runs$fit_seconds <- if (release == "previous") 2.009 else 1.808
    runs$process_peak_bytes <- if (release == "previous") 160 * mib else 140 * mib
    utils::write.csv(runs, path, row.names = FALSE)
  }
}
near_single <- qualified(edit = near_cutoff)
near_job <- complete_job(c("performance", "shared", "v09"), "CPU B", near_cutoff)
near_combined <- combine(c(good_new, near_job))
for (result in list(near_single, near_combined)) {
  first <- lapply(file.path(result$out, rebuilt), read_bytes)
  pc_summarize(result$out)
  case <- csv(result$out, "comparison.csv")
  case <- case[case$case == "binary_inductive", ]
  stopifnot("- performance: 2 cases, 1 flagged, 1 confirmed, 1 improved" %in% result$summary,
    identical(grep("^\\| performance \\| `binary_inductive`", result$summary, value = TRUE),
      c("| performance | `binary_inductive` | fit_seconds | 2.009 s | 1.808 s | 0.90 |",
        "| performance | `binary_inductive` | process_peak_bytes | 160.0 MiB | 140.0 MiB | 0.88 |")),
    identical(case$ratio[case$metric == "fit_seconds"], 0.9), all(is.na(case$flag)), all(is.na(case$status)),
    identical(result$run$remeasured_performance, "workflow_binary_inductive"),
    identical(result$run$reference, "TRUE"), agree(result), pc_run_ok(result$run),
    identical(first, lapply(file.path(result$out, rebuilt), read_bytes)))
}
stopifnot(identical(near_combined$exit, 0L),
  identical(pc_remeasure_cases(compare(2.009, 1.808)), character()),
  identical(csv(near_single$out, "comparison.csv"), csv(near_combined$out, "comparison.csv")))
unlink(c(near_single$out, near_job, dirname(near_combined$out)), recursive = TRUE)
no_v09 <- combine(c(good_new, complete_job(c("performance", "shared"), "CPU B")))
stopifnot(identical(rerun_failed$exit, 1L), identical(rerun_failed$run$reference, "FALSE"), agree(rerun_failed),
  identical(rerun_failed$run$failed, "shared remeasure (cases: binary-grid)"),
  "- Remeasured: new 0:01:00 (exit 0; cases: cvar-predict-1e5); performance 0:01:00 (exit 0; cases: workflow_binary_inductive); shared 0:01:00 (exit 1; cases: binary-grid)" %in%
    rerun_failed$summary,
  identical(no_v09$exit, 1L), identical(no_v09$run$reference, "FALSE"), agree(no_v09),
  identical(no_v09$run$missing, "v09 (not combined)"), identical(no_v09$run$failed, "none"),
  identical(no_v09$summary[[3L]], "**Not acceptance evidence (Linux x86_64, GitHub runner, parts: new,performance,shared, incomplete)**"),
  identical(unique(csv(no_v09$out, "measurements.csv")$part), c("new", "performance", "shared")))
# Different dependencies are kept per run; parts, archives, platform, machine
# and size must fit.
odd <- summarize_copy(job("shared", "CPU A", packages = "1.6.1"))
mixed <- file.path(tempfile(), "mixed")
summary <- pc_combine(mixed, c(job_new, odd))
other <- summarize_copy(function(out) {
  job("shared", "CPU A")(out)
  run <- pc_read_keys(file.path(out, "run.csv"))
  run$candidate_sha256 <- "c3c3"
  pc_write_keys(run, file.path(out, "run.csv"))
})
wsl_job <- summarize_copy(job("shared", "CPU A", machine = "maintainer"))
stopifnot(identical(pc_read_keys(file.path(mixed, "run.csv"))$reference, "FALSE"),
  "**Not acceptance evidence (Linux x86_64, GitHub runner, parts: new,shared, incomplete)**" %in% summary,
  "- Dependencies differ between the runs; see packages.csv" %in% summary,
  identical(csv(mixed, "packages.csv")$parts, c("new", "shared")),
  grepl("not empty", error_of(pc_combine(combined, job_new))),
  grepl("More than one run has part(s) new.", error_of(pc_combine(tempfile(), c(job_new, job_new))), fixed = TRUE),
  grepl("differ in candidate_sha256", error_of(pc_combine(tempfile(), c(job_new, other)))),
  grepl("differ in machine", error_of(pc_combine(tempfile(), c(job_new, wsl_job)))),
  grepl("already a combined run", error_of(pc_combine(tempfile(), combined))),
  grepl("holds no summarized run", error_of(pc_combine(tempfile(), fixtures))))
unlink(c(stage, quick_stage, again, failed_again, job_new, job_rest, dirname(combined), odd, dirname(mixed), other,
         wsl_job, good_new, good_rest, dirname(fallback$out), dirname(rerun_failed$out), dirname(no_v09$out),
         local_run$out, uncovered$out, unchecked$out, not_remeasured$out, elsewhere$out, smoke_run$out, partial),
       recursive = TRUE)
unlink(c(out, smoke, both, all_parts, alone), recursive = TRUE)
cat("Performance comparison checks passed.\n")
