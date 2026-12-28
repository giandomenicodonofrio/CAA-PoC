# V0.9 — background acquisition acceptance

Use consenting adults or synthetic test data only. Record APK commit and
Android/device version. The native service is opt-in and not a clinical monitor.

1. Enable microphone and notifications from the app. Cancel consent and deny
   each permission separately: no service should start.
2. Start monitor; verify the ongoing notification and system microphone indicator.
   Start an observation session. Press Home and wait 60 seconds; then lock the
   screen for 60 seconds. Unlock, reopen, check elapsed time and sample continuity.
3. Speak a CAA word and inspect CSV: TTS noise is missing, never substituted by zero.
   Compose a sentence while recording. Check background/foreground transitions.
4. Stop from the notification; verify notification and microphone indicator clear,
   and the final session is visible. Export and inspect signal_version, timestamps,
   missing samples, and end reason. Repeat stop from UI.
5. Swipe the task away (not force-stop); verify the service/notification on this
   device, then reopen. Force-stop via settings: verify no automatic restart and
   the last checkpoint remains readable when reopened.
6. Revoke microphone / notification permission and test audio contention. Ensure
   interruption or missing values, not invented measurements.
7. Test 15-minute recording and 60-minute monitoring limits, archive cap and
   clock changes; verify no auto restart. Recalibrate with native-pcm-v1.
8. Compare battery usage over 15 minutes of ordinary usage with/without service
   at screen-off; record actual percent/mAh if available, device temperature,
   and gaps. No quantitative battery claim without measurement.

CI includes Flutter tests, native Kotlin signal-engine tests, APK verification
and launch smoke test. These do not replace device-specific microphone, screen
lock, battery, permission or process-kill tests. No BLE yet.
