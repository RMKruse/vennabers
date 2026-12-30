# Case weights in a model and calibration search on data with a schema.

testthat::test_that("a weighted search with a schema equals the one on data encoded by hand", {
  skip_if_no_integration("tune")
  original <- tuned_data()[c("x", "z", "truth", "w")]
  names(original)[1:3] <- c("x 1", "z", ".pred_class")
  columns <- original[1:3]
  schema <- venn_abers_schema(columns, ".pred_class")
  encoded <- venn_abers_encode(columns, schema)
  by_hand <- as.data.frame(lapply(encoded, identity))
  attr(by_hand, "vennabers_schema") <- NULL
  outcome <- schema$encoded_outcome
  x <- schema$columns[["x 1"]]
  testthat::expect_named(by_hand, unname(schema$columns))
  for (method in c("grid", "bayes")) for (strategy in c("two_stage", "joint")) for (own in c(FALSE, TRUE)) {
    label <- paste(method, strategy, if (own) "recipe with the weight column")
    run <- function(data, ...) {
      data$w <- original$w
      # A base recipe may know the weight column of the calibrated workflow.
      recipe <- recipes::recipe(stats::reformulate(".", outcome), if (own) data else data[names(data) != "w"])
      base <- workflows::workflow() |> workflows::add_model(parsnip::logistic_reg(engine = "glm")) |>
        workflows::add_recipe(rlang::inject(recipes::step_poly(recipe, !!x, degree = tune::tune("size"))))
      suppressWarnings(generics::fit(workflows::add_case_weights(calibrated_workflow(base, outcome, ..., seed = 3,
        loss = tune::tune("option"), tuning = list(strategy = strategy, model = size_search(method),
          calibration = option_search("grid", "loss"), selection_prop = .4)), w), data))
    }
    fitted <- venn_abers_tuning(run(encoded, schema = schema))
    reference <- venn_abers_tuning(run(by_hand))
    same <- c("chosen", "selected", "candidates", "scores", "resamples", "roles")
    testthat::expect_identical(fitted$calibration[same], reference$calibration[same], info = label)
    testthat::expect_identical(fitted$models$Inductive1[same], reference$models$Inductive1[same], info = label)
    testthat::expect_true(all(fitted$models$Inductive1$candidates$status == "eligible"), info = label)
  }
})
