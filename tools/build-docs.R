# Run from the repository root: Rscript --vanilla tools/build-docs.R
# Build from the source package so internal root Markdown is not published.
root <- normalizePath(".")
staging <- tempfile("vennabers-docs-")
dir.create(staging)
archive <- pkgbuild::build(root, dest_path = staging, vignettes = FALSE,
                          manual = FALSE)
utils::untar(archive, exdir = staging)
package <- read.dcf(file.path(root, "DESCRIPTION"))[1, "Package"]
source <- file.path(staging, package)
stopifnot(file.copy(file.path(root, c("_pkgdown.yml", "pkgdown")), source,
                    recursive = TRUE))
# The example collections show the scripts of ?vennabers_examples, which
# test-documentation.R compares with the installed ones.
script_names <- function(lines, pattern) {
  sort(sub(pattern, "\\1", regmatches(lines, regexpr(pattern, lines))))
}
collections <- Sys.glob(file.path(source, "vignettes", "examples-*.Rmd"))
shown <- script_names(unlist(lapply(collections, readLines)),
                      "code=readLines\\(system.file\\(\"examples\", \"([^\"]+)\".*")
index <- readLines(file.path(source, "man", "vennabers_examples.Rd"))
index <- index[seq_along(index) > grep("^\\\\section", index)[1]]
stopifnot("example collections differ from ?vennabers_examples" =
            identical(shown, script_names(index, "\\\\file\\{([^}]+)\\}.*")))
destination <- file.path(root, "_site")
pkgdown::build_site(source, override = list(destination = destination),
                   preview = FALSE)
stopifnot(
  file.exists(file.path(destination, "index.html")),
  file.exists(file.path(destination, "reference", "vennabers-package.html")),
  file.exists(file.path(destination, "reference", "vennabers_examples.html")),
  all(file.exists(file.path(destination, "articles", paste0(
    c("examples-manual", "examples-workflows", "examples-postprocessing",
      "examples-tuning"), ".html")))),
  !any(file.exists(file.path(destination,
    c("AGENTS.html", "CONTEXT.html", "RELEASE-ROADMAP.html"))))
)
