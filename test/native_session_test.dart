import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/shadow.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native checkpoint stays readable and retains measurement version', () {
    final session = TelemetrySession.fromJson({
      'schema': 1, 'id': '0123456789abcdef', 'mode': 'observation',
      'signal_version': 'native-pcm-v1',
      'noise_threshold': 72, 'motion_threshold': 6.5,
      'activation_s': 2, 'recovery_s': 8,
      'wearable_start_ms': null, 'wearable_points': [],
      'rows': [
        {'ms': 1000, 'kind': 'sample', 'state': 'calm', 'code': '',
         'noise': null, 'motion': 1.2, 'alert_id': null, 'tts': true},
        {'ms': 5000, 'kind': 'end', 'state': '', 'code': 'interrupted_checkpoint',
         'noise': null, 'motion': null, 'alert_id': null, 'tts': false},
      ],
    });
    expect(session.signalVersion, 'native-pcm-v1');
    expect(session.durationMs, 5000);
    expect(session.samples.single.noise, isNull);
    expect(session.rows.last.code, 'interrupted_checkpoint');
    expect(utf8.decode(session.csv()), contains('native-pcm-v1'));
    expect(TelemetrySession.fromJson(session.toJson()).signalVersion, session.signalVersion);
    final old = TelemetrySession.start(const Profile(), 'baseline');
    expect(() => replayShadow(session, ShadowBaseline.fromSession(old)), throwsArgumentError);
  });
}
