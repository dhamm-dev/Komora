// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/reader.dart';
import 'package:komora/cache.dart';
import 'package:komora/chapter_cache.dart';
import 'dart:io';
import 'dart:typed_data';

class FakePage extends StatefulWidget {
  const FakePage({super.key, required this.label, required this.onLoaded, this.height = 550});
  final String label;
  final VoidCallback onLoaded;
  final double height;
  @override
  State<FakePage> createState() => _FakePageState();
}

class _FakePageState extends State<FakePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onLoaded();
    });
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: widget.height, child: Center(child: Text(widget.label)));
}

void main() {
  testWidgets('halaman jauh tidak dimuat sampai mendekati area baca', (tester) async {
    final built = <String>{};
    final pages = List.generate(100, (i) => Uri.https('example.com', '/page$i'));
    await tester.pumpWidget(MaterialApp(home: ComicReader(chapterId: 'a', title: 'Chapter 1', pages: pages,
      pageBuilder: (uri, loaded) { built.add(uri.path); return FakePage(label: uri.path, onLoaded: loaded); },
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(built.length, lessThan(10));
    expect(built, isNot(contains('/page99')));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(built, contains('/page3'));
  });
  testWidgets('lanjut membaca membuka halaman yang tersimpan tanpa memuat semua halaman sebelumnya', (tester) async {
    final built = <String>{};
    final pages = List.generate(60, (i) => Uri.https('example.com', '/page$i'));
    await tester.pumpWidget(MaterialApp(home: ComicReader(chapterId: 'a', title: 'Chapter 1', pages: pages, initialPage: 40,
      pageBuilder: (uri, loaded) { built.add(uri.path); return FakePage(label: uri.path, onLoaded: loaded); },
    )));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100)); await tester.pump();
    expect(built, contains('/page40'));
    expect(built.length, lessThan(12));
    expect(built, isNot(contains('/page0')));
    expect(tester.getTopLeft(find.text('/page40')).dy, inInclusiveRange(0, 600));
  });
  testWidgets('halaman yang jauh dilepas dan dapat dimuat lagi saat kembali', (tester) async {
    final pages = List.generate(30, (i) => Uri.https('example.com', '/page$i'));
    await tester.pumpWidget(MaterialApp(home: ComicReader(chapterId: 'a', title: 'Chapter 1', pages: pages,
      pageBuilder: (uri, loaded) => FakePage(label: uri.path, onLoaded: loaded),
    )));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('/page0', skipOffstage: false), findsOneWidget);
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 100)); await tester.pump();
    }
    expect(find.text('/page0', skipOffstage: false), findsNothing);
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 500));
      await tester.pump(const Duration(milliseconds: 100)); await tester.pump();
    }
    expect(find.text('/page0', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('progres bertambah di dalam halaman panjang', (tester) async {
    final progress = <int>[];
    await tester.pumpWidget(MaterialApp(home: ComicReader(chapterId: 'a', title: 'Chapter 1', pages: [Uri.https('example.com', '/page')],
      pageBuilder: (uri, loaded) => FakePage(label: uri.path, onLoaded: loaded, height: 1400),
      onChapterProgress: (_, value) => progress.add(value))));
    await tester.pump(); await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300)); await tester.pump();
    expect(progress, isNotEmpty); expect(progress.last, greaterThan(0)); expect(progress.last, lessThan(100));
  });
  testWidgets('chapter berikutnya tersambung dan posisi berubah dua arah', (
    tester,
  ) async {
    final positions = <String>[];
    final completed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ComicReader(
          chapterId: '36',
          title: 'Chapter 36',
          pages: [
            Uri.https('example.com', '/36a'),
            Uri.https('example.com', '/36b'),
          ],
          pageBuilder: (uri, loaded) =>
              FakePage(label: uri.path, onLoaded: loaded),
          onChapterPosition: (chapter, page) =>
              positions.add('${chapter.id}:$page'),
          onChapterFinished: (chapter) => completed.add(chapter.id),
          loadNextChapter: (id) async => id == '36'
              ? ReaderChapter(
                  id: '37',
                  title: 'Chapter 37',
                  pages: [
                    Uri.https('example.com', '/37a'),
                    Uri.https('example.com', '/37b'),
                  ],
                )
              : null,
        ),
      ),
    );
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -650),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('/37a', skipOffstage: false), findsOneWidget);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -700),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(positions.any((value) => value.startsWith('37:')), isTrue);
    expect(completed, contains('36'));
    expect(find.text('37'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(positions.last.startsWith('36:'), isTrue);
    expect(find.text('36'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('36'), findsNothing);
  });
  testWidgets('infinite scroll membersihkan chapter lama dan mempertahankan dua chapter aktif', (tester) async {
    late Directory dir;
    late KomoraCache cache;
    final pages = [for (var i = 1; i <= 3; i++) Uri.https('cdn.shinigami.gg', '/chapter-$i')];
    late List<File> files;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('komora-reader-cleanup-');
      cache = KomoraCache.forTesting(dir, limit: 100, download: (_) async => Uint8List.fromList([1]));
      files = await Future.wait(pages.map(cache.get));
    });
    final session = ChapterCacheSession(cache: cache, idleDelay: const Duration(days: 1), betweenPages: Duration.zero);
    final completed = <String>[];
    final positions = <String>[];
    await tester.pumpWidget(MaterialApp(home: ComicReader(chapterId: '1', title: 'Chapter 1', pages: [pages[0]],
      cacheSession: session,
      pageBuilder: (uri, loaded) => FakePage(label: uri.path, onLoaded: loaded, height: 800),
      onChapterPosition: (chapter, _) => positions.add(chapter.id),
      onChapterFinished: (chapter) { completed.add(chapter.id); session.markFinished(chapter.id); },
      loadNextChapter: (id) async {
        final next = int.parse(id) + 1;
        return next > 3 ? null : ReaderChapter(id: '$next', title: 'Chapter $next', pages: [pages[next - 1]]);
      })));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 5 && !positions.contains('3'); i++) {
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -650));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 150));
    }
    expect(positions, contains('3'));
    expect(completed, containsAll(['1', '2']));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(session.flushForTesting);
    expect(await tester.runAsync(() => files[0].exists()), isFalse);
    expect(await tester.runAsync(() => files[1].exists()), isTrue);
    expect(await tester.runAsync(() => files[2].exists()), isTrue);
    await tester.pumpWidget(const SizedBox());
    session.close();
    await tester.runAsync(session.flushForTesting);
    expect(await tester.runAsync(() => files[1].exists()), isFalse);
    await tester.runAsync(() => dir.delete(recursive: true));
  });
  testWidgets('chapter tidak selesai jika halaman terakhir gagal dimuat', (
    tester,
  ) async {
    final completed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ComicReader(
          chapterId: '36',
          title: 'Chapter 36',
          pages: [
            Uri.https('example.com', '/36a'),
            Uri.https('example.com', '/missing'),
          ],
          pageBuilder: (uri, loaded) => uri.path == '/missing'
              ? const SizedBox(height: 550, child: Text('Gagal'))
              : FakePage(label: uri.path, onLoaded: loaded),
          onChapterFinished: (chapter) => completed.add(chapter.id),
          loadNextChapter: (id) async => id == '36'
              ? ReaderChapter(
                  id: '37',
                  title: 'Chapter 37',
                  pages: [Uri.https('example.com', '/37a')],
                )
              : null,
        ),
      ),
    );
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -650),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -700),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(completed, isNot(contains('36')));
    await tester.pump(const Duration(seconds: 2));
  });
}
