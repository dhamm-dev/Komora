// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/mora_loading.dart';
import 'package:komora/chapters.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('pose Mora mengikuti tab pustaka yang kosong', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: true), child: Scaffold(body: FavoritesPage()),
    )));
    await tester.pumpAndSettle();
    bool hasAsset(String name) => tester.widgetList<Image>(find.byType(Image))
      .any((image) => image.image is AssetImage && (image.image as AssetImage).assetName == name);
    expect(hasAsset('assets/mora_favorite_kosong.webp'), isTrue);
    await tester.tap(find.text('Riwayat')); await tester.pumpAndSettle();
    expect(hasAsset('assets/mora_riwayat_kosong.webp'), isTrue);
    await tester.tap(find.text('Unduhan')); await tester.pumpAndSettle();
    expect(hasAsset('assets/mora_unduhan_kosong.webp'), isTrue);
  });
  testWidgets('loading Mora tetap diam ketika animasi dikurangi', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(disableAnimations: true), child: Scaffold(body: MoraLoading()),
    )));
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, 'assets/mora_loading.webp');
    expect(find.bySemanticsLabel('Memuat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
