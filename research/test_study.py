import tempfile
import unittest
from pathlib import Path

import numpy as np
import pandas as pd

from study import load_study, paired_summary, evaluate_comparison, run, ENV, HR, PRIMARY
from synthetic_study import generate


class StudyTests(unittest.TestCase):
    def test_synthetic_end_to_end_and_same_cases(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            manifest = generate(root / "data")
            result = run(manifest, root / "results", synthetic=True)
            primary = result["comparisons"][PRIMARY]
            self.assertEqual(primary["status"], "exploratory")
            self.assertEqual(primary["complete_rows"], 72)
            self.assertEqual(result["data_kind"], "synthetic")
            p = pd.read_csv(root / "results/predictions.csv")
            p = p[p.comparison == PRIMARY]
            self.assertTrue((p.groupby(["participant_id", "session_id", "elapsed_ms"]).size() == 3).all())
            self.assertTrue((root / "results/provenance.json").is_file())
            self.assertEqual(result["comparisons"]["ble_hr_rmssd"]["status"], "insufficient_data")

    def test_exclusion_and_strict_causality(self):
        with tempfile.TemporaryDirectory() as d:
            manifest = generate(Path(d) / "data", participants=2)
            paths = sorted((manifest.parent / "sessions").glob("*.csv"))
            a = pd.read_csv(paths[0], dtype={"session_id": str})
            a.loc[a.kind == "end", "event_code"] = "interrupted_checkpoint"
            a.to_csv(paths[0], index=False)
            b = pd.read_csv(paths[1], dtype={"session_id": str})
            # Duplicate/uncertain annotation at the same time excludes both.
            extra = b[(b.kind == "annotation") & (b.elapsed_ms == 61000)].copy()
            extra.event_code = "uncertain"
            b = pd.concat([b, extra], ignore_index=True)
            b.to_csv(paths[1], index=False)
            x, audit, _ = load_study(manifest)
            self.assertEqual(len(x), 5)
            self.assertIn("excluded_incomplete_or_abnormal_end", set(audit.status))
            self.assertEqual(audit.ambiguous.sum(), 2)
            original = x.copy()
            # Future samples cannot change an earlier example.
            b.loc[(b.kind == "sample") & (b.elapsed_ms == 126000), "noise_pcm"] = 10000
            b.to_csv(paths[1], index=False)
            y, _, _ = load_study(manifest)
            self.assertEqual(original.iloc[0].noise_pcm, y.iloc[0].noise_pcm)

    def test_empty_eligible_dataset_and_synthetic_guard(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            manifest = generate(root / "data", participants=1)
            path = next((manifest.parent / "sessions").glob("*.csv"))
            a = pd.read_csv(path, dtype={"session_id": str})
            a.loc[a.kind == "end", "event_code"] = "interrupted_checkpoint"
            a.to_csv(path, index=False)
            with self.assertRaises(ValueError):
                run(manifest, root / "unmarked")
            report = run(manifest, root / "empty", synthetic=True)
            self.assertEqual(report["annotations"], 0)
            self.assertEqual(report["comparisons"][PRIMARY]["status"], "insufficient_data")

    def test_paired_statistics_and_minimum(self):
        self.assertIsNone(paired_summary([.1, .2]))
        a = paired_summary(np.zeros(10), draws=100)
        self.assertEqual(a["conditional_ci95"], [0, 0])
        self.assertEqual(a["exploratory_p_two_sided"], 1)
        b = paired_summary(np.ones(10) * .1, draws=100)
        self.assertAlmostEqual(b["delta_macro_ba"], .1)
        self.assertAlmostEqual(b["exploratory_p_two_sided"], 2 / 1024)
        rows = pd.DataFrame([dict(participant_id=f"P{i}", label=j % 2, noise_pcm=1.,
            movement_m_s2=2., heart_rate_bpm=70.) for i in range(9) for j in range(8)])
        result, p, _ = evaluate_comparison(rows, PRIMARY, {"environment": ENV, "fusion": ENV+HR}, True)
        self.assertEqual(result["status"], "insufficient_data")
        self.assertFalse(p)


if __name__ == "__main__":
    unittest.main()
