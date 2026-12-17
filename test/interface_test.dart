// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/liquid_nav.dart';

void main() {
  testWidgets('header mengikuti scroll dan wordmark kembali ke atas', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: KomoraDashboard(onSearch: () {}))));
    await tester.pump(const Duration(seconds: 1));
    final list = find.byType(ListView).first;
    await tester.drag(list, const Offset(0, -350));
    await tester.pump(const Duration(milliseconds: 300));
    final scrolled = tester.widget<AnimatedContainer>(find.byKey(const ValueKey('dashboard-header')));
    expect((scrolled.decoration! as BoxDecoration).color!.a, lessThan(1));
    await tester.tap(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'Komora'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    final top = tester.widget<AnimatedContainer>(find.byKey(const ValueKey('dashboard-header')));
    expect((top.decoration! as BoxDecoration).color!.a, 1);
  });
  testWidgets('indikator banner maksimal lima dan bergeser mengikuti halaman keenam', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BannerIndicators(count: 10, active: 0))));
    expect(find.byType(AnimatedContainer), findsNWidgets(5));
    expect(find.byKey(const ValueKey('banner-dot-0')), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BannerIndicators(count: 10, active: 5))));
    await tester.pumpAndSettle();
    expect(find.byType(AnimatedContainer), findsNWidgets(5));
    expect(find.byKey(const ValueKey('banner-dot-0')), findsNothing);
    expect(find.byKey(const ValueKey('banner-dot-5')), findsOneWidget);
  });
  testWidgets('tombol Baca sejajar serta label update mengikuti data sumber', (tester) async {
    const items = [
      Manga(id: 'a', title: 'Pendek', cover: '', banner: '', description: '', chapter: 8, rating: 7, status: 1),
      Manga(id: 'b', title: 'Judul komik yang jauh lebih panjang dan terbagi dua baris', cover: '', banner: '', description: '', chapter: 9, rating: 8, status: 2),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => mangaList(context, const AsyncSnapshot.withData(ConnectionState.done, items), () {}, latestUpdates: true)))));
    expect(find.text('🔥 Ch. 8'), findsOneWidget);
    expect(find.text('★ 7'), findsOneWidget);
    expect(find.text('Ongoing'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
    final buttons = find.text('Baca');
    expect(buttons, findsNWidgets(2));
    expect(tester.getTopLeft(buttons.at(0)).dy, tester.getTopLeft(buttons.at(1)).dy);
    expect(find.byType(SourceBadge), findsNothing);
  });
  test('status sumber yang tidak dikenal tidak ditebak', () {
    expect(shinigamiStatus(1), 'Ongoing');
    expect(shinigamiStatus(2), 'Complete');
    expect(shinigamiStatus(9), isNull);
  });
  testWidgets('chapter dibaca dibedakan dan tetap bisa dibuka', (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      ChapterTile(chapter: const ChapterData('1', 1, ''), finished: false, onTap: () {}),
      ChapterTile(chapter: const ChapterData('2', 2, ''), finished: true, onTap: () => opened = true),
    ]))));
    expect(find.text('Selesai dibaca'), findsOneWidget);
    final first = tester.widget<Text>(find.text('Chapter 1'));
    final second = tester.widget<Text>(find.text('Chapter 2'));
    expect(first.style!.color, isNot(second.style!.color));
    await tester.tap(find.text('Chapter 2'));
    expect(opened, isTrue);
  });
  testWidgets('chapter yang dibuka menampilkan progres walau belum selesai', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChapterTile(chapter: const ChapterData('1', 1, ''), finished: false, progress: 10, onTap: () {}))));
    expect(find.text('Sedang dibaca · 10%'), findsOneWidget);
  });
  testWidgets('sinopsis dapat dibuka dan ditutup', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 150, child: ExpandableSynopsis(text: List.filled(15, 'Cerita panjang').join(' ')))))));
    expect(find.text('Baca selengkapnya'), findsOneWidget);
    await tester.tap(find.text('Baca selengkapnya')); await tester.pump();
    expect(find.text('Tampilkan lebih sedikit'), findsOneWidget);
    await tester.ensureVisible(find.text('Tampilkan lebih sedikit')); await tester.pumpAndSettle();
    await tester.tap(find.text('Tampilkan lebih sedikit')); await tester.pump();
    expect(find.text('Baca selengkapnya'), findsOneWidget);
  });
  testWidgets('indikator banner mengikuti halaman aktif dan navigasi berpindah', (tester) async {
    int selected = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      const BannerIndicators(count: 3, active: 1),
      LiquidNavigation(selected: 0, onSelected: (value) => selected = value),
    ]))));
    expect(tester.getSize(find.byKey(const ValueKey('banner-dot-1'))).width, 24);
    expect(tester.getSize(find.byKey(const ValueKey('banner-dot-0'))).width, 12);
    await tester.tap(find.text('Jelajah'));
    expect(selected, 1);
  });
}
