## Update

This is an update from 1.0.0 to 1.1.0. It fixes bugs found after the first
release and makes calibrator fits and `cross_venn_abers_regression()`
predictions faster. No exported function was added or removed, and no argument
or default changed. `NEWS.md` lists the cases in which results or errors differ
from 1.0.0.

## Request from the review of 1.0.0

When 1.0.0 was accepted, the reviewers asked for the references in the
Description field to use the form authors (year) <doi:...>. All five references
now read that way, with the year in parentheses and no comma before it.
The two PMLR papers have no DOI and use authors (year) <https:...>.

## Test environments

* Local: macOS 26 arm64, R 4.6.1
* win-builder: R-release (4.6.2) and R-devel (2026-12-24 r91153)
* GitHub Actions: Ubuntu 24.04, Windows Server 2025, macOS 15 x86_64 and
  arm64, each with R-release (4.6.2) and R-oldrel-1 (4.5.3); Ubuntu with
  R-devel; Ubuntu with the declared minimum versions of the suggested
  packages; Ubuntu without the suggested modeling packages
* R-hub, R-devel: Linux, Windows, macOS arm64, gcc-asan, clang-asan,
  clang-ubsan, ATLAS, MKL, donttest and nosuggests
* R-hub, Ubuntu: R-release (4.6.2) and R-next (4.6.2 patched)

## R CMD check results

0 errors | 0 warnings | 0 notes

This is the result of the local check with `--as-cran` and of win-builder with
R-release and R-devel. "CRAN incoming feasibility" is OK there, without a note
on misspelled words.

The completed R-hub checks report no errors, warnings or notes, except on
Windows (the macOS x86_64 machine failed to set up R and checked nothing):

* Windows (R-devel): 1 error (tests), all failures in
  `test-parity-fixture-hashes.R`. R-hub builds the package from a Git
  checkout, which converts the line endings of the fixture files to CRLF, so
  their SHA-256 hashes no longer match. The submitted archive passes this test
  on win-builder.

GitHub Actions reports no errors or warnings, and two notes:

* checking HTML version of manual ... NOTE
  The runners lack the V8 package and some also a recent HTML Tidy, so the
  checks of math rendering and HTML validation are skipped. The local check has
  both tools and reports no note.
* checking examples ... NOTE
  Only on macOS x86_64 with R-release, a slow runner: the example of
  `calibrate_workflow()` took 7.1 s, above the limit of 5 s. No other platform
  reports it; on win-builder all examples together take 12 to 15 s.

## Notes for the reviewer

To keep the check time short, `tests/testthat.R` skips the long-running
process, worker and integration test files listed in
`tests/cran-long-tests.txt` unless `NOT_CRAN=true`. The complete suite runs in
the GitHub Actions matrix and locally before each release.

## Reverse dependencies

None on CRAN or Bioconductor (checked on 2026-12-26).
