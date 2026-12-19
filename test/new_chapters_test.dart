import 'package:flutter_test/flutter_test.dart';
import 'package:komora/new_chapters.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:komora/chapters.dart';

void main() {
  test('chapter baru tersimpan terpisah dan hanya hilang saat dibuka', () async {
    SharedPreferences.setMockInitialValues({});
    await NewChapterStore.add(const NewChapter('comic', 'a', 'Chapter 10', 10));
    await NewChapterStore.add(const NewChapter('comic', 'b', 'Chapter 11', 11));
    expect((await NewChapterStore.all()).map((item) => item.chapterId), ['b', 'a']);
    await NewChapterStore.markOpened('comic', 'a');
    expect((await NewChapterStore.all()).single.chapterId, 'b');
  });
  testWidgets('pustaka menampilkan chapter terbaru dan jumlah yang belum dibuka', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await FavoriteStore.set(const FavoriteComic(id: 'comic', title: 'Komik', cover: '', description: ''), true);
    await NewChapterStore.add(const NewChapter('comic', 'a', 'Chapter 10', 10));
    await NewChapterStore.add(const NewChapter('comic', 'b', 'Chapter 11', 11));
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Scaffold(body: FavoritesPage()))));
    await tester.pumpAndSettle();
    expect(find.text('NEW CHAPTER'), findsOneWidget);
    expect(find.text('Chapter 11'), findsOneWidget);
    expect(find.text('2 baru'), findsOneWidget);
    await NewChapterStore.markOpened('comic', 'b');
    await tester.pumpAndSettle();
    expect(find.text('Chapter 10'), findsOneWidget);
    expect(find.text('2 baru'), findsNothing);
  });
}
