# Optional integration packages are checked at the call that needs them, with
# the minimum versions declared in DESCRIPTION Suggests (declared_minimum()).
integration <- c("parsnip", "workflows", "hardhat", "rsample", "recipes", "rlang",
                 "tibble", "withr", "generics", "tidyselect")

# Simulates an installed but outdated optional package without touching the library.
local_outdated <- function(package, env = parent.frame()) {
  original <- utils::packageVersion
  testthat::local_mocked_bindings(packageVersion = function(pkg, ...) {
    if (identical(pkg, package)) package_version("0.0.1") else original(pkg, ...)
  }, .package = "utils", .env = env)
}

testthat::test_that("tuning names an outdated tune, dials or yardstick at construction and fit", {
  skip_if_no_integration("tune", "dials", "yardstick")
  data <- data.frame(x = rep(seq(-2, 2, length.out = 20), 3),
                     truth = factor(rep(c("yes", "no", "yes"), each = 20)))
  base <- workflows::workflow() |>
    workflows::add_recipe(recipes::recipe(truth ~ x, data = data) |>
      recipes::step_poly(x, degree = tune::tune("degree"))) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  config <- list(strategy = "two_stage", model = list(
    method = "grid", grid = data.frame(degree = c(1L, 2L)),
    resamples = function(d) rsample::vfold_cv(d, v = 2)))
  spec <- calibrated_workflow(base, "truth", seed = 42, tuning = config)
  for (package in c("tune", "dials", "yardstick")) local({
    minimum <- declared_minimum(package)
    testthat::expect_length(minimum, 1L)
    expected <- paste0("Tuning requires optional package ", sQuote(package), " >= ", minimum)
    local_outdated(package)
    testthat::expect_error(calibrated_workflow(base, "truth", seed = 42, tuning = config),
                           expected, fixed = TRUE)
    testthat::expect_error(generics::fit(spec, data), expected, fixed = TRUE)
  })
  # Without tuning, an outdated tuning package is irrelevant.
  fixed <- workflows::update_recipe(base, recipes::recipe(truth ~ x, data = data))
  local_outdated("tune")
  testthat::expect_s3_class(generics::fit(calibrated_workflow(fixed, "truth", seed = 42), data), "workflow")
})

testthat::test_that("workflow entry points name an outdated integration package", {
  skip_if_no_integration()
  data <- data.frame(x = sin(1:80), truth = factor(rep(c("yes", "no", "no", "yes"), 20)))
  base <- workflows::workflow() |> workflows::add_formula(truth ~ x) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  earlier <- generics::fit(base, data[1:40, ])
  split <- rsample::initial_split(data)
  expected <- function(package) paste0("Workflow integration requires optional package ", sQuote(package),
                                       " >= ", declared_minimum(package))
  for (package in integration) local({
    testthat::expect_length(declared_minimum(package), 1L)
    local_outdated(package)
    testthat::expect_error(calibrated_workflow(base, "truth"), expected(package), fixed = TRUE)
  })
  # The same check guards the other entry points.
  local_outdated("parsnip")
  testthat::expect_error(calibrate_workflow(earlier, data[41:60, ], "truth"), expected("parsnip"), fixed = TRUE)
  testthat::expect_error(local_calibration_splits(split, c("x", "truth")), expected("parsnip"), fixed = TRUE)
})

testthat::test_that("Tailor postprocessing names an outdated tailor or probably; Sigmoid needs neither", {
  skip_if_no_integration("tailor", "probably")
  data <- data.frame(x = sin(seq_len(160)), truth = factor(rep(c("yes", "no", "no", "yes"), 40)))
  base <- workflows::workflow() |> workflows::add_formula(truth ~ x) |>
    workflows::add_model(parsnip::logistic_reg(engine = "glm"))
  tailor_post <- list(method = "tailor_logistic", strategy = "holdout", prop = .3)
  sigmoid_post <- list(method = "sigmoid", strategy = "holdout", prop = .3, sigmoid_input = "probability")
  spec <- calibrated_workflow(base, "truth", seed = 1, postprocessing = tailor_post)
  for (package in c("tailor", "probably")) local({
    minimum <- declared_minimum(package)
    testthat::expect_length(minimum, 1L)
    expected <- paste0("Postprocessing requires optional package ", sQuote(package), " >= ", minimum)
    local_outdated(package)
    testthat::expect_error(calibrated_workflow(base, "truth", postprocessing = tailor_post), expected, fixed = TRUE)
    testthat::expect_error(generics::fit(spec, data), expected, fixed = TRUE)
    fitted <- generics::fit(calibrated_workflow(base, "truth", seed = 1, postprocessing = sigmoid_post), data)
    testthat::expect_identical(nrow(predict(fitted, data[1:3, "x", drop = FALSE], type = "prob")), 3L)
  })
})

testthat::test_that("skip_if_no_integration() skips below a declared minimum and runs otherwise", {
  for (pkg in c(integration, "tune", "dials", "yardstick", "tailor")) testthat::skip_if_not_installed(pkg, declared_minimum(pkg))
  # In the full environment the shared test guard must not skip.
  testthat::expect_no_condition(skip_if_no_integration("tune"), class = "skip")
  for (package in c("recipes", "tidyselect", "tune", "dials", "yardstick", "tailor")) local({
    local_outdated(package)
    testthat::expect_condition(skip_if_no_integration("tune"), declared_minimum(package), class = "skip")
  })
  local_outdated("tune")
  testthat::expect_no_condition(skip_if_no_integration(), class = "skip")
})

testthat::test_that("test guards skip missing and outdated packages by their DESCRIPTION minimum", {
  testthat::expect_null(declared_minimum("nnet"))
  testthat::expect_identical(declared_minimum("future"), "1.67.0")
  testthat::expect_condition(skip_if_no_packages("vennabersAbsent"), "vennabersAbsent", class = "skip")
  testthat::expect_false(packages_available("vennabersAbsent"))
  testthat::expect_true(packages_available("stats"))
  skip_if_no_packages("future")
  local_outdated("future")
  testthat::expect_condition(skip_if_no_packages("future"), declared_minimum("future"), class = "skip")
  testthat::expect_false(packages_available("stats", "future"))
})

testthat::test_that("tests skip through the shared guards and never on another file's objects", {
  # requireNamespace() turns a missing package into a pass, a skip without a
  # minimum turns an outdated one into a failure, and exists() finds globals
  # that other test files define.
  files <- setdiff(list.files(testthat::test_path(), "[.]R$"), c("helper-helpers.R", "test-optional-packages.R"))
  gated <- vapply(files, function(file) {
    any(grepl("requireNamespace|skip_if_not_installed|\\bexists[(][\"'][^.]", readLines(testthat::test_path(file))))
  }, logical(1))
  testthat::expect_identical(files[gated], character())
  # A block that runs a reduced variant must record it with a later skip.
  unrecorded <- vapply(files, function(file) {
    lines <- readLines(testthat::test_path(file))
    reduced <- grep("packages_available[(]", lines)
    ends <- grep("^[}][)]", lines)
    skips <- grep("^  skip_if_no_packages[(]", lines)
    any(vapply(reduced, function(line) !any(skips > line & skips < min(ends[ends > line])), logical(1)))
  }, logical(1))
  testthat::expect_identical(files[unrecorded], character())
})
