import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// Shared cache for lightweight WebP photographic ocean plates and compiled
/// GLSL [ui.FragmentProgram] shaders used across all 6 tiers of
/// *The Acoustic Abyss*.
///
/// Keeping decoded `ui.Image` plates and compiled programs cached avoids GPU
/// re-upload or shader compilation hitches when diving between ocean depths.
abstract final class OceanArtAssets {
  static const String abyssalWreckPlate = 'assets/ocean/abyssal_wreck.webp';
  static const String greatBlueHolePlate = 'assets/ocean/great_blue_hole.webp';
  static const String pelagicSunbeamsPlate =
      'assets/ocean/pelagic_sunbeams.webp';
  static const String solitaryDolphinPlate =
      'assets/ocean/solitary_dolphin.webp';
  static const String bioluminescentShorePlate =
      'assets/ocean/bioluminescent_shore.webp';

  static const String abyssalWreckShader = 'shaders/abyssal_shipwreck.frag';
  static const String greatBlueHoleShader = 'shaders/great_blue_hole.frag';
  static const String pelagicSunbeamsShader = 'shaders/pelagic_sunbeams.frag';
  static const String swimmingDolphinShader = 'shaders/swimming_dolphin.frag';
  static const String bioluminescentLyricsShader =
      'shaders/bioluminescent_lyrics.frag';
  static const String bioluminescentTideShader =
      'shaders/bioluminescent_tide.frag';

  static final Map<String, ui.Image> _imageCache = <String, ui.Image>{};
  static final Map<String, Future<ui.Image?>> _pendingImages =
      <String, Future<ui.Image?>>{};

  static final Map<String, ui.FragmentProgram> _programCache =
      <String, ui.FragmentProgram>{};
  static final Map<String, Future<ui.FragmentProgram?>> _pendingPrograms =
      <String, Future<ui.FragmentProgram?>>{};

  /// Synchronously returns a previously decoded plate if already warm.
  static ui.Image? cachedPlate(String assetPath) => _imageCache[assetPath];

  /// Synchronously returns a previously compiled shader program if warm.
  static ui.FragmentProgram? cachedProgram(String shaderPath) =>
      _programCache[shaderPath];

  /// Decodes and caches a photographic art plate asset cleanly.
  static Future<ui.Image?> loadPlate(String assetPath) {
    final cached = _imageCache[assetPath];
    if (cached != null) return Future<ui.Image?>.value(cached);
    return _pendingImages.putIfAbsent(assetPath, () async {
      try {
        final data = await rootBundle.load(assetPath);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        try {
          final frame = await codec.getNextFrame();
          _imageCache[assetPath] = frame.image;
          return frame.image;
        } finally {
          codec.dispose();
        }
      } on Object {
        return null;
      } finally {
        unawaited(_pendingImages.remove(assetPath));
      }
    });
  }

  /// Compiles and caches a Flutter GLSL FragmentProgram asset cleanly.
  static Future<ui.FragmentProgram?> loadProgram(String shaderPath) {
    final cached = _programCache[shaderPath];
    if (cached != null) return Future<ui.FragmentProgram?>.value(cached);
    return _pendingPrograms.putIfAbsent(shaderPath, () async {
      try {
        final program = await ui.FragmentProgram.fromAsset(shaderPath);
        _programCache[shaderPath] = program;
        return program;
      } on Object {
        return null;
      } finally {
        unawaited(_pendingPrograms.remove(shaderPath));
      }
    });
  }

  /// Computes a normalized `(offsetX, offsetY, scaleX, scaleY)` rectangle for
  /// distortion-free `BoxFit.cover` sampling inside a GLSL fragment shader.
  ///
  /// [verticalBias] ranges from `-1.0` (align top) through `0.0` (center) to
  /// `1.0` (align bottom) when cropping vertically on wider viewports.
  static ({double ox, double oy, double sx, double sy}) computeCoverUvRect(
    Size viewport,
    int imageWidth,
    int imageHeight, {
    double verticalBias = 0.0,
  }) {
    if (viewport.width <= 0 ||
        viewport.height <= 0 ||
        imageWidth <= 0 ||
        imageHeight <= 0) {
      return (ox: 0.0, oy: 0.0, sx: 1.0, sy: 1.0);
    }
    final vAspect = viewport.width / viewport.height;
    final iAspect = imageWidth / imageHeight;
    if (vAspect > iAspect) {
      final sy = (iAspect / vAspect).clamp(0.05, 1.0);
      final bias01 = ((verticalBias + 1.0) * 0.5).clamp(0.0, 1.0);
      final oy = (1.0 - sy) * bias01;
      return (ox: 0.0, oy: oy, sx: 1.0, sy: sy);
    }
    final sx = (vAspect / iAspect).clamp(0.05, 1.0);
    final ox = (1.0 - sx) * 0.5;
    return (ox: ox, oy: 0.0, sx: sx, sy: 1.0);
  }

  @visibleForTesting
  static void clearCacheForTest() {
    for (final img in _imageCache.values) {
      img.dispose();
    }
    _imageCache.clear();
    _pendingImages.clear();
    _programCache.clear();
    _pendingPrograms.clear();
  }
}
