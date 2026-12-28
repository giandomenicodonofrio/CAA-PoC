"""Exploratory retrospective classification of independent observer annotations.

No clinical labels, no detector-derived targets, no future samples in windows.
Participant-held-out evaluation on identical complete-case rows per comparison.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import balanced_accuracy_score, roc_auc_score
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import RobustScaler

LABELS = {"observed_discomfort": 1, "observed_no_discomfort": 0}
ENV = ["noise_pcm", "movement_m_s2"]
HR = ["heart_rate_bpm"]
HRV = ["hrv_rmssd_ms"]
REQUIRED = {"session_id", "mode", "elapsed_ms", "kind", "event_code", *ENV}


def read_manifest(path):
    manifest = pd.read_csv(path, dtype=str, keep_default_na=False)
    required = {"file", "participant_id", "heart_source", "hrv_source"}
    if not required.issubset(manifest.columns) or manifest.empty:
        raise ValueError("Manifest columns missing or manifest empty")
    if (manifest.participant_id.str.strip() == "").any():
        raise ValueError("Participant ID mandatory; do not substitute session IDs")
    if "cardiac_origin" not in manifest:
        manifest["cardiac_origin"] = np.where(
            (manifest.heart_source != "") | (manifest.hrv_source != ""),
            "health_connect", "none")
    if not manifest.cardiac_origin.isin(["none", "health_connect", "ble"]).all():
        raise ValueError("Invalid cardiac_origin")
    if ((manifest.cardiac_origin != "health_connect") &
        ((manifest.heart_source != "") | (manifest.hrv_source != ""))).any():
        raise ValueError("Select Health Connect sources only for cardiac_origin=health_connect")
    return manifest


BLE_COLS = {"ble_bpm", "ble_contact", "ble_segment", "ble_rmssd_ms",
            "ble_rmssd_count", "ble_rmssd_span_ms", "ble_rr_ticks"}


def ble_features_at(frame, t):
    """Receipt-time, causal windows. Never combine reconnect segments."""
    out = {"heart_rate_bpm": np.nan, "hrv_rmssd_ms": np.nan}
    if not BLE_COLS.issubset(frame.columns) or t < 10000:
        return out
    # Keep poor/invalid packets in the quality gate. Dropping them first
    # would hide a gap or permit an older good packet to masquerade as fresh.
    window = frame[(frame.kind == "ble") &
                   (frame.elapsed_ms > t - 10000) &
                   (frame.elapsed_ms <= t)].sort_values("elapsed_ms")
    if window.empty or t - window.elapsed_ms.iloc[-1] > 5000:
        return out
    seg = pd.to_numeric(window.ble_segment, errors="coerce")
    bpm = pd.to_numeric(window.ble_bpm, errors="coerce")
    if (seg.isna().any() or (seg <= 0).any() or seg.nunique() != 1 or
            not window.ble_contact.isin(["unknown", "detected"]).all() or
            not bpm.between(1, 300).all()):
        return out
    vals = window.assign(bpm=bpm).groupby("elapsed_ms").bpm.median()
    if len(vals) >= 2:
        out["heart_rate_bpm"] = float(vals.median())
    # RMSSD must be from the latest packet (no carry-forward across a reset).
    # Its entire receipt-time support must be inside the preceding 60 seconds.
    if t >= 60000 and window.elapsed_ms.iloc[-1] - window.elapsed_ms.iloc[0] <= 10000:
        latest = window.iloc[-1]
        r, n, span = (pd.to_numeric(latest[k], errors="coerce") for k in
                      ["ble_rmssd_ms", "ble_rmssd_count", "ble_rmssd_span_ms"])
        if (np.isfinite(r) and 0 <= r <= 2250 and np.isfinite(n) and
                30 <= n <= 19200 and np.isfinite(span) and 45000 <= span <= 60000 and
                latest.elapsed_ms - span >= t - 60000):
            support = frame[(frame.kind == "ble") &
                            (frame.elapsed_ms >= latest.elapsed_ms - span) &
                            (frame.elapsed_ms <= latest.elapsed_ms)].sort_values("elapsed_ms")
            segments = pd.to_numeric(support.ble_segment, errors="coerce")
            if (not support.empty and segments.notna().all() and
                    (segments == seg.iloc[-1]).all() and
                    support.ble_contact.isin(["unknown", "detected"]).all() and
                    pd.to_numeric(support.ble_bpm, errors="coerce").between(1, 300).all() and
                    support.elapsed_ms.iloc[0] <= latest.elapsed_ms - span + 1000 and
                    support.elapsed_ms.diff().dropna().le(5000).all()):
                # Recompute the exported estimate's technical gates from raw
                # RR ticks; do not trust a derived column alone.
                try:
                    rr = [int(x) * 1000 / 1024
                          for value in support.ble_rr_ticks
                          for x in str(value).split("|")]
                except (ValueError, TypeError):
                    rr = []
                if (len(rr) == n and all(250 <= x <= 2500 for x in rr) and
                        40000 <= sum(rr) <= 65000 and
                        abs(float(np.sqrt(np.mean(np.diff(rr) ** 2))) - r) <= .002):
                    out["hrv_rmssd_ms"] = float(r)
    return out


def features_at(frame, t, heart_source, hrv_source, cardiac_origin="health_connect"):
    result = {}
    window = frame[(frame.elapsed_ms > t - 10000) & (frame.elapsed_ms <= t)]
    samples = window[window.kind == "sample"]
    if "tts_active" in samples:
        samples = samples.copy()
        samples.loc[pd.to_numeric(samples.tts_active, errors="coerce") == 1, "noise_pcm"] = np.nan
    for name in ENV:
        vals = pd.to_numeric(samples[name], errors="coerce").replace([np.inf, -np.inf], np.nan).dropna()
        result[name] = float(vals.median()) if len(vals) >= 7 else np.nan
    if cardiac_origin == "ble":
        return {**result, **ble_features_at(frame, t)}
    if cardiac_origin == "none":
        return {**result, "heart_rate_bpm": np.nan, "hrv_rmssd_ms": np.nan}
    # Sparse wearable measurements: use measured timestamps only. One source
    # selected in the manifest, no mixing or carrying values across windows.
    for name, source, horizon, minimum in [
        ("heart_rate_bpm", heart_source, 10000, 2),
        ("hrv_rmssd_ms", hrv_source, 60000, 1),
    ]:
        result[name] = np.nan
        if not source or name not in frame or "health_source" not in frame or t < horizon:
            continue
        subset = frame[(frame.kind == "wearable") &
                       (frame.health_source == source) &
                       (frame.elapsed_ms > t - horizon) & (frame.elapsed_ms <= t)]
        values = subset[["elapsed_ms", name]].copy()
        values[name] = pd.to_numeric(values[name], errors="coerce")
        values = values[np.isfinite(values[name]) & (values[name] > 0) & (values[name] <= 1000)]
        vals = values.groupby("elapsed_ms")[name].median()
        if len(vals) >= minimum:
            result[name] = float(vals.median())
    return result


def build_examples(manifest_path):
    examples, audit, seen = [], [], set()
    signal_versions = set()
    for item in read_manifest(manifest_path).itertuples(index=False):
        path = (manifest_path.parent / item.file).resolve()
        frame = pd.read_csv(path, dtype={"session_id": str, "kind": str, "health_source": str, "ble_rr_ticks": str})
        if not REQUIRED.issubset(frame.columns) or frame.empty:
            raise ValueError(f"Bad CSV: {path.name}")
        ids = frame.session_id.dropna().unique()
        if len(ids) != 1 or ids[0] in seen:
            raise ValueError("Each session must appear exactly once")
        sid = ids[0]
        seen.add(sid)
        frame.elapsed_ms = pd.to_numeric(frame.elapsed_ms, errors="raise")
        if not np.isfinite(frame.elapsed_ms).all() or not frame.elapsed_ms.between(0, 900000).all():
            raise ValueError("Invalid elapsed timestamps")
        if frame["mode"].nunique() != 1:
            raise ValueError("Mixed session modes")
        versions = set(frame['signal_version'].dropna().astype(str)) if 'signal_version' in frame else {'legacy-flutter-v1'}
        if len(versions) != 1:
            raise ValueError('Missing or mixed signal versions within session')
        if frame['mode'].iloc[0] == 'observation':
            signal_versions.update(versions)
            if len(signal_versions) > 1:
                raise ValueError('Do not mix legacy and native signal versions; analyze separately')
        if frame["mode"].iloc[0] != "observation":
            audit.append({"session_id": sid, "status": "excluded_non_observation"})
            continue
        labels = frame[(frame.kind == "annotation") &
                       frame.event_code.isin(LABELS)].sort_values("elapsed_ms")
        accepted = 0
        # Avoid overlapping 60-second feature windows within a session.
        # Conflicting or duplicate same-time annotations are excluded.
        last = -60000
        for t, group in labels.groupby("elapsed_ms", sort=True):
            if t < 10000 or t - last < 60000 or len(group) != 1:
                continue
            row = group.iloc[0]
            values = features_at(frame, t, item.heart_source, item.hrv_source, item.cardiac_origin)
            examples.append({"participant_id": item.participant_id, "session_id": sid,
                             "elapsed_ms": t, "label": LABELS[row.event_code],
                             "cardiac_origin": item.cardiac_origin, **values})
            last = t
            accepted += 1
        audit.append({"session_id": sid, "status": "observation",
                      "eligible_annotations": len(labels), "accepted_annotations": accepted,
                      "cardiac_origin": item.cardiac_origin,
                      "partial": bool((frame.event_code == "interrupted_checkpoint").any())})
    return pd.DataFrame(examples, columns=["participant_id", "session_id", "elapsed_ms",
                                           "label", "cardiac_origin", *ENV, *HR, *HRV]), audit


def evaluate_pair(data, feature_sets):
    all_features = list(dict.fromkeys(f for fs in feature_sets.values() for f in fs))
    rows = data.dropna(subset=all_features).reset_index(drop=True)
    groups = sorted(rows.participant_id.unique())
    report = {"complete_rows": len(rows), "participants": len(groups),
              "excluded_missing": len(data) - len(rows)}
    # Minimum exploratory gate; not a sample-size justification.
    if len(groups) < 5 or len(rows) < 30 or rows.label.nunique() != 2:
        return {**report, "status": "insufficient_data"}, []
    predictions = []
    skipped = []
    for group in groups:
        train = rows[rows.participant_id != group]
        test = rows[rows.participant_id == group]
        if train.label.nunique() < 2:
            skipped.append(group)
            continue
        for name, cols in feature_sets.items():
            model = make_pipeline(RobustScaler(), LogisticRegression(
                class_weight="balanced", max_iter=1000, random_state=17))
            model.fit(train[cols], train.label)
            prob = model.predict_proba(test[cols])[:, 1]
            for (_, row), p in zip(test.iterrows(), prob):
                predictions.append({"model": name, "participant_id": group,
                    "session_id": row.session_id, "elapsed_ms": int(row.elapsed_ms),
                    "label": int(row.label), "probability": float(p)})
    pred = pd.DataFrame(predictions)
    if pred.empty or pred.label.nunique() < 2:
        return {**report, "status": "insufficient_folds", "skipped": skipped}, predictions
    results = {}
    for name, p in pred.groupby("model"):
        scores = []
        for _, subject in p.groupby("participant_id"):
            if subject.label.nunique() == 2:
                scores.append(balanced_accuracy_score(subject.label, subject.probability >= .5))
        results[name] = {
            "pooled_auc": float(roc_auc_score(p.label, p.probability)),
            "pooled_balanced_accuracy": float(balanced_accuracy_score(p.label, p.probability >= .5)),
            "participant_macro_ba": float(np.mean(scores)) if scores else None,
            "participants_with_both_labels": len(scores),
            "n_predictions": len(p),
        }
    return {**report, "status": "exploratory", "skipped": skipped, "models": results}, predictions


def run(manifest, output):
    data, audit = build_examples(manifest)
    output.mkdir(parents=True, exist_ok=True)
    data.to_csv(output / "features.csv", index=False)
    pd.DataFrame(audit).to_csv(output / "audit.csv", index=False)
    comparisons = {
        "environment": {"noise": ENV[:1], "motion": ENV[1:], "environment": ENV},
        "heart_rate": {"environment": ENV, "heart_rate": HR, "fusion": ENV + HR},
        "heart_rate_hrv": {"environment": ENV, "cardiac": HR + HRV, "fusion": ENV + HR + HRV},
    }
    report = {"status": "exploratory_only", "total_annotations": len(data),
              "target": "independent observer annotation, not clinical ground truth",
              "comparisons": {}}
    all_predictions = []
    for key, feature_sets in comparisons.items():
        if key == "environment":
            subsets = [(key, data)]
        else:
            subsets = [(key + "_" + origin, data[data.cardiac_origin == origin])
                       for origin in ("health_connect", "ble")]
        for comparison, subset in subsets:
            stats, pred = evaluate_pair(subset, feature_sets)
            report["comparisons"][comparison] = stats
            all_predictions.extend({"comparison": comparison, **p} for p in pred)
    pd.DataFrame(all_predictions, columns=["comparison", "model", "participant_id",
        "session_id", "elapsed_ms", "label", "probability"]).to_csv(output / "predictions.csv", index=False)
    (output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf-8")
    print(json.dumps(report, indent=2, allow_nan=False))
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    run(args.manifest, args.output)
