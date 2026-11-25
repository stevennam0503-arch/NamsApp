import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../ocean/audit_mode_controller.dart';
import '../ocean/ocean_design_system.dart';
import '../ocean/ocean_scene_host.dart';

/// Hidden diagnostic HUD for DemoUI (`nam_lab.apk`).
///
/// Completely unmounted in Pure Art Mode; smoothly glides into view after
/// triple-tapping an empty ocean area or AppBar title so you can verify live
/// FPS, staged 0->5s draw progress, and strict single-active-scene hibernation
/// directly on your Samsung phone.
class OceanDemoTelemetryHud extends StatelessWidget {
  const OceanDemoTelemetryHud({
    super.key,
    this.activeController,
  });

  final OceanSceneController? activeController;

  @override
  Widget build(BuildContext context) {
    final audit = context.watch<AuditModeController>();
    return AuditRevealSection(
      visible: audit.isAuditVisible,
      child: ListenableBuilder(
        listenable: OceanSceneRegistry.instance,
        builder: (context, _) {
          final scenes = OceanSceneRegistry.instance.all;
          final tickingCount = OceanSceneRegistry.instance.activeTickingCount;
          return OceanGlassSurface(
            key: const Key('demo-telemetry-hud'),
            deep: true,
            borderRadius: 18,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.monitor_heart_outlined,
                      size: 16,
                      color: OceanPalette.biolumAqua,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'SOÁT LỖI ĐỒ HỌA & PIN · Đang vẽ: $tickingCount/${scenes.length}',
                        style: oceanTabularStyle(
                          Theme.of(context).textTheme.labelSmall?.copyWith(
                                letterSpacing: 0.7,
                                fontWeight: FontWeight.w700,
                              ),
                          color: OceanPalette.biolumAqua,
                        ),
                      ),
                    ),
                    GestureDetector(
                      key: const Key('demo-hud-hide-button'),
                      onTap: audit.hide,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: OceanPalette.mistSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final scene in scenes) ...[
                  _SceneTelemetryRow(scene: scene),
                  const SizedBox(height: 5),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OceanGlassPill(
                      key: const Key('demo-toggle-reduced-motion'),
                      compact: true,
                      icon: audit.reducedMotion
                          ? Icons.battery_saver_rounded
                          : Icons.waves_rounded,
                      label: audit.reducedMotion
                          ? 'Tiết kiệm pin: TĨNH (0 fps)'
                          : 'Chuyển chế độ Tĩnh (0 fps)',
                      accent: audit.reducedMotion
                          ? OceanPalette.warmAmber
                          : OceanPalette.biolumAqua,
                      onTap: () => audit.setReducedMotion(!audit.reducedMotion),
                    ),
                    if (activeController != null)
                      OceanGlassPill(
                        key: const Key('demo-replay-reveal-button'),
                        compact: true,
                        icon: Icons.replay_rounded,
                        label: 'Vẽ lại 0→5s',
                        accent: OceanPalette.sunlitCyan,
                        onTap: activeController!.resetReveal,
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SceneTelemetryRow extends StatelessWidget {
  const _SceneTelemetryRow({required this.scene});

  final OceanSceneTelemetry scene;

  @override
  Widget build(BuildContext context) {
    final (badgeText, badgeColor) = switch (scene.state) {
      OceanSceneLifecycleState.hibernated => (
          'NGỦ ĐÔNG · 0 fps',
          const Color(0xFF7B95AA),
        ),
      OceanSceneLifecycleState.staticFrame0 => (
          'FRAME 0 · 0 fps',
          const Color(0xFF8AB4CC),
        ),
      OceanSceneLifecycleState.scrollFrozen => (
          'CUỘN · 0 fps',
          OceanPalette.warmAmber,
        ),
      OceanSceneLifecycleState.idleSleep => (
          'NGHỈ SÂU · 0 fps',
          const Color(0xFF69D2E7),
        ),
      OceanSceneLifecycleState.progressiveReveal => (
          'ĐANG VẼ ${(scene.progress.overall * 100).round()}% · ${scene.targetFps} fps',
          OceanPalette.sunlitCyan,
        ),
      OceanSceneLifecycleState.steadyAmbient => (
          'HOẠT ĐỘNG · ${scene.measuredFps > 0.5 ? scene.measuredFps.round() : scene.targetFps} fps',
          OceanPalette.biolumAqua,
        ),
      OceanSceneLifecycleState.interactiveBoost => (
          'TƯƠNG TÁC · ${scene.targetFps} fps',
          OceanPalette.warmAmber,
        ),
    };

    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: badgeColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${scene.depthTier} · ${scene.sceneLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scene.isTicking
                      ? OceanPalette.foamPrimary
                      : OceanPalette.subtleTertiary,
                  fontSize: 11.5,
                ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          badgeText,
          style: oceanTabularStyle(
            Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
            color: badgeColor,
          ),
        ),
      ],
    );
  }
}
