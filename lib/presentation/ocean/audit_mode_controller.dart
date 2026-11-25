import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import 'ocean_design_system.dart';

/// Session-scoped controller for the secret "Triple-Tap Management & Audit"
/// overlay across all NamsApp screens.
///
/// Always starts in Pure Art Mode (`isAuditVisible == false`) on fresh app
/// launch. Triple-tapping an empty ocean area or AppBar title smoothly fades
/// in management / debugging controls and holds them visible until triple-tapped
/// again (or manually dismissed).
class AuditModeController extends ChangeNotifier {
  bool _visible = false;
  bool _reducedMotion = false;

  bool get isAuditVisible => _visible;

  /// "Chế độ Tối giản Tiết kiệm Pin": keeps pre-baked ocean depth artwork at
  /// 0 fps (replaces legacy white Light Mode).
  bool get reducedMotion => _reducedMotion;

  void toggle() {
    _visible = !_visible;
    notifyListeners();
  }

  void show() {
    if (_visible) return;
    _visible = true;
    notifyListeners();
  }

  void hide() {
    if (!_visible) return;
    _visible = false;
    notifyListeners();
  }

  void setReducedMotion(bool enabled) {
    if (_reducedMotion == enabled) return;
    _reducedMotion = enabled;
    notifyListeners();
  }
}

/// Tracks 3 consecutive taps within [window] and [maxDriftPixels] to toggle
/// [AuditModeController] without ever interfering with single-tap water
/// ripples, buttons, sliders, or song rows.
class TripleTapSequenceTracker {
  TripleTapSequenceTracker({
    this.window = const Duration(milliseconds: 650),
    this.maxDriftPixels = 48.0,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration window;
  final double maxDriftPixels;
  final DateTime Function() _clock;

  final List<({DateTime time, Offset position})> _taps = [];

  /// Registers a tap at [position]. Returns `true` strictly on the 3rd valid
  /// consecutive tap and resets the sequence immediately.
  bool registerTap(Offset position) {
    final now = _clock();
    _taps.removeWhere((entry) => now.difference(entry.time) > window);
    if (_taps.isNotEmpty) {
      final anchor = _taps.first.position;
      if ((position - anchor).distance > maxDriftPixels) {
        _taps
          ..clear()
          ..add((time: now, position: position));
        return false;
      }
    }
    _taps.add((time: now, position: position));
    if (_taps.length >= 3) {
      _taps.clear();
      return true;
    }
    return false;
  }

  void reset() => _taps.clear();
}

/// Wraps an empty ocean backdrop or AppBar title so 3 rapid taps toggle
/// [AuditModeController].
///
/// Interactive child widgets above this zone win the gesture arena normally, so
/// rapid button taps (play/next/rows) will never trigger Audit Mode by mistake.
class OceanTripleTapZone extends StatefulWidget {
  const OceanTripleTapZone({
    super.key,
    required this.child,
    this.onSingleTap,
    this.behavior = HitTestBehavior.translucent,
    this.controller,
  });

  final Widget child;
  final ValueChanged<TapUpDetails>? onSingleTap;
  final HitTestBehavior behavior;

  /// Optional explicit controller; defaults to `context.read<AuditModeController>()`.
  final AuditModeController? controller;

  @override
  State<OceanTripleTapZone> createState() => _OceanTripleTapZoneState();
}

class _OceanTripleTapZoneState extends State<OceanTripleTapZone> {
  final TripleTapSequenceTracker _tracker = TripleTapSequenceTracker();

  void _handleTapUp(TapUpDetails details) {
    widget.onSingleTap?.call(details);
    if (_tracker.registerTap(details.globalPosition)) {
      final controller =
          widget.controller ?? context.read<AuditModeController>();
      HapticFeedback.lightImpact();
      controller.toggle();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: widget.behavior,
        onTapUp: _handleTapUp,
        child: widget.child,
      );
}

/// Gradually reveals or hides management/audit widgets when [AuditModeController]
/// toggles, unmounting children completely when hidden (`0` rebuild cost in
/// Pure Art Mode).
class AuditRevealSection extends StatelessWidget {
  const AuditRevealSection({
    super.key,
    required this.child,
    this.visible,
    this.duration = const Duration(milliseconds: 380),
    this.axisAlignment = -1.0,
  });

  final Widget child;

  /// Optional explicit visibility override; defaults to watching
  /// [AuditModeController.isAuditVisible].
  final bool? visible;

  final Duration duration;
  final double axisAlignment;

  @override
  Widget build(BuildContext context) {
    final shown = visible ??
        context.select<AuditModeController, bool>((c) => c.isAuditVisible);
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment(0, axisAlignment),
      child: AnimatedSwitcher(
        duration: duration,
        reverseDuration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (widget, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.06),
              end: Offset.zero,
            ).animate(animation),
            child: widget,
          ),
        ),
        child: shown
            ? KeyedSubtree(
                key: const ValueKey('audit-revealed'),
                child: child,
              )
            : const SizedBox.shrink(key: ValueKey('audit-hidden')),
      ),
    );
  }
}

/// Subtle luminous pill displayed only while Audit Mode is active so the user
/// always knows management controls are revealed and can dismiss cleanly.
class AuditModeStatusPill extends StatelessWidget {
  const AuditModeStatusPill({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AuditModeController>();
    return AuditRevealSection(
      visible: controller.isAuditVisible,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Align(
          alignment: Alignment.center,
          child: OceanGlassPill(
            key: const Key('audit-mode-status-pill'),
            icon: Icons.visibility_outlined,
            label: label ?? 'Quản lý & Soát lỗi · Chạm 3 lần để ẩn',
            accent: OceanPalette.biolumAqua,
            compact: true,
            onTap: controller.hide,
          ),
        ),
      ),
    );
  }
}
