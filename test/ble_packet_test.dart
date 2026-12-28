import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BLE packets preserve receive time, quality and RR sequence separately', () {
    final legacy = TelemetrySession.start(const Profile(), 'observation');
    legacy.finish(60000, 'stop');
    final json = legacy.toJson()
      ..['ble_enabled'] = true
      ..['ble_packets'] = [
        {'ms': 45000, 'segment': 1, 'bpm': 72, 'contact': 'detected',
         'rr_ticks': [1024, 768], 'rmssd_ms': 20.0,
         'rmssd_count': 46, 'rmssd_span_ms': 45000},
        {'ms': 47000, 'segment': 2, 'bpm': 0, 'contact': 'poor',
         'rr_ticks': [0], 'rmssd_ms': null,
         'rmssd_count': null, 'rmssd_span_ms': null},
      ];
    final session = TelemetrySession.fromJson(json);
    expect(session.bleEnabled, isTrue);
    expect(session.blePackets.first.rrMs, [1000, 750]);
    expect(session.blePackets.first.validHeartRate, isTrue);
    expect(session.blePackets.last.validHeartRate, isFalse);
    expect(session.wearablePoints, isEmpty);
    final roundtrip = TelemetrySession.fromJson(session.toJson());
    expect(roundtrip.blePackets.last.segment, 2);
    final lines = const LineSplitter().convert(utf8.decode(session.csv()));
    expect(lines.first, contains('ble_rr_ticks'));
    expect(lines.every((l) => l.split(',').length == lines.first.split(',').length), isTrue);
    expect(lines.any((l) => l.contains('1024|768')), isTrue);
    expect(lines.any((l) => l.contains(',ble,')), isTrue);
  });

  test('legacy session remains readable and rejects unconsented packets', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.finish(1000, 'stop');
    final j = s.toJson()..remove('ble_enabled')..remove('ble_packets');
    expect(TelemetrySession.fromJson(j).blePackets, isEmpty);
    j['ble_packets'] = [
      {'ms': 100, 'segment': 1, 'bpm': 70, 'contact': 'unknown', 'rr_ticks': []},
    ];
    expect(() => TelemetrySession.fromJson(j), throwsFormatException);
    j['ble_enabled'] = true;
    (j['ble_packets'] as List).first['ms'] = 1001;
    expect(() => TelemetrySession.fromJson(j), throwsFormatException);
  });
}
