part of 'ocean_eye_demo_background.dart';

class _PendingCoralEyeLoad {
  late Future<_CoralEyeTextures> future;
  int waiters = 0;
}

class _CoralEyeTextures {
  _CoralEyeTextures({
    required this.scene,
    required this.atlas,
    required this.moteAtlas,
    required this.sceneWidth,
    required this.sceneHeight,
    this.overlay,
  });

  final ui.Image scene;
  final ui.Image atlas;
  final ui.Image moteAtlas;
  final int sceneWidth;
  final int sceneHeight;
  final ui.Image? overlay;
  bool _cached = false;
  int _activeRefs = 0;
  bool _disposed = false;

  void retain() {
    _activeRefs++;
  }

  void release() {
    if (_activeRefs > 0) _activeRefs--;
    if (_activeRefs == 0 && !_cached) {
      dispose();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    scene.dispose();
    overlay?.dispose();
    atlas.dispose();
    moteAtlas.dispose();
  }

  static const List<Color> _fadeColors = [
    Colors.white,
    Colors.white,
    Color(0x00FFFFFF),
  ];

  static final Map<(String, bool), _CoralEyeTextures> _cache = {};
  static final Map<(String, bool), _PendingCoralEyeLoad> _pending = {};
  static int _cacheGeneration = 0;
  static int debugBakeCount = 0;

  static _CoralEyeTextures? retainCached((String, bool) key) {
    final cached = _cache[key];
    if (cached == null) return null;
    cached.retain();
    return cached;
  }

  static Future<_CoralEyeTextures> acquire({
    required String asset,
    bool bakeVideoOverlay = false,
  }) async {
    final key = (asset, bakeVideoOverlay);
    final cached = retainCached(key);
    if (cached != null) return cached;
    final generation = _cacheGeneration;
    final pending = _pending.putIfAbsent(key, () {
      final entry = _PendingCoralEyeLoad();
      entry.future = _loadAndStore(key, generation, entry);
      return entry;
    });
    pending.waiters++;
    return pending.future;
  }

  static Future<_CoralEyeTextures> _loadAndStore(
    (String, bool) key,
    int generation,
    _PendingCoralEyeLoad entry,
  ) async {
    try {
      final textures = await load(
        asset: key.$1,
        bakeVideoOverlay: key.$2,
      );
      textures._activeRefs += entry.waiters;
      if (generation == _cacheGeneration) {
        final previous = _cache[key];
        if (previous != null && !identical(previous, textures)) {
          previous._cached = false;
          if (previous._activeRefs <= 0) {
            previous.dispose();
          }
        }
        textures._cached = true;
        _cache[key] = textures;
      } else if (textures._activeRefs <= 0) {
        textures.dispose();
      }
      return textures;
    } finally {
      if (identical(_pending[key], entry)) {
        _pending.remove(key);
      }
    }
  }

  static void evictUnused() {
    final keys = _cache.keys.toList(growable: false);
    for (final key in keys) {
      final cached = _cache[key];
      if (cached != null && cached._activeRefs <= 0) {
        _cache.remove(key);
        cached._cached = false;
        cached.dispose();
      }
    }
  }

  static void clearCache() {
    _cacheGeneration++;
    for (final textures in _cache.values) {
      textures._cached = false;
      if (textures._activeRefs <= 0) {
        textures.dispose();
      }
    }
    _cache.clear();
    _pending.clear();
    debugBakeCount = 0;
  }

  static Future<_CoralEyeTextures> load({
    required String asset,
    bool bakeVideoOverlay = false,
  }) async {
    debugBakeCount++;
    final atlas = await _bakeAtlas();
    final moteAtlas = await _bakeMoteAtlas();
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        final frame = await codec.getNextFrame();
        final source = frame.image;
        try {
          final scene = await _bakeScene(source);
          ui.Image? overlay;
          if (bakeVideoOverlay) {
            try {
              overlay = await _bakeOverlay(scene.width, scene.height);
            } on Object {
              scene.dispose();
              rethrow;
            }
          }
          return _CoralEyeTextures(
            scene: scene,
            atlas: atlas,
            moteAtlas: moteAtlas,
            sceneWidth: scene.width,
            sceneHeight: scene.height,
            overlay: overlay,
          );
        } finally {
          source.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on Object {
      atlas.dispose();
      moteAtlas.dispose();
      rethrow;
    }
  }

  static Future<ui.Image> _bakeScene(ui.Image source) async {
    final targetW = source.width > 1280 ? 1280 : source.width;
    final targetH = (source.height * targetW / source.width).round();
    final w = targetW.toDouble();
    final h = targetH.toDouble();
    final full = Rect.fromLTWH(0, 0, w, h);
    final srcRect = Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);
    canvas.drawImageRect(
      source,
      srcRect,
      full,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _ellipseShader(
          Offset(w / 2, h / 2),
          w / 2,
          h / 2,
          _fadeColors,
          const [0.0, 0.93, 1.0],
        ),
    );

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(targetW, targetH);
    } finally {
      picture.dispose();
    }
  }

  static Future<ui.Image> _bakeOverlay(int width, int height) async {
    final targetWidth = (width / 2).round().clamp(1, width);
    final targetHeight = (height / 2).round().clamp(1, height);
    final w = targetWidth.toDouble();
    final h = targetHeight.toDouble();
    final full = Rect.fromLTWH(0, 0, w, h);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, full);
    canvas.saveLayer(full, Paint());
    canvas.drawRect(
      full,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          const [Color(0xFF061B32), Color(0xFF05162A)],
        ),
    );
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _ellipseShader(
          Offset(w / 2, h / 2),
          w / 2,
          h / 2,
          const [Color(0x00FFFFFF), Color(0x00FFFFFF), Colors.white],
          const [0.0, 0.93, 1.0],
        ),
    );
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(targetWidth, targetHeight);
    } finally {
      picture.dispose();
    }
  }

  static ui.Shader _ellipseShader(
    Offset c,
    double a,
    double b,
    List<Color> colors,
    List<double> stops,
  ) {
    final matrix = Matrix4.fromList(<double>[
      a, 0.0, 0.0, 0.0, //
      0.0, b, 0.0, 0.0, //
      0.0, 0.0, 1.0, 0.0, //
      c.dx, c.dy, 0.0, 1.0,
    ]);
    return ui.Gradient.radial(
      Offset.zero,
      1.0,
      colors,
      stops,
      TileMode.clamp,
      matrix.storage,
    );
  }

  /// Atlas 2 tầng chiều sâu trong 1 texture 2048x256 duy nhất:
  /// - Hàng 0 (y = 0..128): cá lớp gần/trung sắc nét với viền chàm dịu, vảy ánh bạc.
  /// - Hàng 1 (y = 128..256): cá lớp sâu hòa sắc xanh nước biển, bỏ viền đen gắt.
  static Future<ui.Image> _bakeAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 2048, 256));

    for (var frame = 0; frame < 8; frame++) {
      final phase = (frame / 8.0) * math.pi * 2.0;

      canvas.save();
      canvas.translate(frame * 256.0, 0);
      canvas.scale(1.6, 1.6);
      _drawFishFrame(canvas, phase, deepLayer: false);
      canvas.restore();

      canvas.save();
      canvas.translate(frame * 256.0, 128.0);
      canvas.scale(1.6, 1.6);
      _drawFishFrame(canvas, phase, deepLayer: true);
      canvas.restore();
    }

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2048, 256);
    } finally {
      picture.dispose();
    }
  }

  /// Atlas 256x128 nướng 1 lần cho toàn bộ quầng phát quang & hạt bụi nước:
  /// - Ô 0 (0..128): quầng radial mềm thuần trắng để nhuộm màu bằng drawRawAtlas (thay cho hàng chục Gradient.radial mỗi frame).
  /// - Ô 1 (128..256): lõi điểm sáng mềm nét cho hạt bụi nước, đốm san hô và phù du.
  static Future<ui.Image> _bakeMoteAtlas() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 256, 128));
    const haloCenter = Offset(64, 64);
    canvas.drawCircle(
      haloCenter,
      48.0,
      Paint()
        ..shader = ui.Gradient.radial(
          haloCenter,
          48.0,
          const [
            Color(0xFFFFFFFF),
            Color(0x5AFFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    const coreCenter = Offset(192, 64);
    canvas.drawCircle(
      coreCenter,
      48.0,
      Paint()
        ..shader = ui.Gradient.radial(
          coreCenter,
          48.0,
          const [
            Color(0xFFFFFFFF),
            Color(0xF2FFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0.0, 0.74, 1.0],
        ),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(256, 128);
    } finally {
      picture.dispose();
    }
  }

  static void _drawFishFrame(
    Canvas canvas,
    double phase, {
    required bool deepLayer,
  }) {
    const noseX = 142.0;
    const bodyLen = 96.0;
    const steps = 16;

    double waveY(double t) =>
        40.0 + math.sin(phase - t * 4.2) * (0.06 + 0.94 * t * t) * 7.8;

    double halfW(double t) {
      if (t < 0.28) return math.sin((t / 0.28) * (math.pi * 0.5)) * 9.4;
      final u = (t - 0.28) / 0.72;
      return 9.4 * math.pow(1.0 - u, 1.35) + 1.3;
    }

    final pedX = noseX - bodyLen;
    final pedY = waveY(1.0);
    final tailTipX = pedX - 26.0;
    final tailNotchX = pedX - 11.0;
    final tailY = waveY(1.25);
    final tail = Path()
      ..moveTo(pedX + 5.0, pedY - 2.0)
      ..quadraticBezierTo(pedX - 9.0, tailY - 10.5, tailTipX, tailY - 14.5)
      ..quadraticBezierTo(pedX - 13.5, tailY - 4.8, tailNotchX, tailY)
      ..quadraticBezierTo(pedX - 13.5, tailY + 4.8, tailTipX, tailY + 14.5)
      ..quadraticBezierTo(pedX - 9.0, tailY + 10.5, pedX + 5.0, pedY + 2.0)
      ..close();
    canvas.drawPath(
      tail,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(pedX, tailY),
          Offset(tailTipX, tailY),
          deepLayer
              ? const [Color(0xB81E5D84), Color(0x96327BA4)]
              : const [Color(0xE01A557B), Color(0xC2327BA4)],
        ),
    );
    if (!deepLayer) {
      canvas.drawPath(
        tail,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95
          ..color = const Color(0x88082840),
      );
    }

    final dorsalStartY = waveY(0.38) - halfW(0.38) + 1.2;
    final dorsalMidY = waveY(0.50) - halfW(0.50) - 8.2;
    final dorsalEndY = waveY(0.60) - halfW(0.60) + 1.2;
    final dorsalFin = Path()
      ..moveTo(noseX - 0.38 * bodyLen, dorsalStartY)
      ..quadraticBezierTo(
        noseX - 0.50 * bodyLen,
        dorsalMidY,
        noseX - 0.60 * bodyLen,
        dorsalEndY,
      )
      ..close();
    canvas.drawPath(
      dorsalFin,
      Paint()
        ..color = deepLayer ? const Color(0xA8246A92) : const Color(0xD8246890),
    );
    if (!deepLayer) {
      canvas.drawPath(
        dorsalFin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = const Color(0x7C082840),
      );
    }

    final analStartY = waveY(0.62) + halfW(0.62) - 1.0;
    final analMidY = waveY(0.71) + halfW(0.71) + 5.2;
    final analEndY = waveY(0.78) + halfW(0.78) - 0.8;
    final analFin = Path()
      ..moveTo(noseX - 0.62 * bodyLen, analStartY)
      ..quadraticBezierTo(
        noseX - 0.71 * bodyLen,
        analMidY,
        noseX - 0.78 * bodyLen,
        analEndY,
      )
      ..close();
    canvas.drawPath(
      analFin,
      Paint()
        ..color = deepLayer ? const Color(0x90347EA4) : const Color(0xC03880A6),
    );

    final body = Path()..moveTo(noseX, waveY(0.0));
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      body.lineTo(noseX - t * bodyLen, waveY(t) - halfW(t));
    }
    for (var i = steps; i >= 1; i--) {
      final t = i / steps;
      body.lineTo(noseX - t * bodyLen, waveY(t) + halfW(t));
    }
    body.close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(94, 30),
          const Offset(94, 50),
          deepLayer
              ? const [
                  Color(0xCC165A86),
                  Color(0xD62E7EA8),
                  Color(0xDC6EBAD8),
                  Color(0xE29AD6EA),
                  Color(0xCC2C7098),
                ]
              : const [
                  Color(0xFF175B87),
                  Color(0xFF338BB8),
                  Color(0xFFB4E4F4),
                  Color(0xFFF2FCFF),
                  Color(0xFF478CAE),
                ],
          const [0.0, 0.30, 0.48, 0.78, 1.0],
        ),
    );

    final stripePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = deepLayer ? 1.3 : 1.55
      ..strokeCap = StrokeCap.round
      ..color = deepLayer ? const Color(0x360C3654) : const Color(0x6E0A2B45);
    for (var s = 0; s < 6; s++) {
      final t = 0.22 + s * 0.095;
      final sx = noseX - t * bodyLen;
      final sy = waveY(t);
      final hw = halfW(t);
      canvas.drawLine(
        Offset(sx, sy - hw * 0.86),
        Offset(sx - 4.2, sy - hw * 0.06),
        stripePaint,
      );
    }

    if (!deepLayer) {
      final gillX = noseX - 23.0;
      final gillY = waveY(0.24);
      final gillPath = Path()
        ..moveTo(gillX, gillY - 3.5)
        ..quadraticBezierTo(gillX - 4.0, gillY + 0.8, gillX - 2.6, gillY + 4.8);
      canvas.drawPath(
        gillPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x980A2D48),
      );
    }

    final finY = waveY(0.30);
    final pecFin = Path()
      ..moveTo(noseX - 0.24 * bodyLen, finY + 2.2)
      ..quadraticBezierTo(
        noseX - 0.36 * bodyLen,
        finY + 13.0,
        noseX - 0.44 * bodyLen,
        finY + 8.0,
      )
      ..quadraticBezierTo(
        noseX - 0.34 * bodyLen,
        finY + 5.2,
        noseX - 0.24 * bodyLen,
        finY + 2.2,
      )
      ..close();
    canvas.drawPath(
      pecFin,
      Paint()
        ..color = deepLayer ? const Color(0x883D84A8) : const Color(0xC64D92B4),
    );
    if (!deepLayer) {
      canvas.drawPath(
        pecFin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85
          ..color = const Color(0x70082840),
      );
    }

    final sheen = Path()
      ..moveTo(noseX - 11.0, waveY(0.12) - 2.2)
      ..quadraticBezierTo(
        noseX - 44.0,
        waveY(0.46) - 4.0,
        noseX - 74.0,
        waveY(0.78) - 1.4,
      );
    canvas.drawPath(
      sheen,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = deepLayer ? 1.15 : 1.55
        ..strokeCap = StrokeCap.round
        ..color = deepLayer ? const Color(0x52B4EAFA) : const Color(0xBCEEFAFF),
    );

    // Viền thân mềm hòa sắc đại dương (lớp sâu gần như không có viền đen gắt).
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = deepLayer ? 0.85 : 1.15
        ..color = deepLayer ? const Color(0x380B3B5C) : const Color(0xA407243A),
    );

    final eyeCenter = Offset(noseX - 11.5, waveY(0.11) - 1.6);
    if (deepLayer) {
      canvas.drawCircle(
        eyeCenter,
        2.1,
        Paint()..color = const Color(0x7A092C44),
      );
    } else {
      canvas.drawCircle(
        eyeCenter,
        3.0,
        Paint()..color = const Color(0xE8D8F2FF),
      );
      canvas.drawCircle(
        eyeCenter,
        1.85,
        Paint()..color = const Color(0xE6051A2C),
      );
      canvas.drawCircle(
        eyeCenter + const Offset(0.65, -0.65),
        0.80,
        Paint()..color = Colors.white,
      );
    }
  }
}
