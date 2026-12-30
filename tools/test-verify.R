# Small runnable check: Rscript --vanilla tools/test-verify.R
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
source(file.path(dirname(normalizePath(script)), "verify.R"))
timings <- data.frame(file = c("short", "long", "medium"), seconds = c(1, 3, 2))
stopifnot(identical(order_tests(c("short", "medium", "long"), timings), c("long", "medium", "short")))
stopifnot(identical(order_tests(c("short", "new"), timings), c("new", "short")))
# The quick profile leaves out files recorded above 60 seconds only.
timings <- data.frame(file = c("short", "limit", "long"), seconds = c(1, 60, 60.1))
stopifnot(identical(quick_tests(c("long", "limit", "short"), timings), c("limit", "short")))
stopifnot(identical(quick_tests(c("long", "new", "short"), timings), c("new", "short")))
stopifnot(identical(quick_tests(c("long", "short"), timings, named = "long"), c("long", "short")))
unknown <- tryCatch(quick_tests(c("long", "short"), timings, named = "lnog"), error = conditionMessage)
stopifnot(identical(unknown, "No such test file: lnog"))
# The command line: --quick and test files may stand anywhere, the rest is as before.
stopifnot(identical(parse_arguments(character()),
  list(processes = 4L, tarball = NULL, quick = FALSE, named = character())))
stopifnot(identical(parse_arguments(c("9", "a.tar.gz")),
  list(processes = 9L, tarball = "a.tar.gz", quick = FALSE, named = character())))
stopifnot(identical(parse_arguments(c("--quick", "9", "test-a.R", "tests/testthat/test-b.R")),
  list(processes = 9L, tarball = NULL, quick = TRUE, named = c("test-a.R", "test-b.R"))))
for (wrong in list("0", "a.tar.gz", c("4", "a", "b"), "--fast", c("4", "test-a.R"))) {
  stopifnot(startsWith(tryCatch(parse_arguments(wrong), error = conditionMessage), "Usage:"))
}
output <- tempfile("verify-check-")
dir.create(output)
cases <- c(pass = "testthat::expect_true(TRUE)", fail = "testthat::expect_true(FALSE)",
  warning = "warning('check'); testthat::expect_true(TRUE)",
  skip = "testthat::skip('check')", error = "stop('check')")
for (case in names(cases)) {
  file <- paste0("test-", case, ".R")
  writeLines(sprintf("testthat::test_that('runner check', { %s })", cases[[case]]), file.path(output, file))
  result <- run_test(file, output, output)
  field <- c(pass = "passed", fail = "failed", warning = "warnings", skip = "skipped", error = "errors")[[case]]
  stopifnot(result[[field]] == 1L)
}
result <- run_test("test-missing.R", output, output)
stopifnot(result$errors == 1L, result$blocks == 0L)
unlink(output, recursive = TRUE)
# verify() on a stand-in package: a quick run leaves out the long file, says so
# and keeps the table; a full run executes every file and refreshes the table.
root <- tempfile("verify-package-")
for (path in c("tools", "tests/testthat")) dir.create(file.path(root, path), recursive = TRUE)
writeLines(c("Package: vennabers", "Version: 0.0.1", "Title: Stand-In", "Description: Stand-in.",
  "License: MIT", "Author: Nobody", "Maintainer: Nobody <nobody@example.org>", "Suggests: testthat"),
  file.path(root, "DESCRIPTION"))
writeLines(character(), file.path(root, "NAMESPACE"))
for (name in c("long", "new", "short")) {
  writeLines("testthat::test_that('stand-in', testthat::expect_true(TRUE))",
    file.path(root, "tests", "testthat", paste0("test-", name, ".R")))
}
table <- file.path(root, "tools", "test-durations.csv")
write.csv(data.frame(file = c("test-long.R", "test-short.R"), seconds = c(61, 1)), table, row.names = FALSE)
recorded <- readLines(table)
report <- capture.output(result <- verify(root, 1L, quick = TRUE))
stopifnot(identical(result$file, c("test-new.R", "test-short.R")), identical(readLines(table), recorded))
stopifnot(any(report == "  test-long.R (61s)"), any(grepl("no full verification", report, fixed = TRUE)))
capture.output(result <- verify(root, 1L, quick = TRUE, named = "test-long.R"))
stopifnot(setequal(result$file, c("test-long.R", "test-new.R", "test-short.R")), identical(readLines(table), recorded))
report <- capture.output(result <- verify(root, 1L))
stopifnot(setequal(result$file, c("test-long.R", "test-new.R", "test-short.R")))
stopifnot(identical(read.csv(table)$file, result$file), !any(grepl("no full verification", report, fixed = TRUE)))
unlink(root, recursive = TRUE)
cat("Verification runner checks passed.\n")
