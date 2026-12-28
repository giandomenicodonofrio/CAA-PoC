import tempfile
import unittest
from pathlib import Path

import numpy as np
import pandas as pd

from evaluate import build_examples, evaluate_pair, features_at, run, ENV, HR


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
