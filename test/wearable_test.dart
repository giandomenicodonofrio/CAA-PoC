import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:aac_adaptive_poc/wearable.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('alignment uses measurement time and preserves different sources', () {
    Map<String, dynamic> point(int t, String source) => {
      'time_ms': t, 'metric': 'heart_rate_bpm', 'value': 70, 'source': source,
    };
    final records = [point(999, 'a.watch'), point(1500, 'a.watch'),
      point(1500, 'a.watch'), point(1500, 'b.watch'), point(2100, 'a.watch')];
    final aligned = alignWearable(records: records, startEpochMs: 1000,
        durationMs: 1000, readEpochMs: 10000);
    expect(aligned.length, 2);
    expect(aligned.first.elapsedMs, 500);
    expect(aligned.first.ageAtReadMs, 8500);
  });
  test('opt-in reference persists, CSV does not expose epoch, old session compatible', () {
    final session = TelemetrySession.start(const Profile(), 'observation', wearableStartMs: 1234567890);
    session.finish(3000, 'stop');
    session.replaceWearable([const WearablePoint(1000, 'hrv_rmssd_ms', 42, 'a.watch', 9000)]);
    final loaded = TelemetrySession.fromJson(session.toJson());
    expect(loaded.wearablePoints.single.value, 42);
    final csv = utf8.decode(loaded.csv());
    expect(csv, contains('hrv_rmssd_ms'));
    expect(csv, contains('a.watch'));
    expect(csv, isNot(contains('1234567890')));
    loaded.clearWearable();
    expect(loaded.canImportWearable, isFalse);
    expect(loaded.wearablePoints, isEmpty);
    final old = session.toJson()..remove('wearable_start_ms')..remove('wearable_points');
    expect(TelemetrySession.fromJson(old).canImportWearable, isFalse);
  });
}
