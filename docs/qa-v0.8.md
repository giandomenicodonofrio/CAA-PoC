# V0.8 — acceptance checklist

Record device model, Android version, build SHA and pass/fail for each item.
Use adult volunteers or synthetic data; do not provoke distress or use
identifiable pediatric data for technical QA.

| Area | Acceptance criterion |
|---|---|
| APK | Installs and opens; relaunch after force stop; no startup crash |
| Upgrade | Same signing key retains profile; otherwise export first |
| Communication | Every base card accessible; visible phrase if TTS fails; replay/stop |
| Accessibility | TalkBack announces each action; text scale 1.0/1.5/2.0; narrow portrait and landscape; no overflow |
| Composer | Select, undo, clear, filter, explicit speech; no unintended speech |
| Profile | Edit and reopen; stable first six IDs; offline picture/fallback |
| NFC | Explicit start, bind, unknown tag, stop, background, denied/unavailable |
| Backup | Export/import, invalid JSON, cancellation, restore offline |
| Sensors | Permission granted/denied; background stops; TTS excludes noise |
| Telemetry | Session cap, explicit consent, stop/save, CSV, delete and retries |
| Health Connect | No provider, denied permission, HR only/HRV only, empty result, resync, clear, revoke |
| Shadow | Separate baseline, missing channel abstains, export; no UI adaptation |
| Privacy | No cloud transmission by app; telemetry excluded from standard backup; export copies remain user's responsibility |

Automated gates: Dart analyzer, Flutter unit/widget tests, Python research tests,
APK signature verification and Android emulator install/launch/relaunch smoke
test. Emulator cannot validate real NFC, microphone fidelity, wearable sync,
offline TTS voice availability or pediatric usability.

Exit criteria before V0.9: CI green, all applicable device checklist items
verified and no critical regressions. The existing debug signing secret remains
optional; a different key may require uninstall.
