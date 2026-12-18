// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class KomoraPageTransitions extends PageTransitionsBuilder {
  const KomoraPageTransitions();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final faded = FadeTransition(opacity: curved, child: child);
    if (route.settings.name == '/reader') return faded;
    return SlideTransition(position: Tween(begin: const Offset(.06, 0), end: Offset.zero).animate(curved), child: faded);
  }
}
