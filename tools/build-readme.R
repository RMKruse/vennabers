# Run from the repository root: Rscript --vanilla tools/build-readme.R
# Render README.Rmd against a temporary installation of this checkout, so the
# output and figures in README.md and man/figures/ come from the current sources.
root <- normalizePath(".")
staging <- tempfile("vennabers-readme-")
library <- file.path(staging, "library")
dir.create(library, recursive = TRUE)
archive <- pkgbuild::build(root, dest_path = staging, vignettes = FALSE,
                          manual = FALSE)
utils::install.packages(archive, lib = library, repos = NULL, type = "source",
                        quiet = TRUE)
.libPaths(c(library, .libPaths()))
stopifnot(packageVersion("vennabers", lib.loc = library) ==
            read.dcf(file.path(root, "DESCRIPTION"))[1, "Version"])

# The references are the method papers of citation(), in the same order.
readme <- paste(readLines(file.path(root, "README.Rmd"), encoding = "UTF-8"),
                collapse = "\n")
references <- sub("(?s).*\n## References\n(.*?)\n## .*", "\\1", readme, perl = TRUE)
cited <- utils::citation("vennabers", lib.loc = library)
cited <- Filter(function(entry) entry$bibtype != "Manual",
                lapply(seq_along(cited), function(i) cited[[i]]))
links <- vapply(cited, function(entry) {
  if (is.null(entry$doi)) paste0("<", entry$url, ">") else paste0("<doi:", entry$doi, ">")
}, "")
stopifnot("README.Rmd references differ from citation()" =
            identical(regmatches(references, gregexpr("<[^>]+>", references))[[1]], links))

unlink(Sys.glob(file.path(root, "man", "figures", "README-*")))
rmarkdown::render(file.path(root, "README.Rmd"),
                  output_format = rmarkdown::github_document(html_preview = FALSE),
                  envir = new.env(parent = globalenv()), quiet = TRUE)
stopifnot(
  file.exists(file.path(root, "README.md")),
  length(Sys.glob(file.path(root, "man", "figures", "README-*.png"))) > 0
)
