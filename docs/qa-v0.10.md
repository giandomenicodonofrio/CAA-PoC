# V0.10 — real-time BLE cardiac acquisition

Use consenting adults and an actual compatible HRS device. Android 12+ for BLE;
older supported Android devices retain CAA and non-BLE features.

1. Activate the V0.9 sensory service. Open Strumenti > Sensore cardiaco BLE.
2. Deny Nearby Devices permission, disable Bluetooth, cancel scan and verify
   no accidental connection. Re-enable, explicitly scan (12 seconds), identify
   the intended device, and confirm the wearer before connecting.
3. Verify BPM against the wearable's own display without making medical claims.
   For an HR-only device, RR and RMSSD must remain absent. Test supported contact
   detected/poor/unknown, malformed packets via parser tests, and stale data.
4. Start an ordinary session: BLE data must not be persisted. Stop and restart
   monitoring, reconnect, then choose Osservazione + BLE and confirm consent.
   Check recorded packets, segment IDs, RR order and receipt timestamps.
5. Lock the screen for 60 seconds. Reopen, verify data continuity and export.
   Disconnect the wearable, verify stale values disappear; test bounded
   reconnect to the same selection and no cross-segment RMSSD.
6. Stop from the notification, verify both microphone and GATT close. Test
   permission revocation, Bluetooth off, task swipe, force-stop and checkpoint
   recovery. No automatic boot start.
7. For RR-capable sensors: inspect raw integer ticks; convert by 1000/1024.
   RMSSD only when gate passes; no claim of normal-to-normal artifact correction
   or validated HRV. Compare only under a separately documented protocol.
8. Verify CSV schema 3: separate kind=ble, dedicated columns, no device name,
   MAC, absolute time or Health Connect source. Health Connect and shadow
   replay remain available; the existing Python evaluator does not use BLE.

CI unit tests validate packet parsing, RMSSD gates and archive roundtrip;
emulator smoke only checks app installation/start. Hardware tests are required
before claiming reliable BLE/background acquisition.
