import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'profile.dart';

class ProfileBackup {
  static const maxBytes = 16 * 1024 * 1024;
  static bool validPng(Uint8List data) {
    const sig = [137, 80, 78, 71, 13, 10, 26, 10];
    if (data.length < 24 || data.length > 2000000) return false;
    for (var i = 0; i < sig.length; i++) {
      if (data[i] != sig[i]) return false;
    }
    final header = ByteData.sublistView(data);
    final w = header.getUint32(16), h = header.getUint32(20);
    return w > 0 && h > 0 && w <= 1024 && h <= 1024;
  }

  static Future<Uint8List> export(ProfileStore store, Profile profile) async {
    final images = <String, String>{};
    var total = 0;
    for (final id in profile.words.map((w) => w.picture).whereType<int>().toSet()) {
      final file = store.image(id);
      if (!await file.exists()) continue;
      if (await file.length() > 2000000) continue;
      final data = await file.readAsBytes();
      if (!validPng(data)) continue;
      total += data.length;
      if (total > 11000000) throw const FormatException('Backup troppo grande');
      images['$id'] = base64Encode(data);
    }
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode({
      'format': 'caa-backup-1', 'profile': profile.toJson(), 'images': images,
    })));
    if (bytes.length > maxBytes) throw const FormatException('Backup troppo grande');
    return bytes;
  }

  static Future<Profile> restore(ProfileStore store, Uint8List bytes) async {
    if (bytes.length > maxBytes) throw const FormatException('Backup troppo grande');
    final json = jsonDecode(utf8.decode(bytes)) as Map;
    if (json['format'] != 'caa-backup-1') {
      throw const FormatException('Formato non valido');
    }
    final profile = Profile.fromJson(Map<String, dynamic>.from(json['profile'] as Map));
    final ids = profile.words.map((w) => w.picture).whereType<int>().toSet();
    final images = <int, Uint8List>{};
    for (final e in (json['images'] as Map).entries) {
      final id = int.tryParse(e.key as String);
      if (id == null || !ids.contains(id)) throw const FormatException('ID immagine non valido');
      final data = base64Decode(e.value as String);
      if (!validPng(data)) throw const FormatException('PNG non valido');
      images[id] = data;
    }
    // Validate the entire input before writing. Profile is replaced last.
    await store.dir.create(recursive: true);
    for (final e in images.entries) {
      final file = store.image(e.key);
      final tmp = File('${file.path}.import');
      await tmp.writeAsBytes(e.value, flush: true);
      await tmp.rename(file.path);
    }
    await store.save(profile);
    return profile;
  }
}
