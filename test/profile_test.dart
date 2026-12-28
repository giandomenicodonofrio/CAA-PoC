import 'dart:io';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/arasaac.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('profile persists vocabulary, symbols and thresholds', () async {
    final dir = await Directory.systemTemp.createTemp();
    try {
      final store = ProfileStore(dir);
      expect((await store.load()).words.length, 6);
      final words = [...defaultWords, const Word('yes', 'Sì', 'Sì', picture: 123)];
      await store.save(Profile(words: words, noise: 80, motion: 7, activation: 4));
      final p = await store.load();
      expect(p.words.last.picture, 123);
      expect(p.words.last.speech, 'Sì');
      expect(p.noise, 80);
      expect(p.activation, 4);
      expect(p.words.first.id, 'water');
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('invalid profiles rejected', () {
    expect(() => Profile.fromJson(const Profile(noise: 120).toJson()), throwsFormatException);
    expect(() => Profile.fromJson(const Profile(words: []).toJson()), throwsFormatException);
  });
  test('ARASAAC parser handles keywords and duplicate IDs', () {
    final results = Arasaac.parse('[{"_id":123,"keywords":[{"keyword":"acqua"}]},'
        '{"_id":123},{"_id":456}]', 'bere');
    expect(results.map((p) => p.id), [123, 456]);
    expect(results.first.label, 'acqua');
    expect(results.last.label, 'bere');
  });
}
