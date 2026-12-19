// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:komora/main.dart';
import 'package:komora/dashboard.dart';
import 'package:komora/genres.dart';

void main() {
  testWidgets('panel genre membatalkan pilihan saat ditutup dan menerapkan saat dikonfirmasi', (tester) async {
    SharedPreferences.setMockInitialValues({});
    selectedExploreGenres.value = {};
    addTearDown(() => selectedExploreGenres.value = {});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ExplorePage())));
    await tester.pump();
    await tester.tap(find.text('Filter Genre'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Action'));
    await tester.pump();
    expect(selectedExploreGenres.value, isEmpty);
    tester.state<NavigatorState>(find.byType(Navigator)).pop(); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    expect(selectedExploreGenres.value, isEmpty);
    await tester.tap(find.text('Filter Genre')); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Action')); await tester.pump();
    await tester.tap(find.text('Terapkan')); await tester.pump(); await tester.pump(const Duration(milliseconds: 400));
    expect(selectedExploreGenres.value, {'action'});
    expect(find.text('Filter Genre · 1'), findsOneWidget);
  });
  testWidgets('pencarian Beranda membuka dan memfokuskan pencarian Jelajah', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(Komora(prefs: prefs));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(KomoraSearchBox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final search = tester.widget<TextField>(find.byType(TextField).first);
    expect(search.autofocus, isTrue);
    expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);
  });
  testWidgets('jelajah dan pilihan tema', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(Komora(prefs: prefs));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'Komora'), findsOneWidget);
    await tester.tap(find.text('Jelajah'));
    await tester.pump();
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
