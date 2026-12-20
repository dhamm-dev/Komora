// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/genres.dart';

Manga comic(String id, String title) => Manga(id: id, title: title, cover: '', banner: '', description: '');

void main() {
  setUp(() => selectedExploreGenres.value = {});
  tearDown(() => selectedExploreGenres.value = {});

  testWidgets('kegagalan KomikIndo tidak menyembunyikan sumber lain dan retry melanjutkan halaman masing-masing', (tester) async {
    final shiniCalls = <int>[];
    var indoCalls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExplorePage(
      shinigamiLoader: (page, _, _) async {
        shiniCalls.add(page);
        return List.generate(24, (i) => comic('shini-$page-$i', 'Shini $page-$i'));
      },
      komikindoLoader: (_, _, _) async {
        indoCalls++;
        if (indoCalls == 1) throw StateError('sumber sedang gagal');
        return [comic('komikindo:/komik/a/', 'KomikIndo A')];
      },
      webtoonLoader: (_, _, _) async => [],
    ))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Shini 1-0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Coba lagi'), 500, scrollable: find.byType(Scrollable).first);
    expect(find.text('Sebagian sumber gagal dimuat. Coba lagi.'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(shiniCalls, [1, 2]);
    expect(indoCalls, 2);
    expect(find.text('Sebagian sumber gagal dimuat. Coba lagi.'), findsNothing);
  });

  testWidgets('memilih KomikIndo hanya meminta sumber KomikIndo', (tester) async {
    var shini = 0, indo = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExplorePage(
      shinigamiLoader: (_, _, _) async { shini++; return []; },
      komikindoLoader: (_, _, _) async { indo++; return []; },
      webtoonLoader: (_, _, _) async => [],
    ))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo), (1, 1));
    expect(find.widgetWithText(ChoiceChip, 'Komiku'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'KomikIndo'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo), (1, 2));
  });
  testWidgets('memilih WEBTOON hanya meminta sumber WEBTOON', (tester) async {
    var shini = 0, indo = 0, webtoon = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExplorePage(
      shinigamiLoader: (_, _, _) async { shini++; return []; },
      komikindoLoader: (_, _, _) async { indo++; return []; },
      webtoonLoader: (_, _, _) async { webtoon++; return []; },
    ))));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo, webtoon), (1, 1, 1));
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'WEBTOON'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'WEBTOON'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect((shini, indo, webtoon), (1, 1, 2));
  });
}
