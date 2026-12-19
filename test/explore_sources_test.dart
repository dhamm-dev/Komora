// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/genres.dart';

Manga comic(String id, String title) => Manga(id: id, title: title, cover: '', banner: '', description: '');

void main() {
  setUp(() => selectedExploreGenres.value = {});
  tearDown(() => selectedExploreGenres.value = {});

  testWidgets('kegagalan Komiku tidak menyembunyikan sumber lain dan retry melanjutkan halaman masing-masing', (tester) async {
    final shiniCalls = <int>[];
    var komikuCalls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExplorePage(
      shinigamiLoader: (page, _, _) async {
        shiniCalls.add(page);
        return List.generate(24, (i) => comic('shini-$page-$i', 'Shini $page-$i'));
      },
      komikindoLoader: (_, _, _) async => [],
      komikuLoader: (_, _, _) async {
        komikuCalls++;
        if (komikuCalls == 1) throw StateError('sumber sedang gagal');
        return [comic('komiku:/manga/a/', 'Komiku A')];
      },
    ))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Shini 1-0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Coba lagi'), 500, scrollable: find.byType(Scrollable).first);
    expect(find.text('Sebagian sumber gagal dimuat. Coba lagi.'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(shiniCalls, [1, 2]);
    expect(komikuCalls, 2);
    expect(find.text('Sebagian sumber gagal dimuat. Coba lagi.'), findsNothing);
  });

  testWidgets('memilih Komiku hanya meminta sumber Komiku', (tester) async {
    var shini = 0, indo = 0, komiku = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExplorePage(
      shinigamiLoader: (_, _, _) async { shini++; return []; },
      komikindoLoader: (_, _, _) async { indo++; return []; },
      komikuLoader: (_, _, _) async { komiku++; return []; },
    ))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo, komiku), (1, 1, 1));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Komiku'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo, komiku), (1, 1, 2));
  });
}
