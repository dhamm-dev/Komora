import 'dart:io';
import 'dart:convert';
import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/offline.dart';
import 'package:komora/cache.dart';
import 'package:komora/chapters.dart';
import 'package:komora/webtoon.dart';
import 'package:komora/chapter_cache.dart';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

OfflineChapter chapter(String id) => OfflineChapter(comicId: 'comic', comicTitle: 'Contoh', cover: '', description: '',
  chapterId: id, chapterLabel: 'Chapter $id', number: int.parse(id));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('chapter dari komik lain masuk antrean saat unduhan berjalan tanpa duplikat', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-add-queue-');
    try {
      final image = File('${temp.path}/image')..writeAsBytesSync([1]);
      final started = Completer<void>();
      final gate = Completer<File>();
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (id) async => [Uri.https('example.com', '/$id')],
        image: (uri) { if (uri.path == '/1') { started.complete(); return gate.future; } return Future.value(image); },
        freeBytes: () async => 2 * 1024 * 1024);
      const other = OfflineChapter(comicId: 'other', comicTitle: 'Komik lain', cover: '', description: '', chapterId: '2', chapterLabel: 'Chapter 2', number: 2);
      final job = manager.start([chapter('1')]);
      await started.future;
      await manager.start([other, other, chapter('1')]);
      expect(manager.remaining.map((item) => item.chapterId), ['1', '2']);
      gate.complete(image);
      await job;
      expect((await manager.all()).map((item) => item.chapterId).toSet(), {'1', '2'});
      expect(manager.remaining, isEmpty);
    } finally { await temp.delete(recursive: true); }
  });
  test('worker memulihkan batch masuk tanpa mengulang chapter duplikat', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-inbox-');
    try {
      final root = Directory('${temp.path}/downloads');
      final inbox = await Directory('${root.path}/.queue-inbox').create(recursive: true);
      await File('${inbox.path}/001.json').writeAsString(jsonEncode([chapter('1').toJson()]));
      await File('${inbox.path}/002.json').writeAsString(jsonEncode([chapter('1').toJson(), chapter('2').toJson()]));
      final image = File('${temp.path}/image')..writeAsBytesSync([1]);
      final requested = <String>[];
      final worker = OfflineManager.forTesting(root: root,
        pages: (id) async { requested.add(id); return [Uri.https('example.com', '/$id')]; },
        image: (_) async => image, freeBytes: () async => 2 * 1024 * 1024);
      expect(await worker.runBackgroundQueue(), isTrue);
      expect(requested, ['1', '2']);
      expect(await inbox.list().toList(), isEmpty);
      expect((await worker.all()).length, 2);
    } finally { await temp.delete(recursive: true); }
  });
  testWidgets('halaman progres mengelompokkan antrean per komik', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final temp = Directory.systemTemp.createTempSync('komora-progress-');
    try {
      final manager = OfflineManager.forTesting(root: temp, pages: (_) async => [], freeBytes: () async => 0);
      manager.running = true;
      manager.status = 'Mengunduh';
      manager.remaining = [chapter('1'), chapter('2'), const OfflineChapter(comicId: 'other', comicTitle: 'Lain', cover: '', description: '', chapterId: '3', chapterLabel: 'Chapter 3', number: 3)];
      await tester.pumpWidget(MaterialApp(home: DownloadProgressPage(offlineManager: manager)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Contoh'), findsOneWidget);
      expect(find.text('Lain'), findsOneWidget);
      expect(find.text('0 chapter tersimpan · 2 dalam antrean'), findsOneWidget);
      expect(find.text('0 chapter tersimpan · 1 dalam antrean'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      manager.dispose();
    } finally { temp.deleteSync(recursive: true); }
  });
  test('unduhan gagal sebagian dapat dicoba lagi dan dibaca dari file lokal', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-offline-retry-');
    try {
      final fixture = File('${temp.path}/image');
      await fixture.writeAsBytes([7, 8, 9]);
      var fail = true;
      var requests = 0;
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [Uri.https('example.com', '/1.webp'), Uri.https('example.com', '/2.webp')],
        image: (uri) async { requests++; if (fail && uri.path == '/2.webp') throw const HttpException('offline'); return fixture; },
        freeBytes: () async => 2 * 1024 * 1024);
      const item = OfflineChapter(comicId: 'comic-a', comicTitle: 'Komik', cover: '', description: '',
        chapterId: 'chapter-1', chapterLabel: 'Chapter 1', number: 1);
      await manager.start([item]);
      expect(manager.status, contains('gagal'));
      expect(await manager.pages(item.chapterId), isNull);
      fail = false;
      await manager.retry();
      final saved = await manager.pages(item.chapterId);
      expect(saved, hasLength(2));
      final before = requests;
      expect(await File.fromUri(saved!.first).readAsBytes(), [7, 8, 9]);
      expect(requests, before);
      expect((await manager.all()).single.comicId, item.comicId);
    } finally { await temp.delete(recursive: true); }
  });
  test('pembatalan unduhan tidak menyimpan chapter parsial', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-cancel-');
    try {
      final fixture = File('${temp.path}/image'); await fixture.writeAsBytes([1, 2, 3]);
      final waiting = Completer<File>();
      final started = Completer<void>();
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [Uri.https('example.com', '/1.webp'), Uri.https('example.com', '/2.webp')],
        image: (_) { if (!started.isCompleted) started.complete(); return waiting.future; },
        freeBytes: () async => 2 * 1024 * 1024);
      const item = OfflineChapter(comicId: 'comic-a', comicTitle: 'Komik', cover: '', description: '',
        chapterId: 'chapter-1', chapterLabel: 'Chapter 1', number: 1);
      final job = manager.start([item]);
      await started.future;
      manager.cancel(); waiting.complete(fixture);
      await job;
      expect(await manager.pages(item.chapterId), isNull);
      expect(manager.status, contains('dihentikan'));
    } finally { await temp.delete(recursive: true); }
  });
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
  test('antrean gagal dipulihkan setelah manager dibuat ulang', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-queue-test-');
    try {
      final image = File('${temp.path}/image')..writeAsBytesSync([1]);
      OfflineManager manager(bool fail) => OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [Uri.https('example.com', '/page')],
        image: (_) async { if (fail) throw const HttpException('offline'); return image; },
        freeBytes: () async => 2 * 1024 * 1024);
      await manager(true).start([chapter('1'), chapter('2')]);
      final restored = manager(false);
      await restored.restoreQueue();
      expect(restored.remaining.map((item) => item.chapterId), ['1', '2']);
      await restored.retry();
      expect(restored.remaining, isEmpty);
      final next = manager(false);
      await next.restoreQueue();
      expect(next.remaining, isEmpty);
      expect(await next.pages('1'), isNotNull);
      expect(await next.pages('2'), isNotNull);
    } finally { await temp.delete(recursive: true); }
  });
  test('chapter yang selesai tidak diunduh ulang saat antrean dipulihkan', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-resume-test-');
    try {
      final image = File('${temp.path}/image')..writeAsBytesSync([1]);
      final requested = <String>[];
      var fail = true;
      OfflineManager manager() => OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (id) async { requested.add(id); return [Uri.https('example.com', '/$id')]; },
        image: (uri) async { if (uri.path == '/2' && fail) throw const HttpException('offline'); return image; },
        freeBytes: () async => 2 * 1024 * 1024);
      await manager().start([chapter('1'), chapter('2')]);
      final restored = manager();
      await restored.restoreQueue();
      expect(restored.remaining.map((item) => item.chapterId), ['2']);
      fail = false;
      await restored.retry();
      expect(requested, ['1', '2', '2']);
      expect(await restored.pages('1'), isNotNull);
      expect(await restored.pages('2'), isNotNull);
    } finally { await temp.delete(recursive: true); }
  });
  test('worker mengambil antrean yang tersimpan dan menyelesaikannya', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-worker-test-');
    try {
      final image = File('${temp.path}/image')..writeAsBytesSync([1]);
      var offline = true;
      OfflineManager manager() => OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [Uri.https('example.com', '/page')],
        image: (_) async { if (offline) throw const HttpException('offline'); return image; },
        freeBytes: () async => 2 * 1024 * 1024);
      await manager().start([chapter('1')]);
      offline = false;
      final worker = manager();
      expect(await worker.runBackgroundQueue(), isTrue);
      expect(await worker.pages('1'), isNotNull);
      expect(worker.remaining, isEmpty);
    } finally { await temp.delete(recursive: true); }
  });
  test('episode WEBTOON tersimpan berurutan dan dapat dibuka tanpa jaringan', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-webtoon-offline-');
    try {
      const comicId = 'webtoon:https://www.webtoons.com/id/fantasy/example/list?title_no=123';
      const chapterId = 'webtoon:https://www.webtoons.com/id/fantasy/example/ep/viewer?title_no=123&episode_no=1';
      var connected = true;
      var imageRequests = 0;
      final source = Webtoon(fetch: (_) async {
        if (!connected) throw const SocketException('offline');
        return '''<div id="_imageList">
          <img class="_images" data-url="https://webtoon-phinf.pstatic.net/one.jpg">
          <img class="_images" data-url="https://webtoon-phinf.pstatic.net/two.jpg"></div>''';
      });
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: source.pages,
        image: (uri) async {
          if (!connected) throw const SocketException('offline');
          expect(comicImageHeaders(uri)['Referer'], 'https://www.webtoons.com/');
          imageRequests++;
          return File('${temp.path}/${uri.pathSegments.last}')..writeAsBytesSync([imageRequests]);
        },
        freeBytes: () async => 2 * 1024 * 1024);
      const chapter = OfflineChapter(comicId: comicId, comicTitle: 'WEBTOON', cover: '', description: '',
        chapterId: chapterId, chapterLabel: 'Prolog', number: 1);
      await manager.start([chapter]);
      expect(manager.status, 'Unduhan selesai.');
      connected = false;
      final saved = await ChapterApi().pages(chapterId);
      expect(saved, hasLength(2));
      expect(await File.fromUri(saved[0]).readAsBytes(), [1]);
      expect(await File.fromUri(saved[1]).readAsBytes(), [2]);
      expect(imageRequests, 2);
      final offlineChapters = await ChapterApi().list(comicId);
      expect(offlineChapters.single.label, 'Prolog');
    } finally { await temp.delete(recursive: true); }
  });
  test('pembersihan reader tidak mengganggu unduhan yang sedang berjalan', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('komora-separated-cache-');
    try {
      final uri = Uri.https('cdn.shinigami.gg', '/shared');
      final readerCache = KomoraCache.forTesting(Directory('${temp.path}/reader'), limit: 100,
        download: (_) async => Uint8List.fromList([1]));
      final readerFile = await readerCache.get(uri);
      final started = Completer<void>();
      final gate = Completer<Uint8List>();
      final downloadCache = KomoraCache.forTesting(Directory('${temp.path}/temporary-download'), limit: 100,
        download: (_) { started.complete(); return gate.future; });
      final manager = OfflineManager.forTesting(root: Directory('${temp.path}/downloads'),
        pages: (_) async => [uri], downloadCache: downloadCache, freeBytes: () async => 2 * 1024 * 1024);
      final job = manager.start([chapter('1')]);
      await started.future;
      final session = ChapterCacheSession(cache: readerCache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
      final owner = Object();
      session.attach(owner, 'old', [uri]);
      session.markFinished('old');
      session.visit('next', []);
      session.visit('current', []);
      await session.flushForTesting();
      expect(await readerFile.exists(), isFalse);
      gate.complete(Uint8List.fromList([7, 8, 9]));
      await job;
      final pages = await manager.pages('1');
      expect(pages, hasLength(1));
      expect(await File.fromUri(pages!.single).readAsBytes(), [7, 8, 9]);
      session.close();
      await session.flushForTesting();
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
