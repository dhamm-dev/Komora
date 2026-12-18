// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/liquid_nav.dart';

void main() {
  testWidgets('chapter menampilkan waktu relatif sumber', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChapterTile(
      chapter: const ChapterData('1', 1, '', releaseText: '2 jam yang lalu'), finished: false, onTap: () {},
    ))));
    expect(find.text('2 jam yang lalu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('tanggal chapter ditampilkan di kanan tanpa meluap', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChapterTile(
      chapter: ChapterData('1', 1, 'Judul chapter yang sangat panjang agar terpotong', releaseDate: DateTime(2026, 12, 14)),
      finished: false, onTap: () {},
    ))));
    expect(find.text('Sen, 14 Des 2026'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Sen, 14 Des 2026')).dx, greaterThan(tester.getTopLeft(find.textContaining('Judul chapter')).dx));
    expect(tester.takeException(), isNull);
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
