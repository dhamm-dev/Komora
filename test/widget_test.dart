// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:komora/main.dart';

void main() {
  testWidgets('aplikasi langsung membuka beranda tanpa video', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(Komora(prefs: prefs));
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Ketuk untuk melewati'), findsNothing);
  });
  testWidgets('jelajah dan pilihan tema', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(Komora(prefs: prefs));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'Komora'), findsOneWidget);
    await tester.tap(find.text('Jelajah'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cari judul komik'), findsOneWidget);
    await tester.tap(find.text('Pengaturan'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Gelap'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gelap'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(prefs.getString('theme'), 'dark');
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });
}
