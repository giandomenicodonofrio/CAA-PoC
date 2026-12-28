import 'dart:io';
import 'dart:typed_data';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:aac_adaptive_poc/backup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('old profiles migrate without NFC mappings', () {
    final data = const Profile().toJson()..remove('tags');
    expect(Profile.fromJson(data).tags, isEmpty);
  });
  test('NFC references stable word IDs', () {
    final p = const Profile().withTags({'0102AB': 'water'});
    final restored = Profile.fromJson(p.toJson());
    expect(restored.wordForTag('0102AB')?.speech, 'Voglio bere acqua');
    expect(restored.wordForTag('FFFF'), isNull);
    expect(() => Profile.fromJson(p.withTags({'AB': 'missing'}).toJson()),
        throwsFormatException);
  });
  test('backup restores profile and rejects invalid input', () async {
    final root = await Directory.systemTemp.createTemp();
    try {
      final first = ProfileStore(Directory('${root.path}/first'));
      final second = ProfileStore(Directory('${root.path}/second'));
      final p = const Profile(noise: 80).withTags({'AA': 'water'});
      final bytes = await ProfileBackup.export(first, p);
      await ProfileBackup.restore(second, bytes);
      expect((await second.load()).noise, 80);
      expect((await second.load()).wordForTag('AA')?.id, 'water');
      await expectLater(ProfileBackup.restore(second, Uint8List.fromList([0])),
          throwsA(isA<FormatException>()));
      expect((await second.load()).noise, 80);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
