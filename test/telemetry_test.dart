import 'dart:convert';
import 'dart:io';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sample cadence, missing values and TTS exclusion', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.sample(0, 70, 2, 'calm', tts: false);
    s.sample(200, 80, 3, 'calm', tts: false);
    s.sample(1000, 90, 4, 'alert', tts: true);
    s.sample(2000, double.nan, null, 'alert', tts: false);
    expect(s.samples.length, 3);
    expect(s.samples.elementAt(1).noise, isNull);
    expect(s.samples.elementAt(1).motion, 4);
    expect(s.samples.last.noise, isNull);
  });
  test('alert reviews are unique and separate from observations', () {
    final s = TelemetrySession.start(const Profile(), 'observation');
    s.transition(2000, 'alert');
    s.annotate(2100, observationCodes.first);
    s.review(2200, reviewCodes[1]);
    s.review(2300, reviewCodes[0]);
    s.transition(5000, 'calm');
    s.transition(8000, 'alert');
    expect(s.alertCount, 2);
    expect(s.reviewed, 1);
    expect(s.unreviewed, 1);
    expect(s.countReview(reviewCodes[1]), 1);
    expect(s.rows.where((r) => r.kind == 'annotation').length, 1);
  });
  test('baseline statistics require 30 valid points and do not change profile', () {
    const p = Profile();
    final s = TelemetrySession.start(p, 'baseline');
    for (var i = 0; i < 30; i++) {
      s.sample(i * 1000, i.toDouble(), null, 'calm', tts: false);
    }
    expect(s.percentile(true, .5), 14.5);
    expect(s.percentile(true, .95), closeTo(27.55, .0001));
    expect(s.percentile(false, .95), isNull);
    expect(p.noise, 72);
  });
  test('persist, CSV export and deletion', () async {
    final dir = await Directory.systemTemp.createTemp();
    try {
      final store = TelemetryStore(ProfileStore(dir));
      final s = TelemetrySession.start(const Profile(), 'baseline');
      s.sample(0, null, 2, 'calm', tts: false);
      s.finish(1000, 'monitoring_stopped');
      await store.save(s);
      final loaded = (await store.list()).single;
      expect(loaded.id, s.id);
      expect(loaded.samples.single.noise, isNull);
      final csv = utf8.decode(loaded.csv());
      expect(csv, contains('elapsed_ms'));
      expect(csv, contains('sample,,2.000'));
      await store.delete(s.id);
      expect(await store.count(), 0);
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('session rejects rows beyond duration limit', () {
    final s = TelemetrySession.start(const Profile(), 'baseline');
    s.sample(TelemetrySession.maxDurationMs + 1, 5, 1, 'calm', tts: false);
    expect(s.samples, isEmpty);
  });
}
