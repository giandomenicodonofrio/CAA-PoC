import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/session_quality.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coverage includes gaps, excludes TTS and does not count endpoint', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.sample(0, 40, 1, 'calm', tts: false);
    s.sample(1000, 50, 2, 'calm', tts: true);
    s.sample(3000, 60, null, 'calm', tts: false);
    s.annotate(3500, 'observed_discomfort');
    s.finish(4000, 'interrupted_checkpoint');
    final q = SessionQuality(s);
    expect(q.expectedBins, 4);
    expect(q.noiseBins, 2);
    expect(q.motionBins, 2);
    expect(q.jointBins, 1);
    expect(q.ttsBins, 1);
    expect(q.observations, 1);
    expect(q.partial, isTrue);
    expect(q.percent(q.jointBins), '25.0%');
  });

  test('dataset requires explicit participant and exports matching manifest', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.finish(1000, 'user_stop');
    expect(() => researchDataset([s]), throwsArgumentError);
    final assigned = TelemetrySession.fromJson(
        s.toJson()..['participant_id'] = 'P-0123456789ab');
    final data = researchDataset([assigned]);
    expect(data.keys, containsAll(['manifest.csv', 'quality.csv', 'README.txt',
      'sessions/${s.id}.csv']));
    expect(utf8.decode(data['manifest.csv']!), contains('P-0123456789ab,,,none'));
    expect(() => researchDataset([assigned, assigned]), throwsArgumentError);
  });
}
