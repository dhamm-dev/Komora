import 'dart:io';
import 'dart:convert';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/offline.dart';
import 'package:komora/cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

OfflineChapter chapter(String id) => OfflineChapter(comicId: 'comic', comicTitle: 'Contoh', cover: '', description: '',
  chapterId: id, chapterLabel: 'Chapter $id', number: int.parse(id));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('unduhan offline bertahan saat ruang habis dan bisa dicoba lagi', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-offline-test-');
    try {
      final fixture = File('${temp.path}/image')..writeAsBytesSync([1, 2, 3]);
      var free = 2 * 1024 * 1024;
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [Uri.https('example.com', '/page')], image: (_) async => fixture, freeBytes: () async => free);
      await manager.start([chapter('1')]);
      expect(await manager.pages('1'), isNotNull);
      free = 0;
      await manager.start([chapter('2')]);
      expect(manager.status, contains('tidak cukup'));
      expect(await manager.pages('1'), isNotNull);
      expect(await manager.pages('2'), isNull);
      free = 2 * 1024 * 1024;
      await manager.retry();
      expect(await manager.pages('2'), isNotNull);
      await manager.remove((await manager.all()).firstWhere((e) => e.chapterId == '1'));
      expect(await manager.pages('1'), isNull);
      expect(await manager.pages('2'), isNotNull);
    } finally { await temp.delete(recursive: true); }
  });
  testWidgets('gambar tersimpan dapat ditampilkan tanpa permintaan jaringan', (tester) async {
    final temp = Directory.systemTemp.createTempSync('komora-offline-image-');
    try {
      final image = File('${temp.path}/page.png');
      image.writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: CachedComicImage(url: image.uri.toString()))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final provider = tester.widget<Image>(find.byType(Image)).image;
      expect(provider, isA<FileImage>());
      expect((provider as FileImage).file.path, image.path);
      await tester.pumpWidget(const SizedBox());
    } finally { temp.deleteSync(recursive: true); }
  });
}
