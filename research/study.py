"""V0.13 frozen exploratory protocol: association, not clinical prediction.

Separate from evaluate.py, which remains available for legacy comparisons.
Run only on synthetic or authorized data; outputs contain pseudonymous rows.
"""
import argparse
import hashlib
import itertools
from importlib.metadata import version
import json
import platform
import re
import subprocess
from pathlib import Path

import numpy as np
import pandas as pd
import sklearn
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import RobustScaler

from evaluate import read_manifest, features_at, ENV, HR, HRV, LABELS, REQUIRED

PROTOCOL = "caa-v013-2026-12-28"
SEED = 17013
NORMAL_END = {"user_stop", "notification_stop", "session_limit", "monitor_limit"}
PRIMARY = "ble_hr_increment"
BOOTSTRAPS = 10000
COLUMNS = ["participant_id", "session_id", "elapsed_ms", "label", "cardiac_origin", *ENV, *HR, *HRV]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def strict_features(frame, t, item):
    # Strictly earlier than annotation: export order does not establish
    # causality for samples and annotations sharing a millisecond.
    before = frame[frame.elapsed_ms < t]
    f = features_at(before, t - 1, item.heart_source, item.hrv_source, item.cardiac_origin)
    window = before[(before.kind == "sample") & (before.elapsed_ms >= t - 10000)]
    for col in ENV:
        vals = pd.to_numeric(window[col], errors="coerce")
        valid = window[np.isfinite(vals)].copy()
        if col == ENV[0]:
            if "tts_active" not in valid:
                f[col] = np.nan
                continue
            valid = valid[pd.to_numeric(valid.tts_active, errors="coerce") == 0]
        valid = valid.assign(bin=valid.elapsed_ms // 1000).sort_values("elapsed_ms").drop_duplicates("bin", keep="last")
        f[col] = float(pd.to_numeric(valid[col]).median()) if (
            len(valid) >= 7 and t - valid.elapsed_ms.iloc[-1] <= 1500) else np.nan
    if item.cardiac_origin == "ble":
        heart = before[(before.kind == "ble") & (before.elapsed_ms >= t - 10000)].sort_values("elapsed_ms")
        if heart.empty or (heart.elapsed_ms.diff().dropna() > 5000).any():
            f[HR[0]] = f[HRV[0]] = np.nan
    return f


def load_study(manifest_path, include_shadow=False):
    manifest_path = Path(manifest_path).resolve()
    root = manifest_path.parent
    manifest = read_manifest(manifest_path)
    examples, audit, hashes, seen = [], [], {}, set()
    for item in manifest.itertuples(index=False):
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", item.participant_id):
            raise ValueError("Invalid pseudonym; use codes, not names")
        path = (root / item.file).resolve()
        if not path.is_relative_to(root) or path.suffix.lower() != ".csv" or not path.is_file():
            raise ValueError("Manifest files must be CSVs inside the dataset directory")
        if path.stat().st_size > 16 * 1024 * 1024:
            raise ValueError("Session CSV exceeds limit")
        hashes[item.file] = sha256(path)
        frame = pd.read_csv(path, dtype={"session_id": str, "kind": str, "health_source": str,
                                       "ble_rr_ticks": str})
        if frame.empty or not REQUIRED.issubset(frame.columns):
            raise ValueError("Missing session data or columns")
        ids = frame.session_id.unique()
        if len(ids) != 1 or pd.isna(ids[0]) or ids[0] in seen:
            raise ValueError("Missing or repeated session ID")
        sid = ids[0]
        if sid == item.participant_id:
            raise ValueError("Participant ID must not be a session ID")
        seen.add(sid)
        frame.elapsed_ms = pd.to_numeric(frame.elapsed_ms, errors="raise")
        if (not np.isfinite(frame.elapsed_ms).all() or
                not frame.elapsed_ms.between(0, 900000).all() or
                not (frame.elapsed_ms % 1 == 0).all()):
            raise ValueError("Invalid timestamps")
        if frame["mode"].nunique(dropna=False) != 1:
            raise ValueError("Mixed session modes")
        record = {"session_id": sid, "participant_id": item.participant_id,
                  "origin": item.cardiac_origin, "status": "included",
                  "annotations": 0, "accepted": 0, "ambiguous": 0,
                  "uncertain": 0, "warmup": 0, "overlap": 0}
        audit.append(record)
        if frame["mode"].iloc[0] != "observation":
            record["status"] = "excluded_non_observation"
            continue
        if "signal_version" not in frame or not (frame.signal_version == "native-pcm-v1").all():
            record["status"] = "excluded_signal_version"
            continue
        end = frame[frame.kind == "end"]
        if len(end) != 1 or end.event_code.iloc[0] not in NORMAL_END or end.elapsed_ms.iloc[0] != frame.elapsed_ms.max():
            record["status"] = "excluded_incomplete_or_abnormal_end"
            continue
        if not include_shadow and ((frame.kind == "shadow").any() or
                ("shadow_algorithm" in frame and frame.shadow_algorithm.notna().any())):
            record["status"] = "excluded_shadow_observation"
            continue
        if "tts_active" not in frame:
            record["status"] = "excluded_missing_tts_flag"
            continue
        labels = frame[frame.kind == "annotation"].sort_values("elapsed_ms")
        record["annotations"] = len(labels)
        last = -60000
        for t, group in labels.groupby("elapsed_ms", sort=True):
            if len(group) != 1:
                record["ambiguous"] += len(group)
                continue
            code = group.event_code.iloc[0]
            if code not in LABELS:
                record["uncertain"] += 1
                continue
            if t < 60001:
                record["warmup"] += 1
                continue
            if t - last < 60000:
                record["overlap"] += 1
                continue
            f = strict_features(frame, int(t), item)
            examples.append({"participant_id": item.participant_id, "session_id": sid,
                             "elapsed_ms": int(t), "label": LABELS[code],
                             "cardiac_origin": item.cardiac_origin, **f})
            record["accepted"] += 1
            last = t
    return pd.DataFrame(examples, columns=COLUMNS), pd.DataFrame(audit), hashes


def model_for(name):
    if name == "logistic":
        return make_pipeline(RobustScaler(), LogisticRegression(
            class_weight="balanced", max_iter=1000, random_state=SEED))
    if name == "forest":
        return RandomForestClassifier(n_estimators=200, max_depth=4,
            min_samples_leaf=5, class_weight="balanced", random_state=SEED, n_jobs=1)
    raise ValueError("Unknown algorithm")


def paired_summary(differences, draws=BOOTSTRAPS):
    """Participant-cluster bootstrap on fixed out-of-fold paired metrics.

    Does not refit models; conditional interval, not external-validation
    uncertainty. Sign-flip p is exploratory and assumes exchangeable signs.
    """
    x = np.asarray(differences, dtype=float)
    if len(x) < 5 or not np.isfinite(x).all():
        return None
    rng = np.random.default_rng(SEED)
    values = x[rng.integers(0, len(x), size=(draws, len(x)))].mean(axis=1)
    observed = float(x.mean())
    if len(x) <= 16:
        count = sum(abs(np.dot(signs, x) / len(x)) >= abs(observed) - 1e-12
                    for signs in itertools.product((-1, 1), repeat=len(x)))
        p = count / (2 ** len(x))
        method = "exact_sign_flip"
    else:
        null = (rng.choice([-1, 1], size=(draws, len(x))) * x).mean(axis=1)
        p = (1 + int((np.abs(null) >= abs(observed) - 1e-12).sum())) / (draws + 1)
        method = "monte_carlo_sign_flip"
    return {"delta_macro_ba": observed, "conditional_ci95": np.quantile(values, [.025, .975]).tolist(),
            "exploratory_p_two_sided": float(p), "method": method, "participants": len(x)}


def evaluate_comparison(data, name, feature_sets, primary=False):
    cols = list(dict.fromkeys(c for fs in feature_sets.values() for c in fs))
    rows = data.copy()
    rows[cols] = rows[cols].apply(pd.to_numeric, errors="coerce")
    rows = rows.loc[np.isfinite(rows[cols].to_numpy(dtype=float)).all(axis=1)].copy()
    groups = sorted(rows.participant_id.unique())
    both = [g for g in groups if rows[rows.participant_id == g].label.nunique() == 2]
    minimum_groups = 10 if primary else 5
    minimum_rows = 60 if primary else 30
    result = {"status": "insufficient_data", "eligible_rows": len(data),
              "complete_rows": len(rows), "participants": len(groups),
              "participants_with_both_labels": len(both),
              "coverage": float(len(rows) / len(data)) if len(data) else None,
              "minimum_groups_with_both_labels": minimum_groups, "minimum_rows": minimum_rows}
    if len(both) < minimum_groups or len(rows) < minimum_rows:
        return result, [], []
    predictions = []
    for held in groups:
        train = rows[rows.participant_id != held]
        test = rows[rows.participant_id == held]
        if train.label.nunique() != 2:
            raise ValueError("Invalid fold: training requires both labels")
        for model_name, fs in feature_sets.items():
            algo = "forest" if model_name.endswith("_forest") else "logistic"
            model = model_for(algo)
            model.fit(train[fs], train.label)
            for (_, row), prob in zip(test.iterrows(), model.predict_proba(test[fs])[:, 1]):
                predictions.append(dict(comparison=name, model=model_name,
                    participant_id=held, session_id=row.session_id, elapsed_ms=int(row.elapsed_ms),
                    label=int(row.label), probability=float(prob), prediction=int(prob >= .5)))
    pred = pd.DataFrame(predictions)
    subject_metrics, metrics = [], {}
    for model_name, p in pred.groupby("model"):
        for g, s in p.groupby("participant_id"):
            positive, negative = s[s.label == 1], s[s.label == 0]
            tpr = float(positive.prediction.mean()) if len(positive) else None
            fpr = float(negative.prediction.mean()) if len(negative) else None
            subject_metrics.append(dict(comparison=name, model=model_name, participant_id=g,
                positives=len(positive), negatives=len(negative), sensitivity=tpr,
                false_positive_rate=fpr, balanced_accuracy=(tpr + 1 - fpr) / 2
                if tpr is not None and fpr is not None else None))
        selected = [s for s in subject_metrics if s["model"] == model_name and s["balanced_accuracy"] is not None]
        metrics[model_name] = {
            "macro_ba": float(np.mean([s["balanced_accuracy"] for s in selected])),
            "macro_sensitivity": float(np.mean([s["sensitivity"] for s in selected])),
            "macro_false_positive_rate": float(np.mean([s["false_positive_rate"] for s in selected])),
            "pooled_auc": float(roc_auc_score(p.label, p.probability)),
            "false_positives": int(((p.label == 0) & (p.prediction == 1)).sum()),
            "annotated_negatives": int((p.label == 0).sum()),
        }
    result.update(status="exploratory", models=metrics)
    if "environment" in feature_sets and "fusion" in feature_sets:
        wide = pd.DataFrame(subject_metrics).pivot(index="participant_id", columns="model", values="balanced_accuracy")
        paired = (wide.fusion - wide.environment).dropna()
        # One predeclared primary p-value; secondary intervals descriptive.
        effect = paired_summary(paired.values)
        if not primary and effect:
            effect.pop("exploratory_p_two_sided", None)
            effect.pop("method", None)
        result["paired_fusion_minus_environment"] = effect
    return result, predictions, subject_metrics


def comparisons(data):
    ble = data[data.cardiac_origin == "ble"]
    hc = data[data.cardiac_origin == "health_connect"]
    yield PRIMARY, ble, {"environment": ENV, "heart_rate": HR, "fusion": ENV + HR}, True
    yield "environment_ablation", data, {"noise": ENV[:1], "motion": ENV[1:], "environment": ENV}, False
    yield "ble_hr_rmssd", ble, {"environment": ENV, "cardiac": HR + HRV, "fusion": ENV + HR + HRV}, False
    yield "ble_algorithm_sensitivity", ble, {"environment": ENV, "fusion": ENV + HR,
        "fusion_forest": ENV + HR}, False
    yield "hc_hr", hc, {"environment": ENV, "heart_rate": HR, "fusion": ENV + HR}, False
    yield "hc_hr_rmssd", hc, {"environment": ENV, "cardiac": HR + HRV, "fusion": ENV + HR + HRV}, False


def run(manifest, output, synthetic=False, include_shadow=False):
    manifest = Path(manifest)
    declared = read_manifest(manifest)
    fixture_ids = declared.participant_id.str.startswith("SYN-")
    if (fixture_ids.any() and not fixture_ids.all()) or (
            not synthetic and (fixture_ids.any() or (manifest.parent / "SYNTHETIC.txt").exists())):
        raise ValueError("Synthetic data must be marked synthetic and never mixed with research data")
    data, audit, hashes = load_study(manifest, include_shadow)
    output = Path(output)
    output.mkdir(parents=True, exist_ok=False)
    report = {"protocol": PROTOCOL, "data_kind": "synthetic" if synthetic else "operator_declared_research",
        "status": "exploratory_only", "target": "observer annotation, not clinical ground truth",
        "primary": PRIMARY, "shadow_included_sensitivity_only": include_shadow,
        "comparisons": {}, "annotations": len(data)}
    predictions, subjects = [], []
    for name, subset, sets, primary in comparisons(data):
        result, p, s = evaluate_comparison(subset, name, sets, primary)
        if include_shadow and primary and result.get("paired_fusion_minus_environment"):
            result["paired_fusion_minus_environment"].pop("exploratory_p_two_sided", None)
            result["paired_fusion_minus_environment"].pop("method", None)
        report["comparisons"][name] = result
        predictions.extend(p)
        subjects.extend(s)
    data.to_csv(output / "features.csv", index=False)
    audit.to_csv(output / "audit.csv", index=False)
    pd.DataFrame(predictions, columns=["comparison", "model", "participant_id", "session_id",
        "elapsed_ms", "label", "probability", "prediction"]).to_csv(output / "predictions.csv", index=False)
    pd.DataFrame(subjects, columns=["comparison", "model", "participant_id", "positives", "negatives",
        "sensitivity", "false_positive_rate", "balanced_accuracy"]).to_csv(output / "participant_metrics.csv", index=False)
    try:
        commit = subprocess.check_output(["git", "-C", str(Path(__file__).parent), "rev-parse", "HEAD"],
                                         text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.CalledProcessError):
        commit = None
    provenance = {"protocol": PROTOCOL, "seed": SEED, "bootstrap_draws": BOOTSTRAPS,
                  "commit": commit, "python": platform.python_version(),
                  "numpy": np.__version__, "pandas": pd.__version__, "sklearn": sklearn.__version__,
                  "matplotlib": version("matplotlib"),
                  "manifest_sha256": sha256(Path(manifest)), "session_sha256": hashes,
                  "source_sha256": {p.name: sha256(p) for p in (Path(__file__), Path(__file__).with_name("evaluate.py"))}}
    (output / "provenance.json").write_text(json.dumps(provenance, indent=2), encoding="utf-8")
    (output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf-8")
    primary = report["comparisons"][PRIMARY]
    lines = ["# CAA-PoC V0.13 — exploratory report", "",
             "SYNTHETIC DATA — software test only." if synthetic else "Operator-declared research data.",
             "Observer annotation association, not prediction or clinical ground truth.",
             "Primary: BLE HR + environment vs environment, fixed logistic, same complete cases.",
             f"Primary status: {primary['status']}; complete rows: {primary['complete_rows']}; "
             f"participants with both labels: {primary['participants_with_both_labels']}."]
    effect = primary.get("paired_fusion_minus_environment")
    if include_shadow:
        lines.append("SENSITIVITY ANALYSIS including shadow observations; not the primary protocol.")
    if effect:
        lines.append(f"Paired macro BA delta: {effect['delta_macro_ba']:.4f}; conditional 95% CI: "
                     f"{effect['conditional_ci95']}.")
        if "exploratory_p_two_sided" in effect:
            lines.append(f"Exploratory two-sided sign-flip p: {effect['exploratory_p_two_sided']:.4g}.")
    lines += ["", "| Comparison | Complete rows | Both-label participants | Status |",
              "|---|---:|---:|---|"]
    for name, result in report["comparisons"].items():
        lines.append(f"| {name} | {result['complete_rows']} | "
                     f"{result['participants_with_both_labels']} | {result['status']} |")
    lines += ["", "Intervals resample fixed held-out participant metrics; overlapping training folds "
              "and model-training uncertainty are not captured. Sign-flip requires sign exchangeability.",
              "False-positive rates refer only to annotated negatives, not alarms per hour.",
              "No efficacy claim. Independent prospective cohort, blinded annotation, "
              "sample-size justification and ethics review remain necessary."]
    (output / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--synthetic", action="store_true", help="Mark software-test data")
    parser.add_argument("--include-shadow", action="store_true", help="Exploratory sensitivity only")
    args = parser.parse_args()
    run(args.manifest, args.output, args.synthetic, args.include_shadow)
