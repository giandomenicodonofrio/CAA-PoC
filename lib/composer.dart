import 'profile.dart';

const coreWords = [
  Word('core-io', 'Io', 'Io', category: 'Persone'),
  Word('core-tu', 'Tu', 'Tu', category: 'Persone'),
  Word('core-voglio', 'Voglio', 'Voglio', category: 'Azioni'),
  Word('core-non', 'Non', 'Non', category: 'Risposte'),
  Word('core-ancora', 'Ancora', 'Ancora', category: 'Risposte'),
  Word('core-basta', 'Basta', 'Basta', category: 'Risposte'),
  Word('core-si', 'Sì', 'Sì', category: 'Risposte'),
  Word('core-no', 'No', 'No', category: 'Risposte'),
  Word('core-andare', 'Andare', 'Andare', category: 'Azioni'),
  Word('core-mi-piace', 'Mi piace', 'Mi piace', category: 'Emozioni'),
  Word('core-non-mi-piace', 'Non mi piace', 'Non mi piace', category: 'Emozioni'),
];

class Sentence {
  static const limit = 12;
  final List<Word> _words = [];
  List<Word> get words => List.unmodifiable(_words);
  bool get isEmpty => _words.isEmpty;
  bool get isFull => _words.length >= limit;
  bool add(Word word) {
    if (isFull) return false;
    _words.add(word);
    return true;
  }
  void undo() {
    if (_words.isNotEmpty) _words.removeLast();
  }
  void clear() => _words.clear();
  String get text {
    if (_words.isEmpty) return '';
    final fragments = _words.map((w) => w.fragment.trim()).toList();
    return [fragments.first, ...fragments.skip(1).map((s) => s.toLowerCase())].join(' ');
  }
}

List<Word> composerWords(Profile profile, String filter) {
  final all = [...coreWords, ...profile.words];
  if (filter == 'Tutte') return all;
  if (filter == 'Preferiti') return profile.words.where((w) => w.favorite).toList();
  return all.where((w) => w.category == filter).toList();
}
