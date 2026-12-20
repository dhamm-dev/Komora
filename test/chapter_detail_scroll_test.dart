// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('daftar WEBTOON panjang tetap bergerak dua arah dan mempertahankan posisi', (tester) async {
    SharedPreferences.setMockInitialValues({'motion_enabled': false});
    final chapters = List.generate(500, (i) => ChapterData(
      'webtoon:https://www.webtoons.com/id/example/ep/viewer?title_no=1&episode_no=${500 - i}',
      500 - i, 'Episode ${500 - i}', releaseText: i.isEven ? '20 Des 2026' : null));
    await ReadingStore.save(ReadingRecord(id: 'webtoon:example', title: 'Contoh', cover: '',
      chapterId: chapters[250].id, chapterLabel: chapters[250].label, page: 0,
      finished: {for (var i = 0; i < chapters.length; i += 3) chapters[i].id}));
    await tester.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(disableAnimations: true),
      child: ChapterListPage(id: 'webtoon:example', title: 'Contoh', cover: '', description: '',
        chapterLoader: (_) async => chapters,
        detailsLoader: (_) async => <String, dynamic>{}))));
    await tester.pumpAndSettle();
    final scroll = find.byKey(const ValueKey('chapter-detail-scroll'));
    final position = tester.state<ScrollableState>(find.descendant(of: scroll, matching: find.byType(Scrollable)).first).position;
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Unduh')).onPressed, isNotNull);
    expect(find.byType(ChapterTile, skipOffstage: false).evaluate().length, lessThan(30));
    position.jumpTo(position.maxScrollExtent * .5);
    await tester.pumpAndSettle();
    final middle = position.pixels;
    await tester.drag(scroll, const Offset(0, 350));
    await tester.pumpAndSettle();
    final towardTop = position.pixels;
    expect(towardTop, lessThan(middle - 100));
    readingChanges.value++;
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(towardTop, 1));
    await tester.drag(scroll, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(towardTop + 100));
    for (var i = 0; i < 5; i++) {
      final before = position.pixels;
      await tester.drag(scroll, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(position.pixels, lessThan(before - 100));
    }
    expect(find.byType(ChapterTile, skipOffstage: false).evaluate().length, lessThan(30));
    expect(tester.takeException(), isNull);
  });
}
