"""Shared part of the Python counter-comparisons (counter-comparison-mapie-ce.py,
counter-comparison-fast-ivap.py): arguments and output directory, the pinned
main reference, the tolerance and how values are compared, reading the inputs of
counter-comparison-inputs.R and writing the summaries.
test_counter_comparison_common.py checks the comparison. The scripts run with python -I, which leaves their
directory off sys.path; each appends it before importing this module.
"""
import argparse
import csv
import hashlib
import json
import platform
import sys
import warnings
from collections import defaultdict
from importlib.metadata import version
from pathlib import Path

import numpy as np

# Module hash of the main reference as pinned in inst/PARITY.md; the control
# only proves the setup if it runs exactly that code.
REFERENCE_MODULE_SHA256 = "ea7816e8832eef3f0fa129d2bb80dffae4efcb785f37f083fc087136edb720a5"
REF = f"venn-abers {version('venn-abers')}"
TOL = 1e-10

# Set by start(): the inputs and the output directory.
DATA = None
OUT = None


def start(doc, configure=None):
    """Parse <data> <out> (and what `configure` adds), create <out>, silence warnings."""
    global DATA, OUT
    parser = argparse.ArgumentParser(description=doc.splitlines()[0])
    parser.add_argument("data", type=Path, help="directory written by counter-comparison-inputs.R")
    parser.add_argument("out", type=Path, help="directory for the summaries")
    if configure is not None:
        configure(parser)
    options = parser.parse_args()
    DATA = options.data
    OUT = options.out
    OUT.mkdir(parents=True, exist_ok=True)
    warnings.filterwarnings("ignore")
    return options


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def module_hashes(modules, pinned):
    """SHA-256 of each module; stops unless the main reference and every module in `pinned` have the pinned hash."""
    hashes = {name: sha256(path) for name, path in modules.items()}
    for name, expected in {"venn_abers/venn_abers.py": REFERENCE_MODULE_SHA256, **pinned}.items():
        if hashes[name] != expected:
            sys.exit(f"{name} is not the module pinned in inst/PARITY.md; "
                     "install tools/counter-comparison-requirements.txt.")
    return hashes


def num(value):
    return float("nan") if value == "" else float.fromhex(value) if value.startswith(("0x", "-0x")) else float(value)


def read(name):
    with open(DATA / name) as handle:
        return list(csv.DictReader(handle))


def compare(actual, expected):
    """Absolute error and bitwise inequality of two arrays, elementwise as binary64.

    The two are separate statements. Bitwise compares the binary64
    representations, so 0 and -0 differ although their absolute error is 0.
    Missing values are NaN here (the inputs write them as empty fields), and all
    NaN count as the same value whatever their payload: two NaN are bitwise
    equal with error 0, NaN against a number differs with infinite error.
    Equal infinities have error 0, any other pair with an infinity an infinite
    error, which is over every tolerance.
    """
    actual = np.asarray(actual, dtype=np.float64).ravel()
    expected = np.asarray(expected, dtype=np.float64).ravel()
    assert actual.shape == expected.shape, (actual.shape, expected.shape)
    both_nan = np.isnan(actual) & np.isnan(expected)
    unequal = ~both_nan & (actual.view(np.uint64) != expected.view(np.uint64))
    with np.errstate(invalid="ignore"):
        error = np.where(both_nan | (actual == expected), 0.0, np.abs(actual - expected))
    return np.where(np.isnan(error), np.inf, error), unequal


def counts(error, unequal):
    """The summary columns of compared values: bitwise, absolute error and tolerance."""
    return dict(n=int(error.size), n_unequal=int(unequal.sum()),
                max_abs=float(error.max()) if error.size else 0.0, n_over_tol=int((error > TOL).sum()))


def package_totals(rows, package):
    """The console line of one package: the totals of its summary rows."""
    rows = [r for r in rows if r["package"] == package]
    return (f"{package}: {len(rows)} comparisons, largest difference {max(r['max_abs'] for r in rows):.3g}, "
            f"{sum(r['n_over_tol'] for r in rows)} values over {TOL:g}, "
            f"{sum(r['n_unequal'] for r in rows)} not bitwise equal")


def two(p):
    p = np.asarray(p, dtype=float)
    return np.column_stack((1 - p, p))


def load_sets(calibration, new):
    """Binary calibration sets by key: truth, calibration scores and new scores in row order."""
    cal_rows = defaultdict(list)
    for r in read(calibration):
        cal_rows[r["key"]].append((int(r["row"]), num(r["truth"]), num(r["score"])))
    new_rows = defaultdict(list)
    for r in read(new):
        new_rows[r["key"]].append((int(r["row"]), num(r["score"])))
    sets = {}
    for key in cal_rows:
        c = sorted(cal_rows[key])
        n = sorted(new_rows[key])
        sets[key] = (np.array([t for _, t, _ in c]), np.array([s for _, _, s in c]), np.array([s for _, s in n]))
    return sets


def write_csv(name, rows):
    with open(OUT / name, "w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def write_examples(name, examples):
    """Up to five differing rows per comparison, keyed by its joined tag."""
    with open(OUT / name, "w") as handle:
        json.dump({" / ".join(k): v for k, v in examples.items()}, handle, indent=1)


def write_environment(name, packages, **fields):
    """Python, platform and package versions, then `fields` in their order."""
    with open(OUT / name, "w") as handle:
        json.dump({"python": sys.version, "platform": platform.platform(),
                   "versions": {package: version(package) for package in packages}, **fields}, handle, indent=1)
