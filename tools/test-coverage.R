# Small runnable check: Rscript --vanilla tools/test-coverage.R
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
source(file.path(dirname(normalizePath(script)), "coverage.R"))
source_code <- "half <- function(x) {\n  if (x > 0) {\n    1\n  } else {\n    2\n  }\n}"
result <- covr::code_coverage(source_code, "half(1)")
files <- coverage_table(result)
stopifnot(nrow(files) == 1L, files$percent > 0, files$percent < 100)
stopifnot(all.equal(files$percent, round(covr::percent_coverage(result), 2)))
failed <- tryCatch({ coverage(tempdir(), 0L); FALSE }, error = function(e) TRUE)
stopifnot(failed)
library_only <- tempfile("library-")
dir.create(library_only)
provided <- provide_covr(library_only)
base <- rownames(installed.packages(lib.loc = .Library, priority = "base"))
# Every import is there, so covr loads without any other library.
imports <- tools::package_dependencies(provided, installed.packages(lib.loc = library_only))
stopifnot("covr" %in% provided, setequal(list.files(library_only), provided),
  all(unlist(imports) %in% c(provided, base)))
cat("Coverage helper checks passed.\n")
