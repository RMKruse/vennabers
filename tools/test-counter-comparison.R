# Small runnable check without Python:
#   Rscript --vanilla tools/test-counter-comparison.R [<library> ...]
# The libraries are passed on to counter-comparison-inputs.R.
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
tools <- dirname(normalizePath(script))
root <- dirname(tools)
libraries <- commandArgs(trailingOnly = TRUE)

# The inputs cover every stored classification fixture and round-trip exactly.
out <- tempfile("counter-comparison-")
on.exit(unlink(out, recursive = TRUE), add = TRUE)
status <- system2(file.path(R.home("bin"), "Rscript"),
  c("--vanilla", shQuote(file.path(tools, "counter-comparison-inputs.R")), shQuote(out), shQuote(libraries)))
stopifnot(status == 0L)
read <- function(name) read.csv(file.path(out, name), colClasses = "character")
unhex <- function(x) ifelse(x == "", NA_real_, as.numeric(x))
calibration <- read("binary-input-calibration.csv")
new <- read("binary-input-new.csv")
binary <- read("vb-binary-inductive.csv")
cross <- read("vb-binary-cross.csv")
multiclass <- read("multiclass-input-new.csv")
stopifnot(length(unique(calibration$key)) == 707L, nrow(new) == 17444L,
  nrow(binary) == 5L * 17444L, nrow(cross) == 5L * 2520L,
  length(unique(multiclass$case_id)) == 33L, nrow(multiclass) == 2L * 372L)
fixtures <- file.path(root, "tests", "testthat", "extdata")
randomized <- read.csv(file.path(fixtures, "randomized-calibration.csv"), comment.char = "#")
stored <- calibration[startsWith(calibration$key, "randomized_"), ]
stopifnot(identical(unhex(stored$score), randomized$probability[order(randomized$case_id, seq_len(nrow(randomized)))]))
stopifnot(all(grepl("^-?0x", binary$upper)), all(unhex(binary$lower) <= unhex(binary$upper)))
edge_calibration <- read("edge-input-calibration.csv")
edge <- read("vb-binary-edge.csv")
stopifnot(length(unique(edge_calibration$key)) == 13L, nrow(edge_calibration) == 2732L, nrow(edge) == 1316L,
  identical(edge[c("key", "row")], read("edge-input-new.csv")[c("key", "row")]),
  all(unhex(edge$lower) <= unhex(edge$upper)))

# The weighted case has every role, positive weights with some zeros in the
# second weight column, and those only in calibration rows.
weighted <- read("weighted-input.csv")
weighted_new <- read("vb-weighted-inductive.csv")
weighted_scores <- read("vb-weighted-calibration.csv")
stopifnot(identical(as.vector(table(weighted$role)[c("train", "calibration", "new")]), c(400L, 200L, 300L)),
  !is.unsorted(match(weighted$role, c("train", "calibration", "new"))),
  all(unhex(weighted$weight) > 0), sum(unhex(weighted$weight_zero) == 0) == 50L,
  all(weighted$role[unhex(weighted$weight_zero) == 0] == "calibration"),
  nrow(weighted_new) == 300L, nrow(weighted_scores) == 200L,
  all(unhex(weighted_new$lower) <= unhex(weighted_new$upper)))

# A vennabers that is not the package of the checkout stops the script before
# it writes anything, although the version is the same.
other <- tempfile("counter-comparison-checkout-")
on.exit(unlink(other, recursive = TRUE), add = TRUE)
dir.create(file.path(other, "tools"), recursive = TRUE)
stopifnot(file.copy(file.path(root, "R"), other, recursive = TRUE),
  file.copy(file.path(tools, "counter-comparison-inputs.R"), file.path(other, "tools")))
write("venn_abers <- function(...) NULL", file.path(other, "R", "zzz.R"))
refused <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
  c("--vanilla", shQuote(file.path(other, "tools", "counter-comparison-inputs.R")), shQuote(file.path(other, "out")),
    shQuote(libraries)), stdout = TRUE, stderr = TRUE))
stopifnot(!is.null(attr(refused, "status")), !file.exists(file.path(other, "out")),
  any(grepl("is not the package of this checkout: 1 objects differ (venn_abers)", refused, fixed = TRUE)))

# The pins agree across the requirements, the Python scripts and PARITY.md; the
# main reference's module hash is defined once, in the shared module.
requirements <- readLines(file.path(tools, "counter-comparison-requirements.txt"))
pin <- function(package) sub(".*==", "", grep(paste0("^", package, "=="), requirements, value = TRUE))
parity <- paste(readLines(file.path(root, "inst", "PARITY.md"), encoding = "UTF-8"), collapse = "\n")
python <- paste(readLines(file.path(tools, "counter-comparison-mapie-ce.py")), collapse = "\n")
fast_ivap <- paste(readLines(file.path(tools, "counter-comparison-fast-ivap.py")), collapse = "\n")
common <- paste(readLines(file.path(tools, "counter_comparison_common.py")), collapse = "\n")
fast_ivap_commit <- sub('.*FAST_IVAP_COMMIT = "([0-9a-f]{40})".*', "\\1", fast_ivap)
# Hashes by module: "<file>": "<hash>" in the scripts, `<hash>` (`<file>`) in
# the counter-comparison section. The scripts enforce every recorded hash.
hashes <- function(text, pattern, file, hash) {
  found <- regmatches(text, gregexpr(pattern, text))[[1]]
  values <- sub(pattern, hash, found)
  names(values) <- sub(pattern, file, found)
  values[order(names(values))]
}
enforced <- hashes(paste(python, fast_ivap), '"([a-z_/]+\\.py)":\\s+"([0-9a-f]{64})"', "\\1", "\\2")
section <- sub("\n## .*", "", sub(".*\n## Counter-comparisons\n", "", parity))
recorded <- hashes(section, "`([0-9a-f]{64})`\\s+\\(`([a-z_/]+\\.py)`\\)", "\\2", "\\1")
reference_hash <- regmatches(parity, regexpr("numerical module SHA-256\n`[0-9a-f]{64}`", parity))
reference_hash <- gsub(".*`([0-9a-f]{64})`", "\\1", reference_hash)
stopifnot(identical(pin("venn-abers"), "1.5.4"),
  grepl(paste0("- **Version:** MAPIE ", pin("mapie"), ","), parity, fixed = TRUE),
  grepl(paste0("- **Version:** calibrated-explanations ", pin("calibrated-explanations"), ","), parity, fixed = TRUE),
  nchar(reference_hash) == 64L,
  grepl(paste0('REFERENCE_MODULE_SHA256 = "', reference_hash, '"'), common, fixed = TRUE),
  !grepl("REFERENCE_MODULE_SHA256 =", python, fixed = TRUE), !grepl("REFERENCE_MODULE_SHA256 =", fast_ivap, fixed = TRUE),
  grepl(paste0("- **Version:** fast-ivap ", pin("fast-ivap"), ","), parity, fixed = TRUE),
  nchar(fast_ivap_commit) == 40L, grepl(paste0("`", fast_ivap_commit, "`"), parity, fixed = TRUE),
  length(enforced) == 6L, identical(enforced, recorded),
  length(gregexpr("[0-9a-f]{64}", section)[[1]]) == length(recorded),
  grepl("}, MODULE_SHA256)", python, fixed = TRUE),
  grepl("module_hashes(MODULES, FAST_IVAP_MODULE_SHA256)", fast_ivap, fixed = TRUE))

cat("Counter-comparison checks passed.\n")
