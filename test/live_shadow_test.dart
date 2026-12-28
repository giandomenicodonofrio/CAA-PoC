import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live shadow model and prefixes survive archive and CSV roundtrip', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.sample(10000, 50, 1, 'calm', tts: false);
    s.finish(12000, 'user_stop');
    final j = s.toJson()
      ..['signal_version'] = 'native-pcm-v1'
      ..['participant_id'] = 'P-0123456789ab'
      ..['shadow_model'] = {
        'algorithm': 'robust-window-v1', 'mode': 'environment',
        'baseline_id': '0123456789abcdef', 'participant_id': 'P-0123456789ab',
        'threshold': 3.0, 'channels': {
          'noise': {'center': 40, 'scale': 2, 'count': 6},
          'motion': {'center': 1, 'scale': .2, 'count': 6},
        },
      }
      ..['shadow_points'] = [
        {'ms': 10000, 'row_count': 1, 'packet_count': 0, 'score': null,
         'status': 'abstain', 'reason': 'missing_noise_motion',
         'features': {}, 'deviations': {}},
      ];
    final loaded = TelemetrySession.fromJson(j);
    final restored = TelemetrySession.fromJson(loaded.toJson());
    expect(restored.shadowModel!.baselineId, '0123456789abcdef');
    expect(restored.shadowPoints.single.score, isNull);
    final rows = const LineSplitter().convert(utf8.decode(restored.csv()));
    expect(rows.every((r) => r.split(',').length == rows.first.split(',').length), isTrue);
    expect(rows.last, contains(',shadow,'));
    expect(rows.last, contains('missing_noise_motion'));
    j['participant_id'] = 'P-abcdef012345';
    expect(() => TelemetrySession.fromJson(j), throwsFormatException);
  });
}
