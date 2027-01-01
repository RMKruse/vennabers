# Build and verify a release candidate

Use R >= 4.5, Git, Pandoc (for the HTML vignettes) and a working LaTeX
installation (`R CMD Rd2pdf`). Install `knitr` and `rmarkdown` with the other
suggested packages below. The builder uses R's own
[SHA-256 support](https://stat.ethz.ch/CRAN/bin/windows/base/old/4.5.0/NEWS.R-4.5.0.html)
and has no additional R dependencies. Run from a fresh checkout of the
candidate commit. Disposable archives, installed libraries, logs and RDS
results belong outside `.scratch`; keep only the Markdown result summary there.

The commands below are those of 1.2.0, with 1.1.0 (tag `v1.1.0`) as the
previous release; `--ref v1.2.0` is the release branch, whose tip must be the
candidate commit. For a later release, use its versions in the commands. The
`archive-comparison` and `performance-comparison` workflows on this branch
compare with 1.1.0 from CRAN by default. While 1.1.0 is not on CRAN, pass
`-f previous_ref=v1.1.0`; to compare with another release, pass
`-f previous=<version>`.

## One-time setup

Choose a new dependency library and install the packages from `Suggests`:

```r
deps <- "/absolute/path/to/deps"
dir.create(deps, recursive = TRUE)
d <- read.dcf("DESCRIPTION")
packages <- trimws(sub(" *[(].*", "", strsplit(d[1, "Suggests"], ",")[[1]]))
install.packages(packages, lib = deps, repos = "https://cloud.r-project.org", Ncpus = 1)
```

After setup, point `R_LIBS` at that library. Runtime verification does not
install packages, download reference fixtures or invoke Python. Committed
fixtures include their Python provenance; their generator is for fixture
maintenance only. Record R, OS, BLAS and dependency versions for each run.

## Candidate and local evidence

```sh
Rscript --vanilla tools/build-candidate.R HEAD /absolute/path/to/new-candidate-dir
```

The output contains a Git export in `checkout/`, the source tarball,
`vennabers-manual.pdf`, `candidate.dcf` (package version, full commit/tree,
source/PDF SHA-256, R and platform), `SHA256SUMS`, and `contents.csv` with hashes
of every packaged file. The build executes the vignettes and includes their
HTML and extracted R code. The builder compares every committed test, fixture,
installed example and vignette source with the unpacked archive and fails on
omission or changes. Local edits and untracked files cannot enter the export. A rebuild
may have different archive/PDF hashes because of packaging timestamps; retain
and share the specific hashed archive for all checks of the same candidate.

Install and check that archive, keeping output in a temporary directory:

```sh
R CMD INSTALL --install-tests --library=/absolute/path/to/new-lib /absolute/path/to/vennabers_1.2.0.tar.gz
Rscript --vanilla tools/test-build-candidate.R
Rscript --vanilla tools/test-verify.R
Rscript --vanilla tools/test-acceptance-v09-package.R
Rscript --vanilla tools/test-migration-v09.R
Rscript --vanilla tools/verify.R 4 /absolute/path/to/vennabers_1.2.0.tar.gz
Rscript --vanilla tools/acceptance-v09-package.R /absolute/path/to/new-lib /absolute/path/to/deps /absolute/path/to/vennabers_1.2.0.tar.gz /absolute/path/to/package-evidence
```

Create the installation library before `R CMD INSTALL`. The complete suite
uses four test processes by default, with BLAS/OpenMP limited to one thread;
individual worker tests use at most two workers. Use fewer test processes on
smaller hosts. To verify product HTTP(S) independence, set `http_proxy` and
`https_proxy` to `http://127.0.0.1:9`, `HTTP_PROXY` and `HTTPS_PROXY` likewise,
and `no_proxy`/`NO_PROXY` to empty for the complete-suite command. The package
acceptance tool already applies the lowercase dead proxy to its processes.
This is an HTTP(S) failure check, not a claim of a physically disabled network.

The package acceptance tool runs unmapped tutorials in fresh processes and
checks the core without integration packages and all Rd examples. Its
`acceptance-v09-example-coverage.csv` maps the larger installed examples to
their full-suite owners. Therefore run it only after the complete suite passes
with no skips on this archive. All 47 installed files are accounted for across
suite, core, helpers and standalone examples.

Run `R CMD check --as-cran /absolute/path/to/vennabers_1.2.0.tar.gz` from a
temporary working directory. Leave `NOT_CRAN` unset for the short CRAN profile:
`tests/cran-long-tests.txt` explicitly lists the longer process/worker and
integration matrix files excluded there, without removing them from the
tarball. `NOT_CRAN=true` enables the full in-check suite; `tools/verify.R`
without `--quick` executes every installed test file, irrespective of the CRAN
profile. Never use `--quick` for release evidence.
Allow R's incoming/index/time checks their own online access and report their
findings separately from product tests. Inspect each new NOTE and WARNING;
do not inherit an earlier environment's explanations.

## Reused acceptance and benchmark sources

All these sources are committed and excluded from the R source package by
`.Rbuildignore`; expensive benchmarks never become regular package tests.

| Source | Scope |
| --- | --- |
| `acceptance-v09-package.R` and coverage CSV | Installation, core-only operation, load orders, installed tutorials and static Python/network scan |
| `acceptance-v09-matrix.R` | 80 original Grid/Bayes cases and 40 targeted postprocessing cases; CLI and optional `MATRIX_ONLY` selection documented in its header |
| `migration-v09.R` | Migration from the fixed 0.9.0 commit, 22 representative saved-object/refit paths |
| `saved-fits.R` | Objects saved with an earlier 1.x release: the 22 cases of `migration-v09.R` and three unfitted specifications must predict, print and return details and tuning records exactly as before; see "Saved fits (1.x)" |
| `xgboost-early-stopping.R` | Real XGBoost early-stopping fits on every local fit; xgboost stays outside `Suggests`, so install it in a throwaway library and pass that after the candidate library |
| `ecosystem.R` | Case weights and the tailor components with workflowsets, racing from finetune and a real XGBoost model, compared with plain weighted fits and the manual functions; see "Ecosystem check (1.x)" |
| `corp-parity-reliabilitydiag.R` | Counter-comparison of the CORP estimate and both resampling bands of `corp_plot()` with reliabilitydiag 0.2.1 (48 runs); reliabilitydiag stays outside `Suggests`, so pass a throwaway library holding it |
| `counter-comparison.sh` and its `counter-comparison-*` sources | Counter-comparison with MAPIE, calibrated-explanations and fast-ivap (ptocca/VennABERS); see "Counter-comparisons (1.x)" |
| `corp-coverage-study.R` and `test-corp-coverage-study.R` | Simulated pointwise coverage of the CORP bands (hard criterion for the consistency band only) and one-call run time and memory; a measurement, not a performance gate |
| `benchmark-v08.R` | Historical v0.8 measurement source |
| `benchmark-shared-v09.R` | Shared-capability comparison with seeded identical outer splits |
| `benchmark-v09.R` | Postprocessing cases, phase timings, heap peaks, RDS sizes and fit/retention counters |
| `run-benchmarks-v09.sh` / `summarize-benchmarks-v09.R` | Serial runner of the v0.8/v0.9 cases on both libraries (`previous`/`candidate`), `/usr/bin/time -l` on macOS and `-v` on Linux, exit 1 on a failed case, quick mode `BENCH_QUICK=1`, thread variables from `single-thread.env`; parts shared and v09 of the performance comparison. The historical Markdown summary reads only the old v0.8/candidate layout; preserve the cases' protocol |

These are reusable inputs, not evidence for a candidate. For 1.1 all benchmark
cases of v0.3 to v0.9 run against the previous release, from 1.2 on those of
the affected paths (`RELEASE-ROADMAP-1.x.md` §3.4); see "Performance
comparison (1.x)".

## Candidate handoff and corrections

The release log must record the full candidate commit, version and archive hash
from `candidate.dcf`, and for every check its commands, environment, results
and disposition of findings. Use the same archive for all local checks. CI and
the Linux reference machine build their own archives from the candidate commit;
record their hashes too. Any later product correction creates a new candidate
identity: rebuild, list affected behaviour/platform/performance evidence, and
rerun it before release. Old green runs cannot certify changed code; the only
exception is the text-only correction below.

The local checks replace neither the CI matrix nor the Linux reference run of
the performance comparison. `R-CMD-check` runs by itself only on pushes to
`main`, so start it by hand on the candidate ref:

```sh
gh workflow run R-CMD-check.yaml --ref v1.2.0
```

**Text-only correction.** A new candidate is a text-only correction of the
previous candidate when the file hashes of both archives (`contents.csv`, or
computed from the two tarballs) differ only in `DESCRIPTION`, `NEWS.md`,
`inst/CITATION`, `inst/WORDLIST` and `build/partial.rdb`, and the two
`DESCRIPTION` files differ only in `Title`, `Description` and the fields the
build sets (`Packaged`). Then the performance comparison and the
counter-comparisons are carried over from the previous candidate: the release
log names that candidate's commit and archive hash, the commands of the
comparison and their output. Everything that checks identity, Rd,
`DESCRIPTION` or NEWS reruns on the new candidate: build, `R CMD INSTALL`,
`--as-cran`, `verify.R`, the suite, the package acceptance, the tool tests, the
local archive comparison and, on CI, the matrix and the archive comparison. If
the comparison shows any other difference, stop before any rerun and record the
finding for a decision; do not start the long reruns on your own.

## Minor checkpoint (1.x)

Before each 1.x minor candidate, record in the release log
(`RELEASE-ROADMAP-1.x.md` §9.1):

1. New releases of the main reference and of every procedure reference: adopt
   each new capability as a new ticket (never in the current minor) or record
   that it is not adopted. Changed values keep the pin and become a D entry
   and a 2.0 candidate. Only this record blocks the release. Review the main
   reference by running the fixture generators against each new release, as
   described in "Parity fixture generators (1.x)" below. The procedure
   reference for direct Sigmoid outputs is scikit-learn; review it as described
   in "Sigmoid procedure reference (1.x)" below.
2. Rerun the counter-comparison scripts under `tools/` against current
   releases (see "Counter-comparisons (1.x)" below); otherwise note "last
   checked with version X".
3. Recheck preprint validity statements and update their labels in the help
   pages and `inst/PARITY.md` once they are peer reviewed.
4. From 1.2 on, review the weekly CI run against tidymodels `main` and file
   breaks of the fenced internals as tickets. See "Weekly run against
   tidymodels (1.x)" below.

Also run the archive comparison against the previous CRAN release
(`RELEASE-ROADMAP-1.x.md` §3.2) on every CI platform; see below.

## Weekly run against tidymodels (1.x)

The `tidymodels-main` workflow runs the complete suite every Monday against
GitHub `main` of tailor, probably, workflows, tune, parsnip, hardhat, recipes
and yardstick; every other dependency is the CRAN release. It is an early
warning, never a required check. At the minor checkpoint, read the result here:

```sh
gh run list --workflow tidymodels-main.yaml --limit 5
gh issue list --label tidymodels-main --state all
gh workflow run tidymodels-main.yaml                  # a fresh run of the development branch
gh workflow run tidymodels-main.yaml -f ref=<ref>     # or of another ref
```

- Record the date, the tested ref and the result of the newest run. Its step
  "Install and name the development versions" lists the upstream commits.
- A failure opens one issue with the label `tidymodels-main`; later failures,
  manual runs included, comment on it while it is open. Close it once a run
  passes. `verify.R` also fails on warnings and skips, so an upstream
  deprecation counts as a failure.
- An error `Unsupported <package> <version>: ... has no ...` means that an
  undocumented part changed that vennabers reads. All these reads are in
  `R/tidymodels_internals.R`, one section per package (ADR 0003).
- GitHub starts schedules only for the file on `main`, and stops them after 60
  days without repository activity. If the newest run is older than a week, run
  `gh workflow enable tidymodels-main.yaml`.
- The workflow tests the branch in `DEVELOPMENT_BRANCH`, or `dev` while that
  branch does not exist. Set it to the next minor's branch when that is opened;
  the change takes effect once it is on `main`.

## Ecosystem check (1.x)

`tools/ecosystem.R` runs weighted calibrated workflows and the two tailor steps
with workflowsets, finetune and xgboost. None of these packages may enter
`DESCRIPTION`, so no test or `R CMD check` covers them. It takes about half a
minute. Run it at the minor checkpoint, by hand or on GitHub:

```sh
Rscript --vanilla tools/ecosystem.R <candidate-lib> <ecosystem-lib>
gh workflow run ecosystem.yaml --ref <ref>            # once the file is on main
```

`<ecosystem-lib>` is a throwaway library with workflowsets, finetune, xgboost,
lme4 and BradleyTerry2. Every line `ok` is a comparison with a calculation
outside the package; any difference stops the script. The lines `limit` name
what does not work today and is documented in `vignettes/tuning.Rmd`. A line
`CHANGED` does not fail the run: check the limit again and change the vignette.
stacks is not tested.

## Saved fits (1.x)

Objects saved with an earlier 1.x release must work as before. Run this once per
earlier minor, each installed in its own library; it takes about a minute:

```sh
Rscript --vanilla tools/saved-fits.R <previous-lib> <candidate-lib> <deps-lib> /absolute/path/to/new-temporary-out-dir
```

Any difference in predictions, details, tuning records or printed output is
named and makes the exit status 1. The specifications are fitted only by the
candidate, so a documented "Changed result" of a minor in between can show up
there.

## Sigmoid procedure reference (1.x)

The procedure reference is scikit-learn's `_SigmoidCalibration`, pinned to 1.7.2
(`inst/PARITY.md`). Compare `sklearn/calibration.py` and the loss it uses
between the pin and every newer release, then run the stored inputs through each
release, the pin first, with NumPy and SciPy at the fixture's versions:

```sh
for version in 1.7.2 <newer releases>; do
  uv run --no-project --python 3.12 --with scikit-learn==$version \
    --with numpy==2.5.3 --with scipy==1.18.1 \
    python -I tools/sigmoid-reference-review.py /absolute/path/to/out
done
```

- `direct` is the procedure reference, and `direct_logit` is the same calibrator
  on clipped logits, the reference of `sigmoid_input = "probability_logit"`. The
  script fails if either differs from its stored fixture or the pinned run by
  more than `1e-7` or is not finite. For a newer release that is a D entry and a 2.0 candidate; for the pin itself it is
  a wrong environment.
- The `public_*` paths show how `CalibratedClassifierCV` feeds the calibrator.
  Differences there are changes of scikit-learn's composition, not of the
  procedure reference; record them for the maintainer. From 1.10.0 on,
  `CalibratedClassifierCV` uses the input of `direct_logit`.
- The script never writes the fixtures, and the pin does not move.

## Parity fixture generators (1.x)

Every stored parity fixture in `tests/testthat/extdata` comes from a generator
tracked in `tools/`; the Sigmoid generator sits next to its fixtures. Each
`*-environment.json` record names its generator, the reference version and
commit, the environment and the SHA-256 of every fixture.

| Generator | Fixtures | Records | Environment |
| --- | --- | --- | --- |
| `tools/generate-cross-fixtures.py` | `cross-calibration.csv`, `cross-predictions.csv`, `cross-combined.csv` | `cross-environment.json` | A |
| `tools/generate-binary-options-fixtures.py` | `binary-options-*.csv` | `binary-options-environment.json` | A |
| `tools/generate-multiclass-fixtures.py` | `ovo-*.csv`, `ovr-*.csv` | `ovo-environment.json`, `ovr-environment.json` | A |
| `tools/generate-full-model-fixtures.py` | `full-model-reference.csv` | `full-model-environment.json` | B |
| `tools/generate-regression-fixtures.py` | `regression-*.csv`, `cross-regression-*.csv` | `regression-environment.json`, `cross-regression-environment.json` | B, reference from a source checkout |
| `tools/generate-randomized-fixtures.py` | `randomized-*.csv` | `randomized-environment.json` | C |
| `tests/testthat/extdata/generate-sigmoid-reference.py` | `sigmoid-reference.csv`, `probability-logit-reference.csv` | `sigmoid-environment.json`, `probability-logit-environment.json` | "Sigmoid procedure reference (1.x)" |

`sigmoid-line-search.csv` has no generator: it was captured from a v0.9
acceptance run, and `sigmoid-environment.json` pins its hash and states its
origin.

All three environments run Python 3.14.6 with venn-abers 1.5.4 from PyPI
(its sdist has the recorded hash), SciPy 1.18.1, pandas 3.0.5 and scikit-learn
1.9.0. They differ in NumPy: A 2.5.2, B 2.5.3, C 2.4.6. The regression
generator imports the reference from a checkout of
`https://github.com/ip200/venn-abers` at commit
`0e7b4bc575ce230134576ba1c76688d46bf99ac7` (tag `v1_5_4`) and checks it. uv
must be recent enough to provide Python 3.14.6 (`uv python list 3.14.6`).

Rerun the generators into an empty directory and compare, from the
repository root. Run the cross generator first: the binary-options,
multiclass and full-model generators read its record, and binary options also
its CSVs, from the same directory.

```sh
out=/absolute/path/to/empty/dir
checkout=/absolute/path/to/venn-abers   # the source checkout above
pinned() {
  uv run --no-project --python 3.14.6 --with scipy==1.18.1 \
    --with pandas==3.0.5 --with scikit-learn==1.9.0 "$@"
}
for g in cross binary-options multiclass; do
  pinned --with venn-abers==1.5.4 --with numpy==2.5.2 \
    python -I tools/generate-$g-fixtures.py "$out"
done
pinned --with venn-abers==1.5.4 --with numpy==2.5.3 \
  python -I tools/generate-full-model-fixtures.py "$out"
PYTHONPATH="$checkout/src" pinned --with numpy==2.5.3 \
  python tools/generate-regression-fixtures.py "$out"
pinned --with venn-abers==1.5.4 --with numpy==2.4.6 \
  python -I tools/generate-randomized-fixtures.py "$out"
for f in "$out"/*; do cmp "$f" "tests/testthat/extdata/${f##*/}"; done
```

Every file must be identical, records included. Without the directory
argument a generator overwrites the stored files; do that only to add a
fixture deliberately, never to move a pin.

At the minor checkpoint, review each new release of the main reference:

1. Compare the numerical module. If `venn_abers.py` in the new sdist has the
   pinned SHA-256 `ea7816e8832eef3f0fa129d2bb80dffae4efcb785f37f083fc087136edb720a5`,
   its values cannot differ; record that and stop.
2. Otherwise run the commands above with `REFERENCE_REVIEW=1` set,
   `--with venn-abers==<release>` and, for the regression generator, the
   checkout at the release's commit. Review mode lifts the version, hash and
   commit checks and requires the directory argument. Its records still name
   the pin; only the installed versions differ.
3. `cmp` lists every fixture whose values changed. To see whether vennabers
   still agrees within the tolerances of `inst/PARITY.md`, copy the review
   CSVs into `tests/testthat/extdata` of a scratch worktree and run the tests
   there; a failing parity test is a changed value.

A changed value keeps the pin and the stored fixture and becomes a D entry
and a 2.0 candidate. A generator that fails on the new release, through a
changed internal or a failing check, is a finding to record, not a fixture to
fix.

## Counter-comparisons (1.x)

Counter-comparisons check other Venn-Abers software on identical arrays; they
are not binding and never block a release (`inst/PARITY.md`,
"Counter-comparisons"). Each one is re-run at the minor checkpoint, from the
repository root and without building the package archive. The library must hold
the package of this checkout: `counter-comparison-inputs.R` compares the R code
of the loaded vennabers with `R/` and stops when they differ, for example when
it finds an older release in the site library.

```sh
R CMD INSTALL -l /absolute/path/to/temporary-library .
Rscript --vanilla tools/test-counter-comparison.R /absolute/path/to/temporary-library
tools/counter-comparison.sh /absolute/path/to/temporary-out-dir /absolute/path/to/temporary-library
Rscript --vanilla tools/corp-parity-reliabilitydiag.R /absolute/path/to/temporary-library <reliabilitydiag-library>
```

- `counter-comparison.sh` compares MAPIE and calibrated-explanations, with the
  main reference `venn-abers` 1.5.4 as a control, in under a minute. It needs
  network access to PyPI and `uv` or `python3.12`. Python runs only in a
  temporary virtual environment from `counter-comparison-requirements.txt`;
  the R side is `counter-comparison-inputs.R`, the Python side
  `counter-comparison-mapie-ce.py`. Both Python scripts share
  `counter_comparison_common.py`: arguments, the main reference's module
  hash, the check of the pinned modules, the tolerance, how values are
  compared, reading the inputs and writing the summaries.
  `test_counter_comparison_common.py` checks the comparison of values and the
  module check and runs first, in the same environment. The
  output directory receives
  `summary.csv`, `causes.csv`, `examples.json`, their `-mapie-patched`
  variants and both environment records.
- One MAPIE case trains the base model in both packages with case weights, so
  the R side also needs parsnip, workflows, rsample and hardhat. Its rows in
  `summary.csv` have the path `VennAbersCalibrator(inductive=True).fit(sample_weight)`,
  its rows in `causes.csv` start with "case weights". The script stops when
  MAPIE accepts weights without scikit-learn's metadata routing; then correct
  `inst/PARITY.md`.
- The same run compares fast-ivap, the binary IVAP from `ptocca/VennABERS`,
  through `counter-comparison-fast-ivap.py` on the binary fixtures and the
  constructed edge sets of `counter-comparison-inputs.R`, again with the main
  reference as a control. It writes `summary-fast-ivap.csv`,
  `examples-fast-ivap.json` and `python-environment-fast-ivap.json`; its
  subsets split the rows by the position of the new score, by labels and by
  ties.
- Read `causes.csv` first: every row must report 0 unexplained differences.
  The control's largest difference in `summary.csv` must stay at rounding
  level. The patched run retrofits the main reference's upper tail value into
  MAPIE; with the 1.6.0 defect, only the 0.575 rounding row remains there.
  In both summaries `n_unequal` counts different binary64 representations (0
  and -0 differ), separately from the absolute difference and `n_over_tol`.
  In `summary-fast-ivap.csv`, `n_over_tol` must be 0 in every row; with
  fast-ivap 1.1.0, only its Cross Log merge is not bitwise equal to
  vennabers, by at most `1.67e-16` (2,088 values over both backends). The
  control is not bitwise equal in 8,972 values, 2,489 of them signed zeros.
- To check newer releases, raise the pins in
  `counter-comparison-requirements.txt` (keep `venn-abers==1.5.4`), rerun, and
  update versions, commits, module hashes, results and dates in
  `inst/PARITY.md`; the main reference's module hash is
  `REFERENCE_MODULE_SHA256` in `counter_comparison_common.py`. A new
  difference is explained there, never hidden by a tolerance; a proven
  reference defect becomes a D entry. For MAPIE and calibrated-explanations,
  also set `MODULE_SHA256` in `counter-comparison-mapie-ce.py` to the hashes of
  the installed modules, after comparing these with the files of the release
  tag. For fast-ivap, set `FAST_IVAP_COMMIT` and `FAST_IVAP_MODULE_SHA256` in
  `counter-comparison-fast-ivap.py` to the commit of the release tag and the
  hashes of its files. The scripts stop when the installed modules differ. The
  requirements pin versions without hashes on purpose; the reason is in the
  file.
  `test-counter-comparison.R` checks that the pins in the requirements, the
  Python scripts with their shared module and `inst/PARITY.md` agree, and that
  the scripts enforce every module hash recorded there.
- `corp-parity-reliabilitydiag.R` keeps its own throwaway library holding
  reliabilitydiag and its imports (see its header).

## Archive comparison (1.x)

Release fidelity: with the same scores, labels, options and fold assignments,
a 1.x candidate must reproduce the previous release bit for bit on the same
platform and R version. Run this for every 1.x minor and patch, after the
complete suite passes, from a checkout of the candidate:

```sh
Rscript --vanilla tools/test-archive-comparison.R
Rscript --vanilla tools/archive-comparison.R <previous> /absolute/path/to/vennabers_1.2.0.tar.gz /absolute/path/to/temporary-out-dir
```

`<previous>` is a CRAN version such as `1.1.0` (CRAN archive, or
`src/contrib` while it is the current release), a source tarball URL, or a
local source tarball. While the previous release is not on CRAN, pass its
durable candidate archive. The tool installs both versions into their own
libraries under the output directory; parsnip, workflows, hardhat, rsample,
tibble, generics, recipes, tailor, probably, tune, dials and yardstick come
from the caller's libraries. It is not part of `R CMD check`.

A fresh process per version runs the catalog in
`archive-comparison-cases.R`: every manual kernel (binary, OvO and OvR, each
Inductive and Cross, with and without `precision`; IVAR and CVAR with default,
`m` and `epsilon` moderation), predicted with both losses, as classes and with
details, CVAR with outcomes so large that the averaging over folds overflows,
one workflow per target (binary, OvO, OvR, regression), and a regression
workflow with `prediction_model = "full"` and an `isotonic_numeric`
postprocessing ensemble. These workflow cases start at the handover of the
scores: a `model_adapter()` returns fixed score columns and explicit splits fix
the folds, so engine fits and dependencies stay outside the comparison.

Since 1.2, six more cases start from a full workflow fit, with splits made
from a seed, recipes and real engines: pairwise training with a full model,
tuning (Bayes for a recipe step, Grid for `m`), a Tailor supplied with the base
workflow, a frozen workflow with a trained recipe and Tailor, and Sigmoid
postprocessing on probabilities (pairwise, inner ensemble) and on GLM links
(Cross, full model, holdout). Both versions
use the same installed dependencies, and the engines (`stats::glm()`,
`stats::lm()`) draw no random numbers, so a difference still comes from
vennabers.

`tools/test-archive-comparison.R` fails when no case reaches one of the numeric
functions that 1.1 changed, or when a full-fit case misses the functions of its
own path, warns, or changes with the session's random numbers. When a release
changes another numeric function, add it to the list, with a case if none
reaches it; when it renames a listed function, update the list. This check
needs vennabers built from the candidate sources and the packages above in the
library; without them the tool test says that it skipped the catalog, and names
what is missing. Each case records its predictions,
`venn_abers_details()` (workflows), `print()` output, warnings, the class of the
fitted object (for workflows also that of the engine state) and stored object
fields. Every case must produce all of these on both versions: an
error (with the operation that raised it; after a failed fit, every output
carries the fit error) or a missing or `NULL` output fails that row even when
both versions fail alike. Stored fields leave out recorded package versions,
the timings of engine fits (parsnip's `elapsed`) and Bayes searches
(`elapsed_seconds`), functions and environments, also those of a formula inside
a stored engine call; these differ between releases or processes without a
changed result.

The remaining outputs are compared with `identical(num.eq = FALSE, single.NA =
FALSE)`, so a single changed bit counts. The output directory holds
`comparison.csv` (one row per case and output with `status` `identical`,
`different` or `failed`, and as `detail` the first difference or, per failing
version, the operation and error message, plus one row per added field) and
`summary.md` (platform, R version, both vennabers versions and sources,
integration package versions, counts of different and failed outputs and of
added fields, and each such row; differences show both values to 17
significant digits). The tool prints the summary and exits with status 1 on
any difference or failure. Keep only the summary in the release log and remove
the directory afterwards.

**Added fields.** A stored field that only the candidate has gets its own row
with status `added` and its path, at any depth of the object. It does not fail
the comparison, but the release log names every added field and says why it is
there. Fields that both versions have are compared as before. A removed,
renamed or reordered field, a new column in a stored data frame and a changed
attribute stay differences. A new field can still change another output: the
manual regression kernels have no `print()` method, so R prints every field
they store.

On CI, start the `archive-comparison` workflow by hand on the candidate ref
(it must also exist on `main` to be offered). It runs the eight required
platform/R combinations and adds each summary to the job summary. `previous`
is the CRAN version of the previous release (default `1.1.0`);
`previous_ref` builds it from a Git ref instead:

```sh
gh workflow run archive-comparison.yaml --ref v1.2.0 -f previous=1.1.0        # 1.1.0 from CRAN
gh workflow run archive-comparison.yaml --ref v1.2.0 -f previous_ref=v1.1.0   # 1.1.0 from its tag
```

A release gets its tag `v<version>` on the submitted commit once CRAN has
accepted it. Until then, set `previous_ref` to that commit.

The CI job builds both packages without vignettes or manual; only R code and
data enter the comparison. Each combination uploads an
`archive-<os>-r-<r>` artifact with `summary.md`, `comparison.csv`, the logs
and `run.md`, which names the dispatched commit, the previous release and the
SHA-256 of both archives built on CI. These hashes differ from the local
candidate archive (packaging timestamps, no vignettes); the commit ties them
to it.

**Extending the catalog.** An option omitted from a call takes its default in
both versions, so the existing cases already cover the default of every new
option. Each minor adds its new options' defaults as explicit calls: add a
case with a new name whose `new_options` lists them, as
`list(fit = list(option = default), predict = list(option = default))`. The
candidate passes them, the previous release (which lacks them) does not. If a
stored field records that an option was passed explicitly, it is an added
field when it is new; when an existing field changes instead, compare the
outputs and justify the expected difference in the release log. Never
edit an existing case; the only exception is a documented defect correction
under §3.2, which adjusts the affected case with its reason.

## Performance comparison (1.x)

Each 1.x minor compares its candidate with the previous release in fresh
single-threaded processes (`RELEASE-ROADMAP-1.x.md` §3.4 and §4,
`RELEASE-ROADMAP.md` §3.5). Run it from a checkout of the candidate:

```sh
Rscript --vanilla tools/test-performance-comparison.R
Rscript --vanilla tools/performance-comparison.R [--parts new,performance,shared,v09] [--quick] \
  /absolute/path/to/vennabers_1.1.0.tar.gz /absolute/path/to/vennabers_1.2.0.tar.gz <deps-lib> <out>
Rscript --vanilla tools/performance-comparison.R --summarize <out>
Rscript --vanilla tools/performance-comparison.R --combine <out> <run>...
```

The reference run happens on the maintainer's Linux machine (see "Linux
reference run" below), with the `performance-comparison` workflow on GitHub
runners as the fallback; every other run is a rehearsal. `<out>` must be
empty or missing. Put it under
`venn-abers-candidates/<version>-<commit>/`, never in `.scratch`; the input
RDS files of part new alone take about 0.5 GB. The starter installs both
archives once into `<out>` and records their SHA-256. A probe process with
`R_LIBS=<lib>:<deps-lib>` must then load vennabers from that library in the
archive's version; every part runs with that `R_LIBS`. `<deps-lib>` supplies
everything else (on a Mac the site library will do) and is listed in
`packages.csv`.

On Linux the process peak comes from GNU time (`/usr/bin/time -v`, Debian
and Ubuntu package `time`); the starter stops at once if it is missing. macOS
uses its own `/usr/bin/time -l`. Parts new and performance run and read it
through the starter's `pc_timed` and `pc_parse_time`; `run-benchmarks-v09.sh`
calls it itself, and the starter reads its report with the same parser.

Every measuring process runs with one thread. `tools/single-thread.env` is
the only list of the thread variables (OpenMP, OpenBLAS, MKL, vecLib, BLIS):
the starter, `performance.R` and `benchmark-v11.R` read it, and
`run-benchmarks-v09.sh` sources it. `run.csv` records the list.

**Run kinds.** A run records four properties in `run.csv`: the platform
(Linux x86_64 or not), the machine, the scope (all parts, the default, or a
*partial run* with `--parts`) and the size (measurement size or a *smoke run*
with `--quick`). The starter detects the machine: `github` in a GitHub
Actions job (`GITHUB_ACTIONS=true`), `maintainer` for a Linux kernel built
for WSL2 (the maintainer's machine), `other` otherwise. Only a run on Linux
x86_64 on the maintainer's machine or a GitHub runner, with all parts at
measurement size, can be a *reference run* and acceptance evidence, and only
when it is complete: every part ended with exit 0, its coverage was checked
and no case is missing, every metric of its first pass has values on both
releases, and every case flagged `> 1.10` was remeasured by a
remeasurement that is itself complete, with each flagged metric remeasured
on both releases. Exit 0 never makes up for a missing case. Smoke runs,
partial runs, runs on other machines and incomplete runs are rehearsals. A
smoke run passes every path of the starter in little time, typically before
the run on the Linux reference machine. There is no time budget or limit;
the starter records the wall time per part and in total.

The parts run serially. A failed part does not stop the others; the summary
names failed and missing work, keeps every available measurement, and the
starter then exits with status 1. A valid smoke or partial run exits with
status 0 and serves as a rehearsal. A combination is meant to join all four
parts, so one without some part still writes its summary but exits with
status 1. Repeat a failed part as a partial run into a new directory.

**Coverage.** After each pass the starter reads the part's output and checks
the cases measured on each release against the cases expected for its part
and size: 9 new, 64 performance, 12 shared and 17 v09 cases on both releases.
A smoke run expects the same, except that shared has 6 cases (only the fixed
ones) and v09 has 16 (without `tuned-ensemble-full`). A remeasurement expects
only its flagged cases, on both releases. Cases are compared as sets, so a
case measured twice never hides a missing one. A part with missing cases
records them per release in its `status.csv` (`missing_previous`,
`missing_candidate`), exits with a nonzero status and is named in the summary
with each missing case and release; the other parts still run. A first pass
always measures every case of its part: the starter clears an inherited
`BENCH_CASES` filter. Coverage is checked per case, but a metric of a covered
case can still lack its values on one release (malformed or partial output,
such as an unreadable `.time` file) or hold an NA value. It then has no
median, ratio or flag, so the summary names it as missing work per release
(`metrics missing on candidate: <case> <metric>`), unless its case is already
named as failed.

Every part measures each case on the previous release and then on the
candidate before it goes on to the next case. **Remeasurement:** at
measurement size, a part whose cases carry a `> 1.10` flag runs once more
with only those cases (both libraries, same order) into
`<out>/<part>-remeasure/`. A flag counts as a regression only if the
remeasurement flags it again. Only a remeasured value on both releases for
the same part, case and metric decides; a metric remeasured on one release
or neither, or with a remeasured previous median of 0 and so no ratio, stays
`not remeasured`. `counters differ` is not remeasured,
because counters do not vary between runs. A smoke run has no flags and never
remeasures. A failed or incomplete remeasurement also makes the exit
status 1.

**Combined runs.** `--combine <out> <run>...` joins summarized runs of
disjoint parts into one run, as the CI workflow does with its one job per
part. The runs must agree in platform, machine, size, R, thread variables
and both archives (file, version, SHA-256); CPU, cores, RAM, OS, BLAS and the
dependency library may differ and are kept per part. Ratios never mix jobs:
each job measures both libraries. The joined run qualifies under the same
rule as a single run; a part that no joined run has is missing. `run.csv`,
`packages.csv` and `measurements.csv` of each run go to
`<out>/runs/<parts>/`, the status files to `<out>/<part>/`; `--summarize`
rebuilds a combined run from those copies and decides its status the same
way. `--combine` writes the summary and then exits with status 1 when work
failed or is missing, for example a joined part or remeasurement that failed
or missed cases or a part without a run, so an accidentally filtered part is
never taken for complete results.

On a Mac (Apple M5 Pro, 1.0.0 against itself) the smoke run of all parts
takes about 16 minutes and `<out>` holds about 0.85 GB; the run of all parts
at measurement size takes about 106 minutes and `<out>` holds about 1.3 GB,
mostly the input RDS files of parts performance (0.8 GB) and new. The
sections below give the time of each part.

**Outputs.** Besides the raw outputs in one directory per part, `<out>` holds:

- `measurements.csv`: single values in long form
  (`part, case, library, run, metric, value, unit`), runs 1-3 without the
  warm-up. Metrics have canonical names in seconds and bytes (`fit_seconds`,
  `predict_seconds`, `fit_heap_bytes`, `rds_bytes`, `process_peak_bytes`, ...);
  counters keep their part's name with unit `count`. The process peak covers
  warm-up and measured runs together and has an empty `run`. A last column
  `pass` is `first`, or `remeasure` for the values of a remeasurement.
- `comparison.csv`: one row per part, case and metric with both medians
  (computed from the single values of the first pass), `ratio`
  (candidate/previous, empty when the previous median is 0), `flag` and
  `note`, then `remeasure_ratio` and `remeasure_flag` of the remeasurement and
  `status` for each `> 1.10` flag: `confirmed` (the remeasurement flags it
  again: a regression to investigate), `not confirmed` or `not remeasured`
  (no remeasurement value on one release or both, for example after a
  failure, or a remeasured previous median of 0; `remeasure_ratio` and
  `remeasure_flag` then stay empty).
- `run.csv`: the run header as key-value pairs: run kind, start and end in
  UTC, CPU, cores, RAM, OS, R, BLAS/LAPACK, thread variables, both archives
  with file, version and SHA-256, and per part wall time, exit code, failed
  cases and the cases missing on each release (`missing_previous_<part>`,
  `missing_candidate_<part>`), plus the remeasured cases, wall time, exit
  code and missing cases of its remeasurement. `coverage_<part>` and
  `coverage_remeasure_<part>` are `checked` when the pass's status holds its
  coverage check, `not checked` when it does not, and empty when the pass did
  not run. Last come `failed` and `missing` (the work the summary names, or
  `none`) and `reference` (`TRUE` or `FALSE`, under the rule in "Run kinds").
  The starter writes the header before measuring and adds the derived fields
  afterwards. A combined run adds `combined_runs`, `packages`
  (`identical` or `differ`) and `cpu_<part>`, `cores_<part>`,
  `ram_bytes_<part>`.
- `packages.csv`: name and version of every package in `<deps-lib>`.
- `summary.md`: the short report.

`flag` is `> 1.10` for a time with ratio above 1.10 and at least 0.01 s
difference of the medians, or for a peak, heap or RDS size with ratio above
1.10 and at least 1 MiB difference; `counters differ` when a counter is not
equal between the libraries. `note` is `below 10 ms` when the previous time
median is below 0.01 s. A smoke run has no flags. Flags never fail a run;
release acceptance investigates and justifies each one.

`summary.md` starts with `Smoke run – not a measurement`,
`Not acceptance evidence (<platform>, <machine>, parts: ..., incomplete)`
(the machine only on Linux x86_64, `incomplete` when work failed or is
missing), `Reference run – maintainer's machine (WSL2)` or
`Reference run – GitHub runner (fallback)`; the headline always follows
`reference` in `run.csv`. Then come environment, wall times, remeasured
cases, the failed work (`Failed:`, a part or remeasurement with its failed
cases and the cases missing per release) and the missing work (`Missing:`, a
part that did not run or was not combined, a pass without a coverage check,
first-pass metrics without values on a release, flagged cases not remeasured, flagged metrics of a covered case not
remeasured on both releases); for a combined run also the host of each
part. It always shows the full table of the nine new cases (rows and knots
from the plan; time, process peak, heap and RDS size of the fit cases; the
flag names each flagged metric with its status). From the
historical parts it shows a count of cases, flagged, confirmed and improved
per part, the flagged rows with remeasure ratio and status, and a table
"Improvements": every time, peak, heap or RDS size with ratio below 0.90 and
at least the flags' absolute difference (0.01 s or 1 MiB). Improvements are
not remeasured, do not affect the exit status and are absent from a smoke
run; they back the release notes' performance claims for the historical
cases. Copy it unchanged to `.scratch/<version>/`; the other files stay in
`<out>`.

`--summarize <out>` rebuilds `measurements.csv`, `comparison.csv`,
`summary.md` and the derived fields of `run.csv` from the raw outputs and the
run header. It never measures and never changes the run kind; it decides
`failed`, `missing` and `reference` anew from the outputs, so a rebuild
reaches the same status as the run.

### Part new

`benchmark-v11.R` measures the nine performance cases of 1.1, each on both
libraries, previous before candidate:

| Case | Call | Measured window |
| --- | --- | --- |
| `ivap-1e6`, `ivap-1e7` | `venn_abers()` | fit |
| `ivar-1e6`, `ivar-1e7` | `venn_abers_regression()` | fit |
| `cvap-1e6` | `cross_venn_abers()`, 5 folds | fit |
| `cvar-1e6` | `cross_venn_abers_regression()`, 5 folds | fit |
| `cvar-predict-1e5`, `cvar-predict-1e6` | `predict()` of a CVAR with 1e4 calibration rows, 5 folds, `m = 1` | prediction of 1e5 or 1e6 new rows × 5 folds |
| `ivap-ties-1e7` | `venn_abers()`, scores rounded to 3 digits (997 distinct values) | fit |

The parent process writes one input RDS per case with fixed seeds (1001 for
the fits, 1801 for the CVAR prediction; generators of the 1.1 kernel
research) and `plan.csv` with rows, knots (`length(unique(score))` of the
input) and SHA-256. It stops if a continuous case does not have one distinct
score per row. Each case and library then runs in a fresh process under
`/usr/bin/time`, which checks the library and the input's SHA-256, makes one
warm-up and three measured runs and records per run the time, the `gc()` heap
peak and, for fits, the RDS size of the model. The CVAR prediction fits its
model in the same process outside the measured window and checks
`nrow(prediction) == n_new`. `--quick` divides all sizes by 100 (the CVAR
prediction keeps its model and predicts 1e3 or 1e4 rows) and makes one
measured run; the plan checks are the same. A failed case is listed in
`new/failed-cases.txt` and does not stop the others.

Single cases can be rerun directly with the installed libraries of a run:

```sh
Rscript --vanilla tools/benchmark-v11.R [--quick] --cases ivap-1e7,cvar-predict-1e6 \
  <out>/previous-lib <out>/candidate-lib <deps-lib> <new-dir>
```

On a Mac (Apple M5 Pro, 1.0.0 against itself) the smoke run of part new
takes 10-20 seconds and the run at measurement size 20-27 minutes. Against
itself, the process peak of `ivap-1e7` (1.5-1.7 GiB) varies by about 10 % in
either direction between runs and can pass the 1.10 flag; at measurement
size the times stay within 4 %, heaps and RDS sizes match.

### Part performance

`performance.R` runs the 64 cases of the v0.3-v0.7 suite (IVAP, CVAP,
multiclass, regression and the workflow, encoding, frozen, full and pairwise
paths) on both libraries. Their generators, seeds, models, options, measured
windows, counters and contract checks are those of v0.7; only the call and
the process handling changed, and each run (warm-up or measured) now
releases its fit before the next one fits. In v0.7 the retained-model counter
kept the previous run's engine reachable, so in unfrozen workflow cases the
next fit overlapped it in the process peak (1.1, #100). A check with real
fits covers this. Run it with the candidate library before a reference run,
with the Suggests on `R_LIBS` (without a library it uses the vennabers R
finds):

```sh
R_LIBS=<deps-lib> Rscript --vanilla tools/test-performance-fit-release.R [<out>/candidate-lib]
```

The starter runs `performance.R` as

```sh
R_LIBS=<out>/candidate-lib:<deps-lib> Rscript --vanilla tools/performance.R \
  <out>/candidate-lib <out>/previous-lib <out>/performance/output --previous-version <previous> [--smoke] \
  [--cases a,b]
```

in library mode: it takes the installed libraries and checks that the
previous library has the previous archive's version. A 1.x candidate runs
every v0.7 case on both libraries (`previous_supported` is `TRUE`), each case
and library in one fresh process under `/usr/bin/time` with one warm-up and
three measured runs, followed by a restore check in another fresh process.
Each case runs on the previous library, then on the candidate (until 1.1 all
candidate cases ran first). The parent writes the inputs once as RDS with
their SHA-256 in `plan.csv`; `--cases` (used for the remeasurement) measures
only the named cases, but still prepares all inputs, so seeds and inputs stay
those of the full run.

The reader takes the single values per iteration from
`<release>-<case>-runs.csv` (`current` is the candidate), without the warm-up
(iteration 0): `fit_seconds`, `predict_seconds`, `outer_seconds`,
`schema_seconds`, `encode_seconds`, `decode_seconds`, `rds_bytes`, the
counters `fit_count`, `retained_models` and `outer_fit_count`, and the process
peak once per case and library. The script records phases a case does not
run as 0; the reader drops them as the measuring process decides them from
the case's input: `outer_seconds` only for workflows that are not frozen,
`schema_seconds`, `encode_seconds` and `decode_seconds` only for encoded
cases. The script's own `medians.csv` and `comparison.csv` (with its flat
status `requires regression review`) stay in `performance/output` and are
not read.

Historical quirks, the same for both libraries and therefore kept:

- there is no `gc()` heap;
- the script refuses measurements outside Linux x86_64, so there the starter
  passes `--smoke`. The cases and sizes are the same; only the script's own
  label changes.

There is no smaller size: under `--quick` `performance.R` runs in full, and
only the starter's summary drops the flags. A failure stops the script at
that case; the summary names it, and the part has to be repeated as a
partial run.

On a Mac (Apple M5 Pro, 1.0.0 against itself) part performance takes about
13 minutes, with or without `--quick`. Against itself, single
workflow fits and outer resampling of 0.04-0.3 s could pass the 1.10 flag
while the candidate block still ran first; counters, RDS sizes and process
peaks match.

### Parts shared and v09

`run-benchmarks-v09.sh` runs both parts, each case and library in one fresh
single-threaded process under `/usr/bin/time` (`-l` on macOS, `-v` on Linux),
previous before candidate per case. The starter calls it once per part from
the repository root, with its own `Rscript` first on `PATH`:

```sh
BENCH_QUICK=0|1 sh tools/run-benchmarks-v09.sh <out>/candidate-lib <out>/previous-lib <deps-lib> \
  <out>/<part>/output shared|v09
```

The runner starts every process as `Rscript --vanilla` with
`R_LIBS=<lib>:<deps-lib>`, the same setup as the starter's probe, so no user
or site profile can put another library first. It writes
`<part>-<library>-<case>.rds`, `.time` and `.log` per case into the output
directory and one `done` or `FAILED` line per process into the part's
`part.log`. A failed case does not stop the others; the runner then exits
with status 1 and the summary names the case. `BENCH_QUICK=1` (set by
`--quick`) makes one measured run (`BENCH_REPS=1`) and skips the tuned cases:
the six Grid/Bayes cases of part shared and `tuned-ensemble-full` of part v09.
`BENCH_CASES=a,b` (set by the remeasurement) runs only the named cases, such
as `binary-grid` or `ovo-holdout-full`, in the runner's order. A first pass
sets it empty, whatever the calling shell exported.

The readers take the single values per run from each RDS and the process
peak from the `.time` file (bytes on macOS, kilobytes in GNU time) once per
case and library, with an empty `run`. Each RDS records the vennabers version
and the directory it was loaded from. Unless they are the archive's version
from `run.csv` and `<release>-lib/vennabers` (the last two parts of the path,
so a moved output still reads), the reader skips that case and release like
an unreadable output, and the part fails.
`summarize-benchmarks-v09.R` is not used. The measurement scripts are those
of v0.9; they changed only in what they record. Each process
generates its data itself, from fixed seeds and only with `stats` and
`rsample` from the same `<deps-lib>`, without vennabers code, so the data are
the same for both libraries; there is no input RDS with a checksum.
The starter clears `BENCH_REPS` and `BENCH_ROWS` from its environment, so a
run at measurement size always uses the scripts' defaults.

On a Mac (Apple M5 Pro, 1.0.0 against itself) the smoke run of both parts
takes about 3 minutes and part v09 at measurement size about 7 minutes.
Against itself, single fit times of about 0.2 s can pass the 1.10 flag;
counters, heaps and RDS sizes match and process peaks stay within 1 %.

### Part shared

`benchmark-shared-v09.R` runs the v0.8 cases: IVAP with 1e5
calibration and 1e5 new rows, and the binary, pairwise, OvO, OvR and
regression workflows with fixed models plus Grid and Bayes tuning for binary,
pairwise and regression (12 cases). Metrics: `fit_seconds`,
`predict_seconds`, `outer_seconds` (not for IVAP), `rds_bytes` (the script's
`bytes`), the counters `base_fits` and `retained` (not for IVAP) and the
process peak. There is no heap. On a Mac the part takes about 66 minutes for
both libraries at measurement size, most of it in the six tuned cases.

### Part v09

`benchmark-v09.R` runs the v0.9 postprocessing cases: binary,
pairwise, OvO and regression, each with holdout or ensemble postprocessing
and a matched or full prediction model, plus `tuned-ensemble-full` (17
cases). Metrics: `fit_seconds`, `predict_seconds`, `outer_seconds`, the
`gc()` heap per phase converted from MiB (`fit_heap_bytes`,
`predict_heap_bytes`, `outer_heap_bytes`), `rds_bytes`, the counters
`composition_base_fits`, `postprocessor_fits`, `retained_pairs` and, for the
tuned case only, `tuning_observed_base_fits`, and the process peak.

Single cases can be rerun directly through the measurement script, with
`R_LIBS=<out>/<library>-lib:<deps-lib>` and `/usr/bin/time` as in the
script's header.

### Linux reference run

The reference run happens on the maintainer's machine: Ubuntu 24.04 under
WSL2, x86_64, 24 cores, 30 GB RAM. Build both source packages there without
vignettes or manual (the previous one from `git archive v1.1.0`), run
`tools/test-performance-comparison.R`, then a smoke run with `--quick`, then
one run of all parts at measurement size, as above. Its headline must read
`Reference run – maintainer's machine (WSL2)`; any other headline makes it a
rehearsal. Leave the machine otherwise idle while it runs: the Windows host
underneath shares its CPU. Copy `summary.md` unchanged to
`.scratch/<version>/` and record the host (CPU, cores, RAM, kernel and WSL
version), R version and both archive hashes in the release log.

The `performance-comparison` workflow is the fallback when the
maintainer's machine is unavailable, on GitHub-hosted `ubuntu-24.04` runners
(Linux x86_64). A complete run of all parts at measurement size is then a
valid reference run, headed `Reference run – GitHub runner (fallback)`; the
release log records that the fallback was used and why. Like the archive
comparison, it is started by hand on the candidate ref and must also exist on
`main` to be offered:

```sh
gh workflow run performance-comparison.yaml --ref v1.2.0 [-f previous_ref=v1.1.0] [-f quick=true]
```

`previous` (a CRAN version or tarball URL, default `1.1.0`) and `previous_ref`
behave as in the archive comparison. A first job checks the helpers
(`tools/test-performance-comparison.R`) and builds both source packages once,
without vignettes or manual; every part measures these two archives. Then
one job per part (`new`, `performance`, `shared`, `v09`) installs GNU time and
the package's Suggests as `<deps-lib>` and runs the starter with
`--parts <part>`, both libraries in the same job, each case previous before
candidate, flagged cases remeasured once. Each job may take the hosted
runner limit of 6 hours. It uploads `part-<part>` without input and model RDS
files or the installed libraries, plus `runner.md` with the runner image.
A last job joins the parts with `--combine` and uploads
`performance-comparison`: the combined run under `summary/` and `run.md`
(dispatched commit, previous release, run URL, SHA-256 of both archives
built on CI, runner image per part). It also runs when a part failed, and then
summarizes only the parts that produced a summary and names the others as
missing, so the headline is no reference run. It fails, still uploading both
files, when work failed or is missing. Copy `summary/summary.md` unchanged to
`.scratch/<version>/`; `run.md` carries the run data for the release log.

`quick=true` makes a smoke run of the whole workflow. Rerunning only failed
jobs reruns the combining job as well; every upload overwrites its artifact.
