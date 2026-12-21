import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/cache.dart';
import 'package:komora/chapter_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chapter 1 dibersihkan saat masuk 3, lalu chapter selesai dibersihkan saat keluar', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-cache-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final a = Uri.https('cdn.shinigami.gg', '/1');
      final b = Uri.https('cdn.shinigami.gg', '/2');
      final c = Uri.https('cdn.shinigami.gg', '/3');
      final unrelated = Uri.https('cdn.shinigami.gg', '/cover');
      final files = await Future.wait([a, b, c, unrelated].map(cache.get));
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      final owner = Object();
      session.attach(owner, '1', [a]);
      session.markFinished('1');
      session.visit('2', [b]);
      await session.flushForTesting();
      expect(await files[0].exists(), isTrue);
      session.markFinished('2');
      session.visit('3', [c]);
      await session.flushForTesting();
      expect(await files[0].exists(), isFalse);
      expect(await files[1].exists(), isTrue);
      expect(await files[2].exists(), isTrue);
      session.close();
      await session.flushForTesting();
      expect(await files[1].exists(), isFalse);
      expect(await files[2].exists(), isTrue);
      expect(await files[3].exists(), isTrue);
    } finally { await dir.delete(recursive: true); }
  });

  test('gambar aktif, URL bersama, dan file offline terlindungi', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-protected-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final a = Uri.https('cdn.shinigami.gg', '/a');
      final shared = Uri.https('cdn.shinigami.gg', '/shared');
      final local = File('${dir.path}/offline.page')..writeAsBytesSync([2]);
      final aFile = await cache.get(a);
      final sharedFile = await cache.get(shared);
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      final owner = Object();
      session.attach(owner, '1', [a, shared, local.uri]);
      session.markFinished('1');
      session.visit('2', [Uri.https('cdn.shinigami.gg', '/b')]);
      session.visit('3', [shared]);
      session.setActive(owner, [a]);
      await session.flushForTesting();
      expect(await aFile.exists(), isTrue);
      session.setActive(owner, []);
      await session.flushForTesting();
      expect(await aFile.exists(), isFalse);
      expect(await sharedFile.exists(), isTrue);
      expect(await local.exists(), isTrue);
      session.close();
      await session.flushForTesting();
      expect(await sharedFile.exists(), isTrue); // Shared with unfinished chapter 3.
      expect(await local.exists(), isTrue);
    } finally { await dir.delete(recursive: true); }
  });

  test('tidak menghapus gambar saat fetch berlangsung atau pengguna sedang scroll', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-pending-');
    try {
      final gate = Completer<Uint8List>();
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) => gate.future);
      final a = Uri.https('cdn.shinigami.gg', '/a');
      final pending = cache.get(a);
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      final owner = Object();
      session.attach(owner, '1', [a]);
      session.markFinished('1');
      session.visit('2', []);
      session.visit('3', []);
      await session.flushForTesting();
      gate.complete(Uint8List.fromList([1]));
      final file = await pending;
      session.setScrolling(owner, true);
      await session.flushForTesting();
      expect(await file.exists(), isTrue);
      session.setScrolling(owner, false);
      await session.flushForTesting();
      expect(await file.exists(), isFalse);
      session.close();
      await session.flushForTesting();
    } finally { await dir.delete(recursive: true); }
  });

  test('pembersihan selektif tidak mengosongkan image cache lain', () async {
    final dir = await Directory.systemTemp.createTemp('komora-image-cache-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final uri = Uri.https('cdn.shinigami.gg', '/page');
      final file = await cache.get(uri);
      final images = PaintingBinding.instance.imageCache;
      const key = 'unrelated-image';
      final pending = Completer<ImageInfo>();
      images.putIfAbsent(key, () => OneFrameImageStreamCompleter(pending.future));
      expect(images.containsKey(key), isTrue);
      expect(await cache.removeImageIfIdle(uri), isTrue);
      expect(await file.exists(), isFalse);
      expect(images.containsKey(key), isTrue);
      images.evict(key);
    } finally { await dir.delete(recursive: true); }
  });

  test('chapter terakhir yang selesai tetap dibersihkan ketika penyimpanan selesai sesudah reader ditutup', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-close-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final uri = Uri.https('cdn.shinigami.gg', '/last');
      final file = await cache.get(uri);
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      session.attach(Object(), 'last', [uri]);
      session.close();
      session.markFinished('last');
      await session.flushForTesting();
      expect(await file.exists(), isFalse);
    } finally { await dir.delete(recursive: true); }
  });

  test('cache WEBTOON dibersihkan dengan header yang tepat dan dapat dimuat ulang', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-webtoon-');
    try {
      var requests = 0;
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async { requests++; return Uint8List.fromList([1]); });
      final uri = Uri.https('webtoon-phinf.pstatic.net', '/page.jpg');
      final file = await cache.get(uri, headers: comicImageHeaders(uri));
      final otherVariant = await cache.get(uri, headers: const {'Referer': 'https://example.com/'});
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      session.attach(Object(), 'one', [uri]);
      session.markFinished('one');
      session.close();
      await session.flushForTesting();
      expect(await file.exists(), isFalse);
      expect(await File('${file.path}.expiry').exists(), isFalse);
      expect(await otherVariant.exists(), isTrue);
      await cache.get(uri, headers: comicImageHeaders(uri));
      expect(requests, 3);
    } finally { await dir.delete(recursive: true); }
  });

  test('pembersihan bertahap berhenti ketika pembaca kembali ke chapter lama', () async {
    final dir = await Directory.systemTemp.createTemp('komora-session-revisit-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final uris = [for (var i = 0; i < 3; i++) Uri.https('cdn.shinigami.gg', '/page-$i')];
      final files = await Future.wait(uris.map(cache.get));
      final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: const Duration(milliseconds: 200));
      session.attach(Object(), '1', uris);
      session.markFinished('1');
      session.visit('2', []);
      session.visit('3', []);
      final cleanup = session.flushForTesting();
      for (var i = 0; i < 100 && await files[0].exists(); i++) { await Future<void>.delayed(const Duration(milliseconds: 5)); }
      expect(await files[0].exists(), isFalse);
      session.visit('1', uris);
      await cleanup;
      expect(await files[1].exists(), isTrue);
      expect(await files[2].exists(), isTrue);
      session.close();
      await session.flushForTesting();
    } finally { await dir.delete(recursive: true); }
  });

  test('pembersihan sesi lama tidak menghapus gambar yang dibuka di reader baru', () async {
    final dir = await Directory.systemTemp.createTemp('komora-reader-reopen-');
    try {
      final cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      final uri = Uri.https('cdn.shinigami.gg', '/page');
      final file = await cache.get(uri);
      final oldSession = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      oldSession.attach(Object(), 'one', [uri]);
      oldSession.markFinished('one');
      oldSession.close();
      final newSession = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      newSession.attach(Object(), 'one', [uri]);
      await oldSession.flushForTesting();
      expect(await file.exists(), isTrue);
      newSession.close();
      await newSession.flushForTesting();
      await oldSession.flushForTesting();
      expect(await file.exists(), isFalse);
    } finally { await dir.delete(recursive: true); }
  });
}
