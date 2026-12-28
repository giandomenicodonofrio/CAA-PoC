"""Deterministic artificial dataset, not a simulator of human physiology."""
import argparse
from pathlib import Path
import numpy as np
import pandas as pd


def generate(root, participants=12):
    root = Path(root)
    root.mkdir(parents=True, exist_ok=False)
    (root / "sessions").mkdir()
    rng = np.random.default_rng(17013)
    manifest = []
    for g in range(participants):
        sid = f"{g+1:016x}"
        pid = f"SYN-{g+1:03}"
        rows = []
        # Six nonoverlapping annotations, strictly before end.
        times = [61000 + i * 65000 for i in range(6)]
        end = times[-1] + 1000
        labels = np.array([0, 1, 0, 1, 0, 1])
        rng.shuffle(labels)
        for t in range(0, end, 1000):
            k = min(range(len(times)), key=lambda i: abs(t-times[i]))
            label = labels[k]
            common = dict(session_id=sid, mode="observation", elapsed_ms=t,
                          signal_version="native-pcm-v1", event_code="")
            rows.append(dict(common, kind="sample", tts_active=0,
                             noise_pcm=45 + 3*label + rng.normal(0, 4),
                             movement_m_s2=max(0, 1 + .3*label + rng.normal(0, .4))))
            rows.append(dict(common, kind="ble", ble_bpm=int(65 + 12*label + rng.normal(0, 3)),
                             ble_segment=1, ble_contact="detected", ble_rr_ticks="",
                             ble_rmssd_ms=np.nan, ble_rmssd_count=np.nan, ble_rmssd_span_ms=np.nan))
        for t, label in zip(times, labels):
            rows.append(dict(session_id=sid, mode="observation", elapsed_ms=t,
                signal_version="native-pcm-v1", kind="annotation",
                event_code="observed_discomfort" if label else "observed_no_discomfort"))
        rows.append(dict(session_id=sid, mode="observation", elapsed_ms=end,
            signal_version="native-pcm-v1", kind="end", event_code="user_stop"))
        path = f"sessions/{sid}.csv"
        pd.DataFrame(rows).to_csv(root / path, index=False)
        manifest.append(dict(file=path, participant_id=pid, heart_source="", hrv_source="", cardiac_origin="ble"))
    pd.DataFrame(manifest).to_csv(root / "manifest.csv", index=False)
    (root / "SYNTHETIC.txt").write_text("Artificial software fixture. Never merge with participant data.\n")
    return root / "manifest.csv"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    generate(args.output)
