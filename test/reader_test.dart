// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/reader.dart';

void main() {
  testWidgets('kunci menyembunyikan kontrol, scroll berjalan, cubit membuka kunci', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ComicReader(
      title: 'Chapter 1', pages: [Uri.parse('https://example.com/1')],
      pageBuilder: (_, _) => const SizedBox(height: 1800, child: Text('Halaman bacaan')),
    )));
    await tester.tapAt(const Offset(400, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kunci reader'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Reader terkunci. Cubit layar untuk membuka kunci.'), findsOneWidget);
    await tester.tapAt(const Offset(400, 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Kunci reader'), findsNothing);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final before = scroll.position.pixels;
    await tester.dragFrom(const Offset(400, 450), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(before));
    final first = await tester.startGesture(const Offset(200, 300), pointer: 1);
    final second = await tester.startGesture(const Offset(500, 300), pointer: 2);
    await first.moveTo(const Offset(280, 300));
    await second.moveTo(const Offset(420, 300));
    await tester.pump();
    await first.up(); await second.up();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Kunci dibuka'), findsOneWidget);
    await tester.tapAt(const Offset(400, 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Kunci reader'), findsOneWidget);
  });
  testWidgets('panah reader membuka detail komik', (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(home: ComicReader(
      title: 'Chapter 1', pages: const [], onOpenComic: () => opened = true,
    )));
    await tester.tap(find.text('Tidak ada halaman untuk chapter ini.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Detail komik'));
    expect(opened, isTrue);
  });
  testWidgets('chapter kosong dan pilihan mode baca', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ComicReader(title: 'Chapter', pages: []),
      ),
    );
    expect(find.text('Tidak ada halaman untuk chapter ini.'), findsOneWidget);
    expect(find.byTooltip('Mode baca'), findsNothing);
    expect(find.text('Tandai selesai'), findsNothing);
    await tester.tap(find.text('Tidak ada halaman untuk chapter ini.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mode baca'));
    await tester.pumpAndSettle();
    expect(find.text('Gulir vertikal'), findsOneWidget);
    expect(find.text('Kiri ke kanan'), findsOneWidget);
    await tester.tap(find.text('Kanan ke kiri'));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada halaman untuk chapter ini.'), findsOneWidget);
    await tester.tap(find.text('Tidak ada halaman untuk chapter ini.'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mode baca'), findsNothing);
  });
}
