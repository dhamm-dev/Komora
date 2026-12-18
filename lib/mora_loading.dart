// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class MoraLoading extends StatefulWidget {
  const MoraLoading({super.key, this.size = 68, this.color});
  final double size;
  final Color? color;
  @override State<MoraLoading> createState() => _MoraLoadingState();
}

class _MoraLoadingState extends State<MoraLoading> with SingleTickerProviderStateMixin {
  late final AnimationController animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  @override void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.valuesOf(context).enabled) {
      animation.stop();
    } else if (!animation.isAnimating) {
      animation.repeat();
    }
  }
  @override void dispose() { animation.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Semantics(label: 'Memuat', child: Column(mainAxisSize: MainAxisSize.min, children: [
    Image.asset('assets/mora_loading.webp', width: widget.size, height: widget.size, excludeFromSemantics: true),
    const SizedBox(height: 3),
    AnimatedBuilder(animation: animation, builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 3; i++) Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(shape: BoxShape.circle, color: (widget.color ?? Theme.of(context).colorScheme.primary)
          .withValues(alpha: MediaQuery.disableAnimationsOf(context) ? .8 : ((animation.value * 3).floor() == i ? 1 : .3)))),
    ])),
  ]));
}
