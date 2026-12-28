import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'profile.dart';

const arasaacCredit =
    'Pittogrammi: Sergio Palao · ARASAAC (arasaac.org) · Governo di Aragona · CC BY-NC-SA 4.0';
class Pictogram {
  const Pictogram(this.id, this.label);
  final int id;
  final String label;
}
class Arasaac {
  static Uri imageUri(int id) =>
      Uri.https('static.arasaac.org', '/pictograms/$id/${id}_300.png');
  static Future<Uint8List> _get(Uri uri, int limit) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      return await (() async {
        final response = await (await client.getUrl(uri)).close();
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}', uri: uri);
        }
        final data = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (data.length + chunk.length > limit) {
            throw const FormatException('Risposta troppo grande');
          }
          data.add(chunk);
        }
        return data.takeBytes();
      })().timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }
  static List<Pictogram> parse(String json, String term) {
    final data = jsonDecode(json);
    if (data is! List) throw const FormatException('Risposta non valida');
    final seen = <int>{};
    final result = <Pictogram>[];
    for (final item in data) {
      if (item is! Map || item['_id'] is! int) continue;
      final id = item['_id'] as int;
      if (id <= 0 || !seen.add(id)) continue;
      final words = <String>[];
      final keywords = item['keywords'];
      if (keywords is List) {
        for (final k in keywords) {
          if (k is Map && k['keyword'] is String) words.add(k['keyword'] as String);
        }
      }
      result.add(Pictogram(id, words.isEmpty ? term : words.take(3).join(', ')));
      if (result.length == 30) break;
    }
    return result;
  }
  static Future<List<Pictogram>> search(String query) async {
    final term = query.trim();
    if (term.isEmpty || term.length > 80) return [];
    for (final prefix in ['api', 'v1']) {
      final uri = Uri(scheme: 'https', host: 'api.arasaac.org',
          pathSegments: [prefix, 'pictograms', 'it', 'search', term]);
      try {
        return parse(utf8.decode(await _get(uri, 4000000)), term);
      } on HttpException {
        if (prefix == 'v1') rethrow;
      }
    }
    return [];
  }
  static Future<void> download(ProfileStore store, int id) async {
    if (id <= 0) throw const FormatException('ID non valido');
    final data = await _get(imageUri(id), 2000000);
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (data.length < 8 || List.generate(8, (i) => data[i] == png[i]).contains(false)) {
      throw const FormatException('PNG non valido');
    }
    await store.dir.create(recursive: true);
    final file = store.image(id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(file.path);
  }
}
