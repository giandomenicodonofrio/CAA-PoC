import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

const wordCategories = ['Bisogni', 'Azioni', 'Persone', 'Oggetti', 'Emozioni', 'Risposte', 'Altro'];

class Word {
  const Word(this.id, this.label, this.speech, {
    this.picture, this.category = 'Bisogni', this.favorite = false, this.token,
  });
  final String id, label, speech, category;
  final int? picture;
  final bool favorite;
  final String? token;
  String get fragment => token ?? label;

  Map<String, Object?> toJson() => {
    'id': id, 'label': label, 'speech': speech, 'picture': picture,
    'category': category, 'favorite': favorite, 'token': token,
  };

  factory Word.fromJson(Map<String, dynamic> j) {
    final w = Word(j['id'] as String, j['label'] as String,
        j['speech'] as String, picture: j['picture'] as int?,
        category: j['category'] as String? ?? 'Bisogni',
        favorite: j['favorite'] as bool? ?? false,
        token: j['token'] as String?);
    if (w.id.isEmpty || w.label.trim().isEmpty || w.label.length > 40 ||
        w.speech.trim().isEmpty || w.speech.length > 240 ||
        (w.picture != null && w.picture! <= 0) ||
        !wordCategories.contains(w.category) ||
        (w.token != null && (w.token!.trim().isEmpty || w.token!.length > 80))) {
      throw const FormatException('Parola non valida');
    }
    return w;
  }
}

const defaultWords = [
  Word('water', 'Acqua', 'Voglio bere acqua'),
  Word('food', 'Cibo', 'Ho fame'),
  Word('toilet', 'Bagno', 'Devo andare in bagno'),
  Word('play', 'Giocare', 'Voglio giocare'),
  Word('help', 'Aiuto', 'Ho bisogno di aiuto'),
  Word('break', 'Pausa', 'Ho bisogno di una pausa'),
];

class Profile {
  const Profile({this.words = defaultWords, this.noise = 72,
    this.motion = 6.5, this.activation = 2, this.recovery = 8,
    this.tags = const {}});
  final List<Word> words;
  final double noise, motion;
  final int activation, recovery;
  final Map<String, String> tags;

  Profile withTags(Map<String, String> value) => Profile(words: words,
      noise: noise, motion: motion, activation: activation, recovery: recovery,
      tags: Map.unmodifiable(value));

  Word? wordForTag(String uid) {
    final id = tags[uid];
    for (final word in words) {
      if (word.id == id) return word;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'version': 1, 'words': words.map((w) => w.toJson()).toList(),
    'noise': noise, 'motion': motion, 'activation': activation, 'recovery': recovery,
    'tags': tags,
  };

  factory Profile.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) throw const FormatException('Versione non valida');
    final words = (j['words'] as List).map((w) =>
        Word.fromJson(Map<String, dynamic>.from(w as Map))).toList();
    final ids = words.map((w) => w.id).toSet();
    final n = (j['noise'] as num).toDouble();
    final m = (j['motion'] as num).toDouble();
    final a = j['activation'] as int;
    final r = j['recovery'] as int;
    if (words.length < 6 || words.length > 60 || ids.length != words.length ||
        !defaultWords.asMap().entries.every((e) => words[e.key].id == e.value.id) ||
        !n.isFinite || n < 40 || n > 100 || !m.isFinite || m < 1 || m > 20 ||
        a < 1 || a > 10 || r < 3 || r > 30) {
      throw const FormatException('Profilo non valido');
    }
    final tags = Map<String, String>.from(j['tags'] as Map? ?? {});
    if (tags.length > 200 || tags.entries.any((e) =>
        !RegExp(r'^(?:[0-9A-F]{2}){1,32}$').hasMatch(e.key) || !ids.contains(e.value))) {
      throw const FormatException('Associazioni NFC non valide');
    }
    return Profile(words: List.unmodifiable(words), noise: n, motion: m,
        activation: a, recovery: r, tags: Map.unmodifiable(tags));
  }
}

class ProfileStore {
  ProfileStore(this.dir);
  final Directory dir;
  static Future<ProfileStore> open() async =>
      ProfileStore(await getApplicationSupportDirectory());
  File get config => File('${dir.path}/profile-v1.json');
  File image(int id) => File('${dir.path}/arasaac-$id.png');
  Future<Profile> load() async {
    if (!await config.exists()) return const Profile();
    return Profile.fromJson(Map<String, dynamic>.from(
        jsonDecode(await config.readAsString()) as Map));
  }
  Future<void> save(Profile profile) async {
    Profile.fromJson(profile.toJson());
    await dir.create(recursive: true);
    final tmp = File('${config.path}.tmp');
    await tmp.writeAsString(jsonEncode(profile.toJson()), flush: true);
    await tmp.rename(config.path);
  }
}
