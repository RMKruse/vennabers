"""Checks of how the counter-comparisons compare and count values and enforce module pins.

Needs the Python environment of the counter-comparisons;
counter-comparison.sh runs it before the comparisons:

    python -I tools/test_counter_comparison_common.py
"""
import sys
from pathlib import Path

import numpy as np

sys.dont_write_bytecode = True  # keep tools/ free of __pycache__
sys.path.append(str(Path(__file__).resolve().parent))
from venn_abers import venn_abers as rva  # noqa: E402
from counter_comparison_common import (REFERENCE_MODULE_SHA256, TOL, compare, counts, module_hashes, num,  # noqa: E402
                                       package_totals, sha256)

NAN, INF = float("nan"), float("inf")


def check(actual, expected, unequal, error, over):
    """One pair of values, in both directions."""
    for a, b in [(actual, expected), (expected, actual)]:
        got = counts(*compare([a], [b]))
        assert got == dict(n=1, n_unequal=unequal, max_abs=error, n_over_tol=over), (a, b, got)


# Equal bit patterns, a one-bit difference, and one on either side of the tolerance.
check(0.1, 0.1, 0, 0.0, 0)
check(-0.0, -0.0, 0, 0.0, 0)
check(1.0, np.nextafter(1.0, 2.0), 1, 2.0**-52, 0)
check(0.0, 5e-324, 1, 5e-324, 0)
check(0.0, TOL, 1, TOL, 0)
check(0.0, 2 * TOL, 1, 2 * TOL, 1)

# Opposite signed zeros: one bitwise difference, no error, no tolerance failure.
check(0.0, -0.0, 1, 0.0, 0)
# The sign survives the CSV files written by R.
assert [np.signbit(num(x)) for x in ["0x0p+0", "-0x0p+0"]] == [False, True]
check(num("0x0p+0"), num("-0x0p+0"), 1, 0.0, 0)

# Missing and non-finite values: all NaN are one value, whatever their payload.
payload = np.array([0x7FF80000000007A2], dtype=np.uint64).view(np.float64)[0]
assert np.isnan(num(""))
check(num(""), NAN, 0, 0.0, 0)
check(NAN, payload, 0, 0.0, 0)
check(NAN, 0.0, 1, INF, 1)
check(NAN, INF, 1, INF, 1)
check(INF, INF, 0, 0.0, 0)
check(INF, -INF, 1, INF, 1)
check(INF, 1.0, 1, INF, 1)

# Integer class decisions compare like the doubles read from the CSV files.
assert counts(*compare(np.array([0, 1, 1]), [0.0, 1.0, 0.0])) == dict(n=3, n_unequal=1, max_abs=1.0, n_over_tol=1)
assert counts(*compare([], [])) == dict(n=0, n_unequal=0, max_abs=0.0, n_over_tol=0)

# The console totals are those of the summary rows, each count on its own.
rows = [dict(package="a", **counts(*compare([0.0, 0.5, 1.0], [-0.0, 0.5, np.nextafter(1.0, 0.0)]))),
        dict(package="a", **counts(*compare([-0.0, 0.25], [0.0, 0.5]))),
        dict(package="b", **counts(*compare([0.5], [0.5])))]
assert [(r["n"], r["n_unequal"], r["max_abs"], r["n_over_tol"]) for r in rows] == [
    (3, 2, 2.0**-53, 0), (2, 2, 0.25, 1), (1, 0, 0.0, 0)]
assert package_totals(rows, "a") == (
    "a: 2 comparisons, largest difference 0.25, 1 values over 1e-10, 4 not bitwise equal")
assert package_totals(rows, "b") == (
    "b: 1 comparisons, largest difference 0, 0 values over 1e-10, 0 not bitwise equal")

# A module that is not the pinned one stops the comparison, the main reference included.
own = sha256(__file__)
modules = {"venn_abers/venn_abers.py": rva.__file__, "own.py": __file__}
assert module_hashes(modules, {"own.py": own}) == {
    "venn_abers/venn_abers.py": REFERENCE_MODULE_SHA256, "own.py": own}
for paths, pinned, name in [(modules, {"own.py": "0" * 64}, "own.py"),
                            ({**modules, "venn_abers/venn_abers.py": __file__}, {}, "venn_abers/venn_abers.py")]:
    try:
        module_hashes(paths, pinned)
    except SystemExit as stop:
        assert str(stop).startswith(f"{name} is not the module pinned in inst/PARITY.md"), stop
    else:
        raise AssertionError(f"{name} passed with another hash")

print("Counter-comparison value and pin checks passed.")
