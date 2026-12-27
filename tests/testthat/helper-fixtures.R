# Data, plans and reference calculations that several test files use. A one-line
# plan or data set stays in the test that chooses it.

# A parity fixture from extdata; every column but `text_columns` is numeric.
read_fixture <- function(name, text_columns) {
  fixture <- read.csv(file.path("extdata", name), colClasses = "character")
  for (column in setdiff(names(fixture), text_columns)) fixture[[column]] <- as.numeric(fixture[[column]])
  fixture
}

# Class probabilities of a fitted workflow as a matrix with the class names as
# column names, in the order of `classes` where given.
probability_matrix <- function(model, data, classes = NULL) {
  p <- predict(model, data, type = "prob")
  if (!is.null(classes)) p <- p[paste0(".pred_", classes)]
  p <- as.matrix(p)
  colnames(p) <- sub("^\\.pred_", "", colnames(p))
  p
}

# One-vs-one coupling written down independently of the package. Column j of
# `q` is the probability of the second class of pair j.
couple_reference <- function(q, classes) {
  pairs <- combn(classes, 2, simplify = FALSE)
  p <- vapply(classes, function(cl) {
    relevant <- which(vapply(pairs, function(pair) cl %in% pair, logical(1)))
    odds <- lapply(relevant, function(j) {
      prob <- if (cl == pairs[[j]][2L]) q[, j] else 1 - q[, j]
      (1 - prob) / prob
    })
    1 / (1 + Reduce(`+`, odds))
  }, numeric(nrow(q)))
  p <- matrix(p, nrow(q), length(classes))
  p / rowSums(p)
}

# Binary data whose truth is quadratic in x, with a workflow that tunes the
# polynomial degree.
polynomial_binary_data <- function(n) {
  withr::with_seed(11, {
    x <- rnorm(n, sd = 1.5)
    truth <- factor(ifelse(stats::runif(n) < stats::plogis(x - .4 * x^2 + .5), "yes", "no"), levels = c("no", "yes"))
    data.frame(row_id = seq_len(n), x = x, truth = truth)
  })
}
polynomial_tuned_base <- function(data, engine = parsnip::logistic_reg(engine = "glm")) {
  recipe <- recipes::recipe(truth ~ ., data = data) |>
    recipes::update_role(row_id, new_role = "id") |>
    recipes::step_poly(x, degree = tune::tune("degree"))
  workflows::workflow() |> workflows::add_recipe(recipe) |> workflows::add_model(engine)
}
flip_truth <- function(data, rows) {
  data$truth[rows] <- ifelse(data$truth[rows] == "yes", "no", "yes")
  data
}

# Positional plans keep every role fixed when target values are mutated.
positional_va <- function(data) {
  n <- nrow(data)
  rsample::make_splits(list(analysis = seq_len(n - n %/% 4L), assessment = seq.int(n - n %/% 4L + 1L, n)), data)
}
positional_holdout <- function(data) {
  n <- nrow(data)
  rsample::make_splits(list(analysis = seq_len(n - n %/% 3L), assessment = seq.int(n - n %/% 3L + 1L, n)), data)
}
positional_ensemble <- function(data) {
  n <- nrow(data)
  half <- list(seq_len(n %/% 2L), seq.int(n %/% 2L + 1L, n))
  rsample::manual_rset(lapply(half, function(P)
    rsample::make_splits(list(analysis = setdiff(seq_len(n), P), assessment = P), data)), c("first", "second"))
}
unstratified_selection <- function(d) rsample::vfold_cv(d, v = 2)
stratified_selection <- function(d) rsample::vfold_cv(d, v = 2, strata = truth, pool = 0)

# An integer tuning parameter from 1 to `upper`.
integer_param <- function(id, upper) dials::new_quant_param(type = "integer", range = c(1L, upper),
  inclusive = c(TRUE, TRUE), label = stats::setNames(id, id))

# Numeric data without randomness, with a workflow that normalizes for lm.
sine_regression_data <- function() data.frame(x = sin(1:96), z = cos((1:96) / 4),
  truth = 10 + 3 * sin(1:96) + cos(1:96) + sin((1:96) / 4))
sine_regression_base <- function(d) workflows::workflow() |>
  workflows::add_recipe(recipes::recipe(truth ~ ., d) |> recipes::step_normalize(recipes::all_numeric_predictors())) |>
  workflows::add_model(parsnip::linear_reg(engine = "lm"))
environment(sine_regression_base) <- globalenv() # a saved recipe keeps the environment of its formula
