import 'package:flutter_test/flutter_test.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:komora/notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('riwayat notifikasi hanya memuat data yang valid', () {
    final entries = ChapterNotification.parse('[{"id":"a","title":"Komik","chapter":"Chapter 4","time":123},{"id":3}]');
    expect(entries.length, 1);
    expect(entries.single.chapter, 'Chapter 4');
    expect(ChapterNotification.parse('bukan json'), isEmpty);
  });
  testWidgets('notifikasi membuka detail favorit dan dapat dibersihkan', (tester) async {
    SharedPreferences.setMockInitialValues({'favorites_v1': '[{"id":"a","title":"Komik","cover":"","description":""}]'});
    var cleared = false;
    const channel = MethodChannel('dev.dhamm.komora/updates');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'notificationEvents': return cleared ? '[]' : '[{"id":"a","title":"Komik","chapter":"Chapter 4","time":123}]';
        case 'notificationsEnabled': return true;
        case 'clearNotificationEvents': cleared = true; return null;
        default: return null;
      }
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ChapterNotificationsPage()));
    await tester.pump();
    expect(find.text('Chapter 4 sudah tersedia'), findsOneWidget);
    await tester.tap(find.text('Komik')); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Detail komik'), findsOneWidget);
    await tester.pageBack(); await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hapus riwayat notifikasi')); await tester.pumpAndSettle();
    expect(find.text('Belum ada notifikasi chapter baru.'), findsOneWidget);
  });
}
