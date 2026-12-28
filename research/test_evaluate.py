import tempfile
import unittest
from pathlib import Path

import numpy as np
import pandas as pd

from evaluate import build_examples, evaluate_pair, features_at, ble_features_at, read_manifest, run, ENV, HR


class EvaluationTests(unittest.TestCase):
    def test_causal_window_and_source(self):
        rows = [{"kind": "sample", "elapsed_ms": t, "noise_pcm": 40,
                 "movement_m_s2": 1} for t in range(1000, 11000, 1000)]
        rows += [{"kind": "sample", "elapsed_ms": 11000, "noise_pcm": 1000,
                  "movement_m_s2": 1000}]
        rows += [{"kind": "wearable", "elapsed_ms": t, "heart_rate_bpm": v,
                  "health_source": src} for t, v, src in
                 [(8000, 70, "a"), (9000, 80, "a"), (9000, 200, "b"), (11000, 200, "a")]]
        f = features_at(pd.DataFrame(rows), 10000, "a", "")
        self.assertEqual(f["noise_pcm"], 40)
        self.assertEqual(f["heart_rate_bpm"], 75)
        self.assertTrue(np.isnan(f["hrv_rmssd_ms"]))

    def test_ble_causal_receipt_and_segment_gate(self):
        rows = [dict(kind="ble", elapsed_ms=t, ble_bpm=70, ble_contact="detected",
                     ble_segment=1, ble_rmssd_ms=np.nan, ble_rmssd_count=np.nan,
                     ble_rmssd_span_ms=np.nan, ble_rr_ticks="1024")
                for t in (8000, 9000, 11000)]
        rows[-1]["ble_bpm"] = 200
        f = ble_features_at(pd.DataFrame(rows), 10000)
        self.assertEqual(f["heart_rate_bpm"], 70)
        rows[1]["ble_segment"] = 2
        self.assertTrue(np.isnan(ble_features_at(pd.DataFrame(rows), 10000)["heart_rate_bpm"]))
        rows[1]["ble_segment"] = 1
        rows[1]["ble_contact"] = "poor"
        self.assertTrue(np.isnan(ble_features_at(pd.DataFrame(rows), 10000)["heart_rate_bpm"]))

    def test_ble_rmssd_recomputed_from_causal_rr_support(self):
        rows = [dict(kind="ble", elapsed_ms=t, ble_bpm=60, ble_contact="detected",
                     ble_segment=1, ble_rmssd_ms=np.nan, ble_rmssd_count=np.nan,
                     ble_rmssd_span_ms=np.nan, ble_rr_ticks="1024")
                for t in range(15000, 60001, 1000)]
        rows[-1].update(ble_rmssd_ms=0, ble_rmssd_count=46, ble_rmssd_span_ms=45000)
        self.assertEqual(ble_features_at(pd.DataFrame(rows), 60000)["hrv_rmssd_ms"], 0)
        rows[-1]["ble_rmssd_ms"] = 40
        self.assertTrue(np.isnan(ble_features_at(pd.DataFrame(rows), 60000)["hrv_rmssd_ms"]))
        rows[-1]["ble_rmssd_ms"] = 0
        rows[5]["ble_contact"] = "poor"
        self.assertTrue(np.isnan(ble_features_at(pd.DataFrame(rows), 60000)["hrv_rmssd_ms"]))

    def test_manifest_origin_explicit_and_backward_compatible(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "manifest.csv"
            path.write_text("file,participant_id,heart_source,hrv_source\ns.csv,P1,a,\n")
            self.assertEqual(read_manifest(path).cardiac_origin.iloc[0], "health_connect")
            path.write_text("file,participant_id,heart_source,hrv_source,cardiac_origin\ns.csv,P1,a,,ble\n")
            with self.assertRaises(ValueError):
                read_manifest(path)

    def test_same_complete_cases_and_held_out_groups(self):
        rows = []
        for group in range(6):
            for i in range(8):
                rows.append(dict(participant_id=f"P{group}", session_id=f"S{group}",
                    elapsed_ms=i * 60000, label=i % 2, noise_pcm=40 + 10 * (i % 2),
                    movement_m_s2=1 + i % 2, heart_rate_bpm=70 + 10 * (i % 2)))
        data = pd.DataFrame(rows)
        data.loc[0, "heart_rate_bpm"] = np.nan
        report, pred = evaluate_pair(data, {"env": ENV, "fusion": ENV + HR})
        self.assertEqual(report["status"], "exploratory")
        self.assertEqual(report["complete_rows"], 47)
        p = pd.DataFrame(pred)
        self.assertEqual(len(p), 94)
        self.assertTrue((p.groupby(["participant_id", "session_id", "elapsed_ms"]).size() == 2).all())

    def test_insufficient_data_and_review_not_label(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            rows = [{"session_id": "s1", "mode": "observation", "kind": "sample",
                     "elapsed_ms": t, "noise_pcm": 40, "movement_m_s2": 1,
                     "event_code": ""} for t in range(1000, 11000, 1000)]
            rows.extend([dict(rows[-1], kind="annotation", event_code="observed_discomfort"),
                         dict(rows[-1], kind="review", event_code="confirmed_by_observer")])
            pd.DataFrame(rows).to_csv(root / "s.csv", index=False)
            manifest = root / "manifest.csv"
            manifest.write_text("file,participant_id,heart_source,hrv_source\ns.csv,P1,,\n")
            data, _ = build_examples(manifest)
            self.assertEqual(len(data), 1)
            report = run(manifest, root / "out")
            self.assertEqual(report["comparisons"]["environment"]["status"], "insufficient_data")


if __name__ == "__main__":
    unittest.main()
