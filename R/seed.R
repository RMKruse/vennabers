# Every seed scope the package opens for a fit, a seeded fit and each tuning
# candidate fit, and corp_plot()'s band use one fixed RNG kind, R's default
# since 3.6.0, whatever kind is set. tune runs each resample, also of the
# package's own searches, under L'Ecuyer-CMRG, so without it the same `seed`
# gave other splits and selections inside tune::fit_resamples() or a search
# than fit() on the same rows. Scopes nested in these keep the fixed kind.
.seed_kind <- c("Mersenne-Twister", "Inversion", "Rejection")

# Sets `seed` under .seed_kind until `envir` exits, then restores the caller's
# random state and RNG kind, also the absence of `.Random.seed`. withr restores
# the kind through `.Random.seed`; without one, the kind is reset here.
.local_seed <- function(seed, envir = parent.frame()) {
  kind <- RNGkind()
  had_seed <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  # Registered first so it runs after withr's restore.
  withr::defer({
    if (!identical(RNGkind(), kind)) {
      suppressWarnings(RNGkind(kind[[1L]], kind[[2L]], kind[[3L]]))
      if (!had_seed) rm(".Random.seed", envir = globalenv())
    }
  }, envir = envir)
  withr::local_seed(seed, .local_envir = envir, .rng_kind = .seed_kind[[1L]],
    .rng_normal_kind = .seed_kind[[2L]], .rng_sample_kind = .seed_kind[[3L]])
  invisible()
}

# Evaluates `code` under .local_seed(seed).
.with_seed <- function(seed, code) {
  .local_seed(seed)
  code
}
