import 'dart:ui' as ui;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class LiquidNavigation extends StatelessWidget {
  const LiquidNavigation({super.key, required this.selected, required this.onSelected});
  final int selected;
  final ValueChanged<int> onSelected;
  static const labels = ['Beranda', 'Jelajah', 'Pustaka', 'Pengaturan'];
  static const icons = [Icons.home_rounded, Icons.travel_explore_rounded, Icons.auto_stories_rounded, Icons.tune_rounded];
  @override Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 320);
    return Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: ClipRRect(borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: Container(height: 72,
        decoration: BoxDecoration(color: colors.surfaceContainerHigh.withValues(alpha: .70), borderRadius: BorderRadius.circular(26),
          border: Border.all(color: colors.outlineVariant)),
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth / labels.length;
          return Stack(children: [
            AnimatedPositioned(duration: duration, curve: Curves.easeInOutCubic, left: width * selected + 4, top: 5, bottom: 5, width: width - 8,
              child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: colors.primaryContainer,
                border: Border.all(color: colors.primary.withValues(alpha: .25))))),
            Row(children: [for (var i = 0; i < labels.length; i++) Expanded(child: Semantics(selected: i == selected,
              child: InkWell(onTap: () => onSelected(i), borderRadius: BorderRadius.circular(20),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  AnimatedScale(scale: i == selected ? 1.08 : 1, duration: duration,
                    child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                      Icon(icons[i], size: 25, color: i == selected ? colors.onPrimaryContainer : colors.onSurfaceVariant),
                      if (i == 0 || i == 2) Positioned(top: -4, child: CustomPaint(size: const Size(15, 6), painter: EarPainter(i == selected ? colors.onPrimaryContainer : colors.onSurfaceVariant))),
                    ])),
                  const SizedBox(height: 3),
                  Text(labels[i], maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: i == selected ? FontWeight.bold : FontWeight.w500,
                      color: i == selected ? colors.onPrimaryContainer : colors.onSurfaceVariant)),
                ]))))]),
          ]);
        }),
      ))));
  }
}

class EarPainter extends CustomPainter {
  const EarPainter(this.color); final Color color;
  @override void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.6..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(1, size.height)..lineTo(2, 1)..lineTo(6, size.height - 1)
      ..moveTo(size.width - 6, size.height - 1)..lineTo(size.width - 2, 1)..lineTo(size.width - 1, size.height);
    canvas.drawPath(path, paint);
  }
  @override bool shouldRepaint(covariant EarPainter oldDelegate) => oldDelegate.color != color;
}
