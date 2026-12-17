// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/liquid_nav.dart';

void main() {
  testWidgets('indikator navigasi bergerak saat tab dipilih', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LiquidNavigation(selected: 0, onSelected: _ignore))));
    final start = tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned)).left!;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LiquidNavigation(selected: 2, onSelected: _ignore))));
    await tester.pump(const Duration(milliseconds: 160));
    final indicator = find.descendant(of: find.byType(AnimatedPositioned), matching: find.byType(DecoratedBox)).first;
    final middle = tester.getTopLeft(indicator).dx;
    await tester.pump(const Duration(milliseconds: 200));
    final end = tester.getTopLeft(indicator).dx;
    expect(end, greaterThan(middle));
    expect(end, greaterThan(start));
  });
  testWidgets('pengurangan gerakan menghapus durasi transisi', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: true),
      child: Scaffold(body: LiquidNavigation(selected: 1, onSelected: _ignore)))));
    expect(tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned)).duration, Duration.zero);
  });
}
void _ignore(int value) {}
