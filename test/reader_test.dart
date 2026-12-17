// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/reader.dart';

void main() {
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
