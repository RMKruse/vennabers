## Update

This is an update from 1.1.0 to 1.2.0. It adds case weights for the base model
of `calibrated_workflow()` and three functions that offer the same calibration
inside the suggested packages tailor and probably. No existing argument or
default changes. One call is a new error: `calibrate_workflow()` with a column
of `hardhat::frequency_weights()` in the calibration data, which gave wrong
probabilities before. `NEWS.md` has the details.

## Test environments

* Local: macOS 26 arm64, R 4.6.1
* win-builder: R-release (4.6.2) and R-devel (2026-12-27 r91164)
* GitHub Actions: Ubuntu 24.04, Windows Server 2025, macOS 15 x86_64 and
  arm64, each with R-release (4.6.2) and R-oldrel-1 (4.5.3); Ubuntu with
  R-devel; Ubuntu with the declared minimum versions of the suggested
  packages; Ubuntu without the suggested modeling packages
* R-hub, R-devel: Linux, Windows, gcc-asan, clang-asan, clang-ubsan, ATLAS,
  MKL, donttest and nosuggests
* R-hub, Ubuntu: R-release (4.6.2) and R-next (4.6.2 patched)

## R CMD check results

0 errors | 0 warnings | 0 notes

This is the result of the local check with `--as-cran` and of win-builder with
R-release and R-devel.

The completed R-hub checks report no errors, warnings or notes, except on
Windows (the two macOS machines checked nothing: x86_64 failed to set up R, and
no arm64 machine was available):

* Windows (R-devel): 1 error (tests), all failures in
  `test-parity-fixture-hashes.R`. R-hub builds the package from a Git
  checkout, which converts the line endings of the fixture files to CRLF, so
  their SHA-256 hashes no longer match. The submitted archive passes this test
  on win-builder.

GitHub Actions reports no errors or warnings, and one note:

* checking HTML version of manual ... NOTE
  The runners lack the V8 package and some also a recent HTML Tidy, so the
  checks of math rendering and HTML validation are skipped. The local check has
  both tools and reports no note.

## Notes for the reviewer

To keep the check time short, `tests/testthat.R` skips the long-running
process, worker and integration test files listed in
`tests/cran-long-tests.txt` unless `NOT_CRAN=true`. The complete suite runs in
the GitHub Actions matrix and locally before each release.

## Reverse dependencies

None on CRAN or Bioconductor (checked on 2027-01-01).
