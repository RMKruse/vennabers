"""Review scikit-learn releases as the procedure reference of direct Sigmoid outputs.

Minor checkpoint, tools/RELEASE.md. Not part of the package build or tests, and
it never writes the fixtures. Run once per release, the pin 1.7.2 first, with
NumPy and SciPy held at the versions in sigmoid-environment.json:

    uv run --no-project --python 3.12 --with scikit-learn==<version> \
      --with numpy==2.5.3 --with scipy==1.18.1 \
      python -I tools/sigmoid-reference-review.py <out>

Every run feeds the stored inputs of tests/testthat/extdata/sigmoid-*.csv to
  direct           the procedure reference, `_SigmoidCalibration` on the stored scores
  direct_logit     the same on the logits of stored probabilities, clipped to
                   [eps, 1 - eps] as CalibratedClassifierCV does from 1.10.0 on;
                   the reference of sigmoid_input = "probability_logit"
  public_proba     CalibratedClassifierCV around a classifier with predict_proba only
  public_decision  the same around a classifier with decision_function only
  public_both      the same around a classifier with both, like LogisticRegression
                   (stored GLM links only)
and compares `direct` and `direct_logit` with their stored fixtures, all paths
with the pinned run in <out>, and the public paths with the direct ones of the
same run. Differences of the public paths describe scikit-learn's composition,
not the procedure reference.
"""
import csv
import json
import sys
from pathlib import Path

import numpy as np
import scipy
import sklearn
from scipy.special import expit, logit
from sklearn.base import BaseEstimator, ClassifierMixin
from sklearn.calibration import CalibratedClassifierCV, _SigmoidCalibration
from sklearn.frozen import FrozenEstimator

PIN = "1.7.2"
FIXTURES = Path(__file__).resolve().parents[1] / "tests" / "testthat" / "extdata"


class _Stored(ClassifierMixin, BaseEstimator):
    """Fitted classifier that returns its only feature, the stored score."""

    def fit(self, X, y):
        self.classes_ = np.array([0, 1])
        self.n_features_in_ = 1
        return self

    def predict(self, X):
        raise NotImplementedError  # Required by the interface, never used here.


class StoredProbability(_Stored):
    def predict_proba(self, X):
        p = np.asarray(X)[:, 0]
        return np.column_stack([1 - p, p])


class StoredDecision(_Stored):
    def decision_function(self, X):
        return np.asarray(X)[:, 0]


class StoredLink(StoredDecision):
    def predict_proba(self, X):
        p = expit(np.asarray(X)[:, 0])
        return np.column_stack([1 - p, p])


def stored_cases():
    """Yield (input, case, P scores, P labels, scores to predict, stored outputs)."""
    with (FIXTURES / "sigmoid-reference.csv").open() as f:
        rows = list(csv.DictReader(f))
    for key in dict.fromkeys((r["input"], r["case"]) for r in rows):
        case = [r for r in rows if (r["input"], r["case"]) == key]
        p = [r for r in case if r["role"] == "P"]
        yield (*key, np.array([float(r["score"]) for r in p]), np.array([int(r["truth"]) for r in p]),
               np.array([float(r["score"]) for r in case]), np.array([float(r["probability"]) for r in case]))
    # Stored inputs without stored outputs: the line search stops at the optimum.
    with (FIXTURES / "sigmoid-line-search.csv").open() as f:
        rows = list(csv.DictReader(f))
    x = np.array([float(r["score"]) for r in rows])
    yield "probability", "line_search", x, np.array([int(r["truth"]) for r in rows]), x, None


def stored_logit_outputs():
    """Stored `probability_logit` outputs by case, for the scores stored_cases() predicts."""
    with (FIXTURES / "probability-logit-reference.csv").open() as f:
        rows = list(csv.DictReader(f))
    # line_search has no stored prediction scores of its own: only its P rows are compared.
    return {case: np.array([float(r["probability"]) for r in rows if r["case"] == case
                            and (case != "line_search" or r["role"] == "P")])
            for case in dict.fromkeys(r["case"] for r in rows)}


def outputs(input_type, x, y, new):
    result = {"direct": _SigmoidCalibration().fit(x, y).predict(new)}
    rows = np.arange(len(y))
    wrapped = {"public_decision": StoredDecision}
    if input_type == "probability":
        wrapped["public_proba"] = StoredProbability
        eps = np.finfo(float).eps
        x_logit, new_logit = (logit(np.clip(p, eps, 1 - eps)) for p in (x, new))
        result["direct_logit"] = _SigmoidCalibration().fit(x_logit, y).predict(new_logit)
    else:
        wrapped["public_both"] = StoredLink
    for path, classifier in wrapped.items():
        frozen = FrozenEstimator(classifier().fit(x[:, None], y))
        # Stored scores do not depend on folds: one split hands all of P, in
        # order, to the single calibrator.
        model = CalibratedClassifierCV(frozen, method="sigmoid", cv=[(rows, rows)]).fit(x[:, None], y)
        assert len(model.calibrated_classifiers_) == 1
        result[path] = model.predict_proba(new[:, None])[:, 1]
    return result


def differences(a, b):
    """Absolute differences; a value that is not finite counts as infinitely far."""
    a, b = np.asarray(a), np.asarray(b)
    return np.where(np.isfinite(a) & np.isfinite(b), np.abs(a - b), np.inf)


def main(out):
    out.mkdir(parents=True, exist_ok=True)
    version = sklearn.__version__
    environment = json.loads((FIXTURES / "sigmoid-environment.json").read_text())
    assert environment["sklearn"] == PIN
    assert (np.__version__, scipy.__version__) == (environment["numpy"], environment["scipy"]), \
        "Hold NumPy and SciPy at the fixture versions."
    values, from_fixture, from_direct = [], {"direct": 0.0, "direct_logit": 0.0}, {}
    stored_logit = stored_logit_outputs()
    for input_type, case, x, y, new, stored in stored_cases():
        result = outputs(input_type, x, y, new)
        for path, probability in result.items():
            values += [[input_type, case, path, i, float(p).hex()] for i, p in enumerate(probability)]
            fixture = {"direct": stored, "direct_logit": stored_logit.get(case)}.get(path)
            if fixture is not None:
                from_fixture[path] = max(from_fixture[path], float(np.max(differences(probability, fixture))))
            if path.startswith("public"):
                for direct in {"direct", "direct_logit"} & result.keys():
                    from_direct.setdefault((path, direct), []).extend(differences(probability, result[direct]))
    with (out / f"values-{version}.csv").open("w") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(["input", "case", "path", "row", "probability"])
        writer.writerows(values)

    with (out / f"values-{PIN}.csv").open() as f:  # Missing: run the pin first.
        pinned = list(csv.DictReader(f))
    assert [[r["input"], r["case"], r["path"], int(r["row"])] for r in pinned] == [v[:4] for v in values]
    groups = {}
    for old, new in zip(pinned, values):
        difference = float(differences(float.fromhex(old["probability"]), float.fromhex(new[4])))
        groups.setdefault((new[2], new[0], new[1]), []).append((old["probability"] != new[4], difference))
    with (out / f"summary-{version}.csv").open("w") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(["sklearn", "path", "input", "case", "rows", "not_bitwise", "max_abs_difference"])
        for key, rows in sorted(groups.items()):
            writer.writerow([version, *key, len(rows), sum(r[0] for r in rows), max(r[1] for r in rows)])

    print(f"scikit-learn {version}, NumPy {np.__version__}, SciPy {scipy.__version__}, "
          f"Python {sys.version.split()[0]}")
    for path, difference in from_fixture.items():
        print(f"  {path} against the stored fixture: max {difference:.3g}")
    for path in ("direct", "direct_logit", "public_decision", "public_proba", "public_both"):
        rows = [r for key, group in groups.items() if key[0] == path for r in group]
        print(f"  {path} against {PIN}: {sum(r[0] for r in rows)} of {len(rows)} not bitwise equal, "
              f"max {max(r[1] for r in rows):.3g}")
    for (path, direct), difference in sorted(from_direct.items()):
        print(f"  {path} against {direct} of this run: max {max(difference):.3g}")
    tolerance = environment["absolute_tolerance"]
    from_pin = max(r[1] for key, group in groups.items() if key[0] in from_fixture for r in group)
    if max(*from_fixture.values(), from_pin) > tolerance:
        sys.exit(f"Direct Sigmoid outputs differ by more than {tolerance:g}: "
                 + ("the pinned run misses its own fixture, so check the environment." if version == PIN
                    else "D entry and 2.0 candidate."))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: sigmoid-reference-review.py <out>")
    main(Path(sys.argv[1]))
