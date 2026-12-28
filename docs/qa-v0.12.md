# V0.12 live shadow acceptance

Use consenting adults or synthetic fixtures. No clinical inference.

1. Record a complete 60+ second environmental calibration with good coverage.
   Assign a participant. Select it in Osservazione shadow live.
2. Reject a short, incomplete, unassigned, legacy or mismatched calibration.
   For HR use Calibrazione + BLE; RMSSD needs at least 3 complete disjoint
   60-second windows (record longer than 3 minutes to allow warm-up).
3. Enable diagnostics, verify warm-up, reference/deviation and abstention.
   TTS excludes noise; missing channels and BLE gaps must not generate
   a lower-dimensional score. No change to communication board from shadow.
4. Lock screen, reopen, stop by notification. Verify checkpointed estimates.
   Force-stop another session and inspect partial marker and replay.
5. Detail session > Verifica replay live: zero mismatches expected.
   Delete source baseline after an authorized export; stored snapshot remains
   replayable. Verify session participant is frozen; delete incorrectly
   assigned shadow sessions. Export and inspect schema 4.
6. Verify ordinary observation, baseline, Health Connect and BLE still work.
   Export selected dataset and run existing research evaluator; no shadow
   leakage into labels/features.

Native unit tests use synthetic signals, not patient data. Physical device,
battery, BLE reliability and empirical validity remain unverified.
