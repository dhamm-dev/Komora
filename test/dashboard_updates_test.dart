// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/chapters.dart';

void main() {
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
    final buttons = find.text('Baca');
    expect(tester.getTopLeft(buttons.at(0)).dy, tester.getTopLeft(buttons.at(1)).dy);
  });
  testWidgets('banner maksimal lima titik dan mengikuti halaman keenam', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BannerIndicators(count: 10, active: 5))));
    expect(find.byType(AnimatedContainer), findsNWidgets(5));
    expect(find.byKey(const ValueKey('banner-dot-0')), findsNothing);
    expect(find.byKey(const ValueKey('banner-dot-5')), findsOneWidget);
  });
}
