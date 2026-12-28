import 'package:aac_adaptive_poc/composer.dart';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sentence preserves explicit selection and supports undo', () {
    final sentence = Sentence();
    sentence.add(coreWords.first);
    sentence.add(coreWords[2]);
    sentence.add(defaultWords.first);
    expect(sentence.text, 'Io voglio acqua');
    sentence.undo();
    expect(sentence.text, 'Io voglio');
    sentence.clear();
    expect(sentence.text, '');
  });

  test('custom fragment is distinct from direct speech', () {
    final sentence = Sentence();
    sentence.add(const Word('x', 'Bere', 'Voglio bere', token: 'bere'));
    expect(sentence.text, 'bere');
    for (var i = 1; i < Sentence.limit; i++) {
      expect(sentence.add(defaultWords.first), isTrue);
    }
    expect(sentence.add(defaultWords.first), isFalse);
  });

  test('categories and favorites persist; old words remain valid', () {
    final data = defaultWords.first.toJson()
      ..remove('category')..remove('favorite')..remove('token');
    expect(Word.fromJson(data).category, 'Bisogni');
    final p = Profile(words: [...defaultWords,
      const Word('custom', 'Mamma', 'Voglio mamma', category: 'Persone', favorite: true)]);
    final restored = Profile.fromJson(p.toJson());
    expect(composerWords(restored, 'Preferiti').single.id, 'custom');
    expect(composerWords(restored, 'Persone').map((w) => w.id), contains('custom'));
    expect(restored.withTags({'AA': 'water'}).words.last.favorite, isTrue);
  });
}
