# V0.11 — archive and dataset QA

Before upgrade, export important existing sessions and keep the same development
signing key. Use consenting adults or synthetic fixtures; no real pediatric data.

- Install over V0.10 with old sessions (environment, Health Connect, BLE).
  Open Telemetry; verify count, IDs, timestamps, rows, RR and HC values.
  Reopen twice; verify no duplication. Old source files are removed only
  after SQL commit. A corrupt/incomplete source blocks migration, not
  deletion of the originals. Do not clear app data to resolve it.
- Record a native session, lock the screen, stop from notification, inspect
  final data; force-stop during another session and verify checkpoint recovery.
  Attempt archive writes during recording; must be rejected.
- Assign two sessions to one random code and another to a new code. Filter,
  remove association, verify baseline compatibility and deletion behavior.
  No automatic identification; the operator must confirm identity and consent.
- Select assigned sessions for ZIP, cancel and retry, extract locally, inspect
  manifest, quality and CSV. Unassigned sessions are excluded from bulk export.
  Individual export still works; ZIP and CSV are unencrypted.
- Validate missing-second bins and TTS exclusion against exported rows.
  Select Health Connect sources explicitly and verify retained BLE data after
  editing/clearing HC. Review partial sessions before analysis.
- Run research/evaluate.py on an authorized dataset; verify separate origin
  comparisons, no future sample, no cross-segment fusion, insufficient-data gate.
- Delete single/all sessions, reopen/restart, verify no resurrection.
  External exported copies remain the user's responsibility.

SQLite transaction/migration instrumentation is run on an emulator. Actual
upgrade from installed V0.10, device lifecycle, performance, storage pressure
and privacy procedures still require physical-device acceptance.
