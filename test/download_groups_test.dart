import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:komora/offline.dart';
import 'package:komora/reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('kelompok memakai cover lain yang tersedia tanpa mencampur sumber', () {
    const recent = OfflineChapter(comicId: 'webtoon:a', comicTitle: 'Sama', cover: '', description: '', chapterId: 'a2', chapterLabel: '2', number: 2);
    const older = OfflineChapter(comicId: 'webtoon:a', comicTitle: 'Sama', cover: 'https://example.com/a.jpg', description: '', chapterId: 'a1', chapterLabel: '1', number: 1);
    const other = OfflineChapter(comicId: 'komikindo:a', comicTitle: 'Sama', cover: '', description: '', chapterId: 'b1', chapterLabel: '1', number: 1);
    final groups = groupDownloadedComics([recent, older, other]);
    expect(groups, hasLength(2));
    expect(groups.first.cover, 'https://example.com/a.jpg');
    expect(groups.first.chapters.map((item) => item.chapterId), ['a2', 'a1']);
  });

  testWidgets('pencarian dan urut judul bekerja untuk kelompok unduhan', (tester) async {
    final root = Directory.systemTemp.createTempSync('komora-groups-search-');
    try {
      const z = OfflineChapter(comicId: 'z', comicTitle: 'Zebra', cover: '', description: '', chapterId: 'z1', chapterLabel: 'Chapter 1', number: 1);
      const a = OfflineChapter(comicId: 'a', comicTitle: 'Alpha', cover: '', description: '', chapterId: 'a1', chapterLabel: 'Chapter 1', number: 1);
      SharedPreferences.setMockInitialValues({'offline_chapters_v1': jsonEncode([z.toJson(), a.toJson()])});
      final manager = OfflineManager.forTesting(root: root, pages: (_) async => [], freeBytes: () async => null);
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(body: FavoritesPage(initialTab: 2, offlineManager: manager)))));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Zebra')).dy, lessThan(tester.getTopLeft(find.text('Alpha')).dy));
      await tester.tap(find.text('Urut: Terbaru'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Alpha')).dy, lessThan(tester.getTopLeft(find.text('Zebra')).dy));
      await tester.enterText(find.byType(TextField), 'alpha');
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Zebra'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    } finally { root.deleteSync(recursive: true); }
  });

  testWidgets('unduhan dikelompokkan berdasarkan ID, terbaca dan dapat dihapus per chapter', (tester) async {
    final root = Directory.systemTemp.createTempSync('komora-groups-');
    try {
      final image = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=');
      OfflineChapter item(String comic, String chapterId, int number) {
        final dir = Directory('${root.path}/${sha256.convert(utf8.encode(chapterId))}')..createSync();
        final page = File('${dir.path}/0.page')..writeAsBytesSync(image);
        return OfflineChapter(comicId: comic, comicTitle: 'Judul Sama', cover: '', description: '',
          chapterId: chapterId, chapterLabel: 'Episode $number', number: number, paths: [page.path]);
      }
      final a2 = item('webtoon:series-a', 'webtoon:chapter-2', 2);
      final a1 = item('webtoon:series-a', 'webtoon:chapter-1', 1);
      final b1 = item('komikindo:series-b', 'komikindo:chapter-1', 1);
      final record = ReadingRecord(id: a1.comicId, title: a1.comicTitle, cover: '', chapterId: a1.chapterId,
        chapterLabel: a1.chapterLabel, page: 0, finished: {a1.chapterId}, chapterProgress: {a1.chapterId: 100});
      SharedPreferences.setMockInitialValues({'offline_chapters_v1': jsonEncode([a2.toJson(), b1.toJson(), a1.toJson()]),
        ReadingStore.key: jsonEncode([record.toJson()])});
      final manager = OfflineManager.forTesting(root: root, pages: (_) async => [], freeBytes: () async => null);
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(body: FavoritesPage(initialTab: 2, offlineManager: manager)))));
      await tester.pumpAndSettle();
      expect(find.text('2 komik · 3 chapter tersimpan'), findsOneWidget);
      expect(find.text('Judul Sama'), findsNWidgets(2));
      expect(find.text('WEBTOON · 2 chapter'), findsOneWidget);
      expect(find.text('KomikIndo · 1 chapter'), findsOneWidget);
      final card = find.ancestor(of: find.text('WEBTOON · 2 chapter'), matching: find.byType(Card));
      await tester.tap(find.descendant(of: card, matching: find.byType(ListTile)));
      await tester.pumpAndSettle();
      expect(find.text('2 chapter terunduh'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget);
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.text('Selesai dibaca'), findsOneWidget);
      final removed = Completer<void>();
      manager.addListener(() { if (!removed.isCompleted) removed.complete(); });
      final first = find.ancestor(of: find.text('Episode 2'), matching: find.byType(Card));
      await tester.tap(find.descendant(of: first, matching: find.byTooltip('Hapus unduhan')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 100 && !removed.isCompleted; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pumpAndSettle();
      expect(removed.isCompleted, isTrue);
      expect(find.text('1 chapter terunduh'), findsOneWidget);
      expect(find.text('Episode 2'), findsNothing);
      expect(File(a2.paths.single).existsSync(), isFalse);
      expect(File(a1.paths.single).existsSync(), isTrue);
      expect(File(b1.paths.single).existsSync(), isTrue);
      expect((await ReadingStore.all()).single.finished, contains(a1.chapterId));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('2 komik · 2 chapter tersimpan'), findsOneWidget);
      expect(find.text('WEBTOON · 1 chapter'), findsOneWidget);
      final webtoonCard = find.ancestor(of: find.text('WEBTOON · 1 chapter'), matching: find.byType(Card));
      await tester.tap(find.descendant(of: webtoonCard, matching: find.byType(ListTile)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Episode 1'));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ChapterReaderPage), findsOneWidget);
      for (var i = 0; i < 100 && find.byType(ComicReader).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.byType(ComicReader), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      final lastRemoved = Completer<void>();
      manager.addListener(() { if (!lastRemoved.isCompleted) lastRemoved.complete(); });
      await tester.tap(find.byTooltip('Hapus unduhan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 100 && !lastRemoved.isCompleted; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pumpAndSettle();
      expect(lastRemoved.isCompleted, isTrue);
      expect(find.text('Belum ada chapter yang diunduh.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 komik · 1 chapter tersimpan'), findsOneWidget);
      expect(find.text('KomikIndo · 1 chapter'), findsOneWidget);
      expect(File(b1.paths.single).existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    } finally { root.deleteSync(recursive: true); }
  });
}
