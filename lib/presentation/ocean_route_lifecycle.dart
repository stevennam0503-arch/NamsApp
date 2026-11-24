import 'package:flutter/material.dart';

/// Seamless ocean-depth page route used when gliding between ocean screens
/// (Home <-> Now Playing <-> Underwater Dolphin Queue).
///
/// Uses a liquid crossfade with a subtle vertical depth drift so switching
/// screens feels continuous while keeping frame cost minimal during the
/// transition.
class OceanDepthPageRoute<T> extends PageRouteBuilder<T> {
  OceanDepthPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 240),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final fade = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final slide = Tween<Offset>(
              begin: const Offset(0, 0.035),
              end: Offset.zero,
            ).animate(fade);
            return FadeTransition(
              opacity: fade,
              child: SlideTransition(
                position: slide,
                child: child,
              ),
            );
          },
        );
}
