// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';
import 'package:komora/notification_history.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const comic = FavoriteComic(id: 'komik-1', title: 'Solo Leveling', cover: '', description: '');
  ChapterNotification entry(String id) => ChapterNotification(id: id, comic: comic,
    chapterLabel: 'Chapter $id', createdAt: DateTime(2026, 1, int.parse(id)));

  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('entries are distinct, newest first, and read and deletion persist', () async {
    await NotificationHistory.add(entry('1'));
    await NotificationHistory.add(entry('2'));
    await NotificationHistory.add(entry('2'));
    expect((await NotificationHistory.all()).map((item) => item.id), ['2', '1']);
    await NotificationHistory.markRead('1');
    expect((await NotificationHistory.all()).last.read, isTrue);
    await NotificationHistory.markAllRead();
    expect((await NotificationHistory.all()).every((item) => item.read), isTrue);
    await NotificationHistory.remove('2');
    expect((await NotificationHistory.all()).single.id, '1');
  });
  testWidgets('history marks entries read and swiping deletes only one', (tester) async {
    await NotificationHistory.add(entry('1'));
    await NotificationHistory.add(entry('2'));
    await tester.pumpWidget(const MaterialApp(home: NotificationHistoryPage()));
    await tester.pumpAndSettle();
    expect(find.text('Solo Leveling · Chapter 2'), findsOneWidget);
    expect(find.byIcon(Icons.menu_book), findsNWidgets(2));
    expect(find.byIcon(Icons.circle), findsNWidgets(2));
    await tester.tap(find.text('Tandai dibaca'));
    await tester.pumpAndSettle();
    expect((await NotificationHistory.all()).every((item) => item.read), isTrue);
    expect(find.byIcon(Icons.circle), findsNothing);
    await tester.drag(find.text('Solo Leveling · Chapter 2'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Solo Leveling · Chapter 2'), findsNothing);
    expect((await NotificationHistory.all()).single.id, '1');
  });
}
