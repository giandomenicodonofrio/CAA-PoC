import 'dart:convert';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/shadow.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

TelemetrySession baseline({int n = 60}) {
  final s = TelemetrySession.start(const Profile(), 'baseline');
  for (var i = 0; i < n; i++) {
    s.sample(i * 1000, 40, 1, 'calm', tts: false);
  }
  return s;
}

void main() {
  test('robust floor prevents division by zero, baseline minimum enforced', () {
    final b = ShadowBaseline.fromSession(baseline());
    expect(b.noise!.scale, 2);
    expect(b.motion!.scale, .2);
    expect(ShadowBaseline.fromSession(baseline(n: 59)).noise, isNull);
  });
  test('causal replay abstains without both channels and never changes session', () {
    final b = ShadowBaseline.fromSession(baseline());
    final s = TelemetrySession.start(const Profile(), 'observation');
    for (var i = 0; i <= 20; i++) {
      s.sample(i * 1000, i <= 10 ? 40 : 80, i <= 10 ? 1 : null, 'calm', tts: false);
    }
    final before = jsonEncode(s.toJson());
    final points = replayShadow(s, b);
    expect(points.first.score, 0);
    expect(points.last.status, 'abstain');
    expect(points.last.noiseZ, 20);
    expect(jsonEncode(s.toJson()), before);
    expect(utf8.decode(shadowCsv(s.id, b, points)), contains('robust-replay-v1'));
  });
  test('deviation score is not a probability', () {
    final b = ShadowBaseline.fromSession(baseline());
    final s = TelemetrySession.start(const Profile(), 'observation');
    for (var i = 0; i <= 10; i++) {
      s.sample(i * 1000, 60, 3, 'calm', tts: false);
    }
    expect(replayShadow(s, b).first.score, closeTo(10, .0001));
    expect(replayShadow(s, b).first.status, 'deviation');
  });
}
