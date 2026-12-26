"""Regenerate the randomized IVAP fixtures with Python venn-abers==1.5.4.

Writes randomized-calibration.csv, randomized-predictions.csv and
randomized-environment.json, read by tests/testthat/test-randomized-parity.R.
The original 2026-09-06 script was never committed. This one was rebuilt on
2026-12-23 from the stored files: run with NumPy 2.4.6 (the version named in
the CSV header line), it reproduces both CSVs byte for byte. Ordinary R tests
do not run it. See tests/testthat/extdata/cross-reference.md.
"""
import csv
import hashlib
import importlib.metadata as metadata
import inspect
import json
import os
from pathlib import Path
import platform
import sys
import warnings

import numpy as np
from venn_abers import VennAbers

SEED = 20260906
COMMIT = "0e7b4bc575ce230134576ba1c76688d46bf99ac7"
MODULE_SHA256 = "ea7816e8832eef3f0fa129d2bb80dffae4efcb785f37f083fc087136edb720a5"
SDIST_SHA256 = "a6bf5383e618ce42d0ecb2335bba0d6b104ecbe979041f10019b57572364bc69"
# REFERENCE_REVIEW=1 runs another venn-abers release on the same inputs into the
# directory given as argument (tools/RELEASE.md, minor checkpoint). Its records
# still name the pin; only the installed versions differ.
REVIEW = os.environ.get("REFERENCE_REVIEW") == "1"
assert not REVIEW or len(sys.argv) > 1, "A review run needs an output directory."
if not REVIEW:
    assert metadata.version("venn-abers") == "1.5.4"
    assert hashlib.sha256(Path(inspect.getfile(VennAbers)).read_bytes()).hexdigest() == MODULE_SHA256


def two_columns(probability):
    p = np.asarray(probability, dtype=float)
    return np.column_stack((1 - p, p))


# Every draw below comes from one generator, in this order; changing any call
# changes every later case. Calibration sizes run from 1 to 200 over the cases.
rng = np.random.default_rng(SEED)
sizes = np.linspace(1, 200, 100).round().astype(int)
calibration, prediction = [], []
for case, n in enumerate(sizes):
    n = int(n)
    if case % 2 == 0 and n > 1:
        # Tied scores: draw n from a small pool of distinct values.
        p = rng.choice(rng.uniform(.01, .99, min(7, max(1, n // 3))), n)
    else:
        p = rng.uniform(.01, .99, n)
    if case % 10 == 0:
        y = np.ones(n, dtype=int)
    elif case % 10 == 9:
        y = np.zeros(n, dtype=int)
    else:
        # Both classes, at shuffled positions.
        y = rng.integers(0, 2, n)
        y[:2] = [0, 1]
        y = rng.permutation(y)
    # Both boundaries, the extreme calibration scores, points outside their
    # range, and 19 uniform draws, in shuffled order.
    new = rng.permutation(np.r_[0., 1., p.min() / 2, (p.max() + 1) / 2,
                                p.min(), p.max(), rng.random(19)])
    with warnings.catch_warnings():
        # The pinned IVAP implementation emits this warning on valid inputs;
        # every stored result is checked for finite values below.
        warnings.filterwarnings("ignore", message="All-NaN slice encountered", category=RuntimeWarning)
        model = VennAbers().fit(two_columns(p), y)
        probability, bounds = model.predict_proba(two_columns(new))
    assert np.isfinite(probability).all() and np.isfinite(bounds).all()
    calibration.extend((case + 1, row, float(a), int(b))
                       for row, (a, b) in enumerate(zip(p, y), 1))
    prediction.extend((case + 1, row, float(a), float(lo), float(hi), float(q))
                      for row, (a, (lo, hi), q) in enumerate(zip(new, bounds, probability[:, 1]), 1))

# Optional argument: write to another directory (for example, to verify a rerun).
output = (Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else
          Path(__file__).resolve().parents[1] / "tests" / "testthat" / "extdata")
comment = f"# Python venn-abers {metadata.version('venn-abers')}, NumPy {np.__version__}, seed {SEED}"
for filename, header, rows in [
    ("randomized-calibration.csv", ["case_id", "row_id", "probability", "truth"], calibration),
    ("randomized-predictions.csv", ["case_id", "row_id", "probability", "lower", "upper",
                                    "regularized_probability"], prediction),
]:
    with (output / filename).open("w", newline="") as stream:
        stream.write(comment + "\n")
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)

report = {
    "seed": SEED, "commit": COMMIT, "module_sha256": MODULE_SHA256,
    "release_sdist_sha256": SDIST_SHA256,
    "python": platform.python_version(), "platform": platform.platform(),
    "versions": {p: metadata.version(p) for p in
                 ["venn-abers", "numpy", "scipy", "pandas", "scikit-learn"]},
    "settings": {"classification": True, "precision": None},
    "reference": "VennAbers().fit(p_cal, y_cal).predict_proba(p_test): p0_p1 as lower and upper, p_prime[:, 1] as regularized_probability",
    "cases": len(sizes), "calibration_sizes": [int(sizes.min()), int(sizes.max())],
    "new_observations": 25,
    "generator": "tools/generate-randomized-fixtures.py",
    "fixture_sha256": {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                       for p in sorted(output.glob("randomized-*.csv"))},
}
(output / "randomized-environment.json").write_text(json.dumps(report, indent=2) + "\n")
print(f"Generated {len(sizes)} cases, {len(calibration)} calibration and {len(prediction)} prediction rows.")
