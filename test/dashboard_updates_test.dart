// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/chapters.dart';

void main() {
  test('banner dibatasi lima tanpa mengubah daftar sumber', () {
    final items = List.generate(8, (i) => Manga(id: '$i', title: '$i', cover: '', banner: '', description: ''));
    expect(bannerSlides(items).map((item) => item.id), ['0', '1', '2', '3', '4']);
    expect(items.length, 8);
  });
  for (final width in [320.0, 390.0]) {
    testWidgets('banner rapi dan fokus tengah pada lebar $width', (tester) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final slides = List.generate(7, (i) => Manga(id: '$i', title: i == 0 ? 'Judul komik yang sangat panjang sampai melebihi satu baris' : 'Komik $i', cover: '', banner: '', description: ''));
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(size: Size(width, 850), textScaler: const TextScaler.linear(1.4), disableAnimations: true),
        child: Scaffold(body: KomoraDashboard(onSearch: () {}, bannerLoader: () async => slides)))));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
      final image = tester.getRect(find.byKey(const ValueKey('dashboard-banner-image')));
      final indicator = tester.getRect(find.byType(BannerIndicators));
      final search = tester.getRect(find.byType(KomoraSearchBox).first);
      expect(indicator.top, greaterThanOrEqualTo(image.bottom));
      expect(search.top, greaterThan(indicator.bottom));
      expect(tester.widget<PageView>(find.byType(PageView)).childrenDelegate.estimatedChildCount, 5);
      expect(tester.widget<Cover>(find.descendant(of: find.byType(PageView), matching: find.byType(Cover)).first).alignment, Alignment.center);
      expect(find.descendant(of: find.byType(PageView), matching: find.byType(SourceBadge)), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('banner otomatis kembali ke pertama setelah kelima', (tester) async {
    final slides = List.generate(7, (i) => Manga(id: '$i', title: 'Komik $i', cover: '', banner: '', description: ''));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: KomoraDashboard(onSearch: () {}, bannerLoader: () async => slides))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    final view = tester.widget<PageView>(find.byType(PageView));
    view.controller!.jumpToPage(4);
    await tester.pump();
    expect(find.text('#5'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('#1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final size in [const Size(320, 640), const Size(390, 844), const Size(700, 900)]) {
    testWidgets('header dan banner bertemu pada lebar ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(size: size, textScaler: const TextScaler.linear(1.4)),
        child: Scaffold(body: KomoraDashboard(onSearch: () {})))));
      await tester.pump();
      final header = tester.getRect(find.byKey(const ValueKey('dashboard-header')));
      final banner = tester.getRect(find.byKey(const ValueKey('dashboard-banner-area')));
      expect(header.bottom, banner.top);
    });
  }
  testWidgets('header kembali ke atas saat wordmark ditekan', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: KomoraDashboard(onSearch: () {}))));
    await tester.pump(const Duration(seconds: 1));
    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pump(const Duration(milliseconds: 300));
    expect((tester.widget<AnimatedContainer>(find.byKey(const ValueKey('dashboard-header'))).decoration! as BoxDecoration).color!.a, lessThan(1));
    await tester.tap(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'Komora'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 600)); await tester.pump(const Duration(milliseconds: 300));
    expect((tester.widget<AnimatedContainer>(find.byKey(const ValueKey('dashboard-header'))).decoration! as BoxDecoration).color!.a, 1);
  });
  testWidgets('chapter yang dibuka menunjukkan progres', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChapterTile(chapter: const ChapterData('1', 1, ''), finished: false, progress: 10, onTap: () {}))));
    expect(find.text('Sedang dibaca · 10%'), findsOneWidget);
  });
  testWidgets('kartu update sejajar dan label memakai data sumber', (tester) async {
    const items = [
      Manga(id: 'a', title: 'Pendek', cover: '', banner: '', description: '', chapter: 8, rating: 7, status: 1),
      Manga(id: 'b', title: 'Judul yang jauh lebih panjang dan terbagi dua baris', cover: '', banner: '', description: '', chapter: 9, rating: 8, status: 2),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => mangaList(context, const AsyncSnapshot.withData(ConnectionState.done, items), () {}, latestUpdates: true)))));
    expect(find.text('🔥 Ch. 8'), findsOneWidget); expect(find.text('★ 7'), findsOneWidget);
    expect(find.text('Ongoing'), findsOneWidget); expect(find.text('Complete'), findsOneWidget);
    expect(find.byType(SourceBadge), findsNothing);
    expect(find.text('Baca'), findsNothing);
    expect(tester.getTopLeft(find.text('Chapter 8')).dy, tester.getTopLeft(find.text('Chapter 9')).dy);
    expect(tester.getTopLeft(find.text('Ongoing')).dy, tester.getTopLeft(find.text('Complete')).dy);
  });
  for (final textScale in [1.0, 1.6, 2.0]) {
    testWidgets('kartu komik rapi pada skala teks $textScale', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const items = [
        Manga(id: 'a', title: 'Pendek', cover: '', banner: '', description: '', chapter: 8, status: 1),
        Manga(id: 'b', title: 'Judul komik yang panjang dan terpotong', cover: '', banner: '', description: '', chapter: 9, status: 2),
      ];
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(size: const Size(320, 900), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: Builder(builder: (context) => mangaList(context, const AsyncSnapshot.withData(ConnectionState.done, items), () {}))))));
      await tester.pump();
      expect(tester.getTopLeft(find.text('Chapter 8')).dy, tester.getTopLeft(find.text('Chapter 9')).dy);
      expect(tester.getTopLeft(find.text('Ongoing')).dy, tester.getTopLeft(find.text('Complete')).dy);
      expect(tester.takeException(), isNull);
    });
    testWidgets('progress sejajar pada skala teks $textScale', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final records = [
        ReadingRecord(id: 'a', title: 'Judul Pendek', cover: '', chapterId: '1', chapterLabel: 'Chapter 1', page: 0, finished: {'1'}),
        ReadingRecord(id: 'b', title: 'Judul sangat panjang hingga perlu dua baris', cover: '', chapterId: '2', chapterLabel: 'Chapter 2', page: 0, finished: {}),
      ];
      final scale = TextScaler.linear(textScale);
      final height = 172 + 8 + scale.scale(14) * 1.35 * 2 + 4 + scale.scale(13) * 1.4 + 8 + 5 + 4 + scale.scale(12) * 1.4 + 12;
      await tester.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(size: const Size(320, 900), textScaler: scale), child: Scaffold(
        body: SizedBox(height: height, child: Row(children: [
          for (final record in records) ...[
            ReadingShelfCard(record: record, chapters: Future.value([const ChapterData('1', 1, ''), const ChapterData('2', 2, '')])),
            if (record == records.first) const SizedBox(width: 12),
          ],
        ])),
      ))));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Chapter 1')).dy, tester.getTopLeft(find.text('Chapter 2')).dy);
      expect(tester.getTopLeft(find.text('50% selesai')).dy, tester.getTopLeft(find.text('0% selesai')).dy);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('banner maksimal lima titik dan mengikuti halaman keenam', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BannerIndicators(count: 10, active: 5))));
    expect(find.byType(AnimatedContainer), findsNWidgets(5));
    expect(find.byKey(const ValueKey('banner-dot-0')), findsNothing);
    expect(find.byKey(const ValueKey('banner-dot-5')), findsOneWidget);
  });
}
