part of 'ocean_eye_demo_background.dart';

class _OceanSurfaceAndBoatPainter extends CustomPainter {
  _OceanSurfaceAndBoatPainter({
    required this.moteAtlas,
    required this.swirlCenter,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image moteAtlas;
  final Offset swirlCenter;
  final _DemoSimulation simulation;

  final Paint _fillPaint = Paint()..isAntiAlias = true;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  final Paint _atmoPaint = Paint()..filterQuality = FilterQuality.low;

  final Path _bladePath = Path();
  final Path _oarPath = Path();
  final Path _boatPath = Path();
  final Path _shimmerPath = Path();
  final Float32List _boatPts = Float32List(24);

  Size _cachedBoatSize = Size.zero;
  ui.Shader? _outerMistShader;
  ui.Shader? _midRefractionShader;
  ui.Shader? _coreHullShader;
  ui.Shader? _innerKeelShader;
  ui.Shader? _sunRimTopShader;
  ui.Shader? _waterShimmerShader;

  void _ensureBoatShaders(Size size, double halfW, double boatH, double s) {
    if (_cachedBoatSize == size && _outerMistShader != null) return;
    _cachedBoatSize = size;
    _outerMistShader = ui.Gradient.radial(
      Offset(-halfW * 0.10, 1.2 * s),
      halfW * 1.25,
      const [
        Color(0x30031426),
        Color(0x1605213A),
        Color(0x0005213A),
      ],
      const [0.0, 0.58, 1.0],
    );
    _midRefractionShader = ui.Gradient.linear(
      Offset(-halfW, boatH * 0.6),
      Offset(halfW, -boatH * 0.5),
      const [
        Color(0x4E031424),
        Color(0x4007253F),
        Color(0x260E4266),
      ],
      const [0.0, 0.55, 1.0],
    );
    _coreHullShader = ui.Gradient.linear(
      Offset(-halfW, boatH * 0.55),
      Offset(halfW, -boatH * 0.45),
      const [
        Color(0xC8031222),
        Color(0xB807243D),
        Color(0x940F4062),
      ],
      const [0.0, 0.56, 1.0],
    );
    _innerKeelShader = ui.Gradient.linear(
      Offset(-halfW * 0.7, 0),
      Offset(halfW * 0.7, 0),
      const [
        Color(0x54010A14),
        Color(0x4202101E),
        Color(0x20051E34),
      ],
      const [0.0, 0.55, 1.0],
    );
    _sunRimTopShader = ui.Gradient.linear(
      Offset(-halfW * 0.15, -boatH * 0.48),
      Offset(halfW * 0.88, -boatH * 0.24),
      const [
        Color(0x00A4F0FF),
        Color(0x76C8F8FF),
        Color(0x9CE8FEFF),
        Color(0x00E8FEFF),
      ],
      const [0.0, 0.35, 0.78, 1.0],
    );
    _waterShimmerShader = ui.Gradient.linear(
      Offset(-halfW * 0.6, boatH * 0.68),
      Offset(halfW * 0.75, boatH * 0.48),
      const [
        Color(0x008EE6F8),
        Color(0x46B8F4FF),
        Color(0x66DCF9FF),
        Color(0x00DCF9FF),
      ],
      const [0.0, 0.35, 0.75, 1.0],
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    simulation.ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final t = simulation.time;

    _drawSeabedDepthDetails(canvas, size, s, t);
    _drawFloatingBoat(canvas, size, s, t);
  }

  void _drawSeabedDepthDetails(
    Canvas canvas,
    Size size,
    double s,
    double t,
  ) {
    final w = size.width;
    final h = size.height;

    // 1. 6 lá rong biển mảnh đung đưa khẽ ở 2 mép rạn san hô đáy trái và đáy phải (gộp 1 Path).
    const bladePositions = [0.055, 0.082, 0.11, 0.89, 0.918, 0.945];
    _bladePath.reset();
    for (var i = 0; i < bladePositions.length; i++) {
      final bx = w * bladePositions[i];
      final by = h * (0.96 - (i % 3) * 0.03);
      final bladeH = (16.0 + (i % 2) * 7.0) * s;
      final sway = math.sin(t * 0.95 + i * 1.4) * 5.0 * s;
      _bladePath
        ..moveTo(bx, by)
        ..quadraticBezierTo(
          bx + sway * 0.45,
          by - bladeH * 0.55,
          bx + sway,
          by - bladeH,
        );
    }
    _strokePaint
      ..shader = null
      ..strokeWidth = 1.5 * s
      ..color = const Color(0x52083A52);
    canvas.drawPath(_bladePath, _strokePaint);

    // 2. Toàn bộ 32 hạt bụi nước + 14 đốm phát quang san hô + 28 phù du sinh học
    // vẽ trong ĐÚNG 1 lệnh drawRawAtlas (xóa bỏ 14..42 Gradient.radial/frame).
    canvas.drawRawAtlas(
      moteAtlas,
      simulation.atmoTransforms,
      simulation.atmoRects,
      simulation.atmoColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atmoPaint,
    );
  }

  /// Tạo đường biên bóng đáy thuyền đã uốn khúc xạ mềm theo sóng nước mặt trên
  /// dùng lại bộ đệm [_boatPts] & [_boatPath] (0 cấp phát List/Path mỗi frame).
  Path _fillRefractedBoatPath(
    double halfW,
    double boatH,
    double s,
    double t, {
    double scaleX = 1.0,
    double scaleY = 1.0,
    double shiftX = 0.0,
    double shiftY = 0.0,
    double phaseShift = 0.0,
    double wobbleAmp = 1.0,
  }) {
    const basePts = <(double, double)>[
      (-1.08, -0.24),
      (-0.78, 0.24),
      (-0.34, 0.56),
      (0.16, 0.62),
      (0.62, 0.50),
      (0.86, 0.36),
      (0.92, -0.02),
      (0.86, -0.34),
      (0.54, -0.44),
      (0.06, -0.44),
      (-0.46, -0.36),
      (-0.84, -0.28),
    ];

    const n = 12;
    final sxW = halfW * scaleX;
    final syH = boatH * scaleY;
    for (var i = 0; i < n; i++) {
      final bx = basePts[i].$1;
      final by = basePts[i].$2;
      final w1 = math.sin(t * 2.15 + bx * 4.4 + by * 3.0 + phaseShift);
      final w2 = math.cos(t * 3.35 - bx * 6.8 + phaseShift * 1.4) * 0.45;
      final dx = (w1 * 0.85 + w2 * 0.55) * s * wobbleAmp;
      final dy = (w1 * 0.58 - w2 * 0.38) * s * wobbleAmp;
      _boatPts[i * 2] = bx * sxW + shiftX + dx;
      _boatPts[i * 2 + 1] = by * syH + shiftY + dy;
    }

    _boatPath.reset();
    final startMidX = (_boatPts[(n - 1) * 2] + _boatPts[0]) * 0.5;
    final startMidY = (_boatPts[(n - 1) * 2 + 1] + _boatPts[1]) * 0.5;
    _boatPath.moveTo(startMidX, startMidY);
    for (var i = 0; i < n; i++) {
      final px = _boatPts[i * 2];
      final py = _boatPts[i * 2 + 1];
      final next = (i + 1) % n;
      final nx = _boatPts[next * 2];
      final ny = _boatPts[next * 2 + 1];
      _boatPath.quadraticBezierTo(px, py, (px + nx) * 0.5, (py + ny) * 0.5);
    }
    _boatPath.close();
    return _boatPath;
  }

  void _drawFloatingBoat(Canvas canvas, Size size, double s, double t) {
    final boatW = size.width * 0.20;
    final halfW = boatW * 0.5;
    final boatH = 11.2 * s;
    final bx = simulation.boatX;
    final by = simulation.boatY;

    _ensureBoatShaders(size, halfW, boatH, s);

    canvas.save();
    canvas.translate(bx, by);
    canvas.rotate(simulation.boatAngle);

    // 1. Bóng khúc xạ mềm phía trên mặt nước của mái chèo gác mạn trái bị sóng bẻ nhẹ.
    final waveShearA = math.sin(t * 2.3 + 0.5) * 1.1 * s;
    final waveShearB = math.cos(t * 3.1 - 0.8) * 0.9 * s;
    _fillPaint.shader = null;

    _oarPath
      ..reset()
      ..moveTo(-halfW * 0.14, -boatH * 0.30)
      ..quadraticBezierTo(
        -halfW * 0.30 + waveShearA * 0.6,
        -boatH * 0.62,
        -halfW * 0.52 + waveShearB,
        -boatH * 0.90,
      )
      ..quadraticBezierTo(
        -halfW * 0.60 + waveShearB,
        -boatH * 0.98,
        -halfW * 0.50 + waveShearB,
        -boatH * 1.02,
      )
      ..quadraticBezierTo(
        -halfW * 0.36 + waveShearA * 0.4,
        -boatH * 0.84,
        -halfW * 0.06,
        -boatH * 0.34,
      )
      ..close();
    _fillPaint.color = const Color(0x2E041A2E);
    canvas.drawPath(_oarPath, _fillPaint);
    canvas.save();
    canvas.translate(0.5 * s, 0.4 * s);
    _fillPaint.color = const Color(0x46031424);
    canvas.drawPath(_oarPath, _fillPaint);
    canvas.restore();

    // 2. Các lớp bóng khúc xạ mềm xếp chồng theo mặt nước cho thân đáy thuyền gỗ (dùng shader cache).
    _fillPaint
      ..color = Colors.white
      ..shader = _outerMistShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.16,
        scaleY: 1.38,
        shiftX: -2.0 * s,
        shiftY: 1.6 * s,
        phaseShift: 0.7,
        wobbleAmp: 1.30,
      ),
      _fillPaint,
    );

    _fillPaint.shader = _midRefractionShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.07,
        scaleY: 1.16,
        shiftX: -0.9 * s,
        shiftY: 0.8 * s,
        phaseShift: 1.6,
        wobbleAmp: 1.05,
      ),
      _fillPaint,
    );

    // 3. Thân bóng đáy thuyền chính mờ biên, đậm phía khuất sáng (trái) và dịu ánh nước phía mặt trời (phải).
    _fillPaint.shader = _coreHullShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 1.0,
        scaleY: 1.0,
        phaseShift: 0.0,
        wobbleAmp: 0.85,
      ),
      _fillPaint,
    );

    // 4. Lõi bóng sống đáy sâu mờ bên trong tạo khối 3D mềm.
    _fillPaint.shader = _innerKeelShader;
    canvas.drawPath(
      _fillRefractedBoatPath(
        halfW,
        boatH,
        s,
        t,
        scaleX: 0.72,
        scaleY: 0.42,
        shiftX: -0.7 * s,
        shiftY: 0.35 * s,
        phaseShift: 2.3,
        wobbleAmp: 0.60,
      ),
      _fillPaint,
    );
    _fillPaint.shader = null;

    // 5. Vài vệt sáng khúc xạ đứt đoạn lăn tăn dọc mép mạn phía hướng mặt trời (góc trên-phải).
    final wShift = math.sin(t * 2.2) * 2.0 * s;
    final wWave = math.cos(t * 2.8) * 0.75 * s;

    _shimmerPath
      ..reset()
      ..moveTo(-halfW * 0.15 + wShift * 0.4, -boatH * 0.42 + wWave)
      ..quadraticBezierTo(
        halfW * 0.42 + wShift * 0.3,
        -boatH * 0.48 - wWave * 0.8,
        halfW * 0.86,
        -boatH * 0.28 + wWave * 0.5,
      );
    _strokePaint
      ..strokeWidth = 1.35 * s
      ..color = Colors.white
      ..shader = _sunRimTopShader;
    canvas.drawPath(_shimmerPath, _strokePaint);

    _shimmerPath
      ..reset()
      ..moveTo(-halfW * 0.62 - wShift * 0.3, boatH * 0.58 - wWave)
      ..quadraticBezierTo(
        halfW * 0.08 + wShift * 0.4,
        boatH * 0.76 + wWave,
        halfW * 0.74 + wShift * 0.2,
        boatH * 0.48 - wWave * 0.5,
      );
    _strokePaint
      ..strokeWidth = 1.0 * s
      ..shader = _waterShimmerShader;
    canvas.drawPath(_shimmerPath, _strokePaint);
    _strokePaint.shader = null;

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OceanSurfaceAndBoatPainter oldDelegate) =>
      oldDelegate.moteAtlas != moteAtlas ||
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.simulation != simulation;
}

class _DemoSchoolAtlasPainter extends CustomPainter {
  _DemoSchoolAtlasPainter({
    required this.atlas,
    required this.simulation,
    required this.swirlCenter,
    required this.eyeCenter,
    required this.eyeRadiusY,
    required this.irisRadiusFactor,
    required this.clockwise,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _DemoSimulation simulation;
  final Offset swirlCenter;
  final Offset eyeCenter;
  final double eyeRadiusY;
  final double irisRadiusFactor;
  final bool clockwise;
  final Paint _atlasPaint = Paint()..filterQuality = FilterQuality.medium;
  final Paint _ripplePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || simulation.fishCount == 0) return;
    simulation.ensureFishInitialized(
      size,
      swirlCenter: swirlCenter,
      eyeCenter: eyeCenter,
      eyeRadiusY: eyeRadiusY,
      irisRadiusFactor: irisRadiusFactor,
      clockwise: clockwise,
    );
    if (simulation.isScattering) {
      final elapsed = simulation.scatterElapsed;
      if (elapsed >= 0.0 && elapsed < 0.35) {
        final t = (elapsed / 0.35).clamp(0.0, 1.0);
        final rippleAlpha = ((1.0 - t) * 0.26).clamp(0.0, 1.0);
        _ripplePaint.color =
            const Color(0xFF8AEFFF).withValues(alpha: rippleAlpha);
        canvas.drawCircle(
          Offset(simulation.tapX, simulation.tapY),
          8.0 + t * 90.0,
          _ripplePaint,
        );
      }
    }
    canvas.drawRawAtlas(
      atlas,
      simulation.bgFishTransforms,
      simulation.bgFishRects,
      simulation.bgFishColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atlasPaint,
    );
    canvas.drawRawAtlas(
      atlas,
      simulation.fishTransforms,
      simulation.fishRects,
      simulation.fishColors,
      BlendMode.modulate,
      Offset.zero & size,
      _atlasPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DemoSchoolAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas ||
      oldDelegate.simulation != simulation ||
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.eyeCenter != eyeCenter ||
      oldDelegate.eyeRadiusY != eyeRadiusY ||
      oldDelegate.irisRadiusFactor != irisRadiusFactor ||
      oldDelegate.clockwise != clockwise;
}

class _HookAndTrashPainter extends CustomPainter {
  _HookAndTrashPainter({
    required this.swirlCenter,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Offset swirlCenter;
  final _DemoSimulation simulation;

  final Paint _linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  final Paint _fillPaint = Paint()..isAntiAlias = true;
  final Paint _ripplePaint = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final Path _linePath = Path();
  final Path _bagPath = Path();
  static final Path _hookPath = Path()
    ..moveTo(0.0, 0.0)
    ..lineTo(0.0, 6.4)
    ..cubicTo(0.0, 10.6, 5.6, 10.6, 5.6, 6.2)
    ..lineTo(5.6, 3.8)
    ..lineTo(4.1, 5.3);
  static final Path _glintPath = Path()
    ..moveTo(0.25, 0.8)
    ..lineTo(0.25, 5.8);

  // 8 shader cục bộ tĩnh cho bịch nilon (0 cấp phát Shader/List/saveLayer mỗi frame;
  // độ mờ & ánh nắng điều biến trực tiếp qua Paint.color alpha của Skia/Impeller).
  static final ui.Shader _bagHandleLeftShader = ui.Gradient.linear(
    const Offset(2.0, -7.0),
    const Offset(-9.0, 0.0),
    const [
      Color.fromRGBO(196, 240, 252, 0.22),
      Color.fromRGBO(94, 174, 208, 0.08),
    ],
  );
  static final ui.Shader _bagHandleRightShader = ui.Gradient.linear(
    const Offset(6.0, -7.0),
    const Offset(0.0, -2.0),
    const [
      Color.fromRGBO(224, 248, 255, 0.28),
      Color.fromRGBO(110, 188, 220, 0.10),
    ],
  );
  static final ui.Shader _bagOuterShader = ui.Gradient.linear(
    const Offset(8.5, -5.0),
    const Offset(-9.5, 12.5),
    const [
      Color.fromRGBO(226, 250, 255, 0.38),
      Color.fromRGBO(136, 214, 240, 0.14),
      Color.fromRGBO(82, 166, 206, 0.16),
      Color.fromRGBO(28, 94, 138, 0.24),
    ],
    const [0.0, 0.38, 0.72, 1.0],
  );
  static final ui.Shader _bagInnerLeftShader = ui.Gradient.linear(
    const Offset(4.5, -3.0),
    const Offset(-5.5, 10.5),
    const [
      Color.fromRGBO(236, 252, 255, 0.26),
      Color.fromRGBO(114, 198, 230, 0.08),
      Color.fromRGBO(20, 74, 114, 0.18),
    ],
    const [0.0, 0.52, 1.0],
  );
  static final ui.Shader _bagInnerRightShader = ui.Gradient.linear(
    const Offset(7.5, -2.5),
    const Offset(1.0, 9.5),
    const [
      Color.fromRGBO(240, 253, 255, 0.32),
      Color.fromRGBO(140, 218, 244, 0.05),
    ],
  );
  static final ui.Shader _bagFresnelTopShader = ui.Gradient.linear(
    const Offset(0.5, -4.0),
    const Offset(8.4, 4.2),
    const [
      Color.fromRGBO(216, 248, 255, 0.0),
      Color.fromRGBO(244, 254, 255, 0.62),
      Color.fromRGBO(202, 244, 255, 0.32),
      Color.fromRGBO(196, 242, 255, 0.0),
    ],
    const [0.0, 0.38, 0.78, 1.0],
  );
  static final ui.Shader _bagFresnelMidShader = ui.Gradient.linear(
    const Offset(2.4, -1.6),
    const Offset(2.8, 7.8),
    const [
      Color.fromRGBO(232, 252, 255, 0.0),
      Color.fromRGBO(244, 254, 255, 0.48),
      Color.fromRGBO(176, 232, 250, 0.0),
    ],
    const [0.0, 0.45, 1.0],
  );
  static final ui.Shader _bagFresnelBottomShader = ui.Gradient.linear(
    const Offset(1.2, 11.4),
    const Offset(7.6, 8.2),
    const [
      Color.fromRGBO(186, 236, 252, 0.0),
      Color.fromRGBO(214, 246, 255, 0.24),
      Color.fromRGBO(214, 246, 255, 0.0),
    ],
    const [0.0, 0.55, 1.0],
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    simulation.ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);

    final tipX = simulation.lineX[_DemoSimulation.lineNodeCount - 1];
    final tipY = simulation.lineY[_DemoSimulation.lineNodeCount - 1];
    final hookEye = Offset(tipX, tipY);

    if (simulation.snagRipple >= 0.0 && simulation.snagRipple <= 1.0) {
      final sr = simulation.snagRipple;
      _ripplePaint
        ..strokeWidth = 1.15 * s
        ..color = Color.fromRGBO(155, 244, 255, (1.0 - sr) * 0.42);
      canvas.drawCircle(
        Offset(tipX + 2.5 * s, tipY + 5.5 * s),
        (4.0 + sr * 26.0) * s,
        _ripplePaint,
      );
    }

    if (simulation.hookAlpha > 0.01) {
      _drawVerletLineAndHook(
        canvas,
        hookEye: hookEye,
        hookTilt: simulation.hookAngle,
        scale: s,
        alpha: simulation.hookAlpha,
      );
    }

    if (simulation.trashActive &&
        simulation.trashPhase == _DemoPhase.trashReelUp &&
        simulation.bagAlpha > 0.05) {
      final p = simulation.trashProgress.clamp(0.0, 1.0);
      final fade = (p > 0.56 ? 1.0 - (p - 0.56) / 0.30 : 1.0).clamp(0.0, 1.0);
      for (var b = 0; b < 4; b++) {
        final bx = simulation.bagX +
            math.sin(simulation.time * 4.5 + b * 1.8) * 3.8 * s;
        final by = simulation.bagY + (b + 1) * 4.8 * s;
        _fillPaint.color = Color.fromRGBO(196, 242, 255, 0.24 * fade);
        canvas.drawCircle(Offset(bx, by), (0.75 + b * 0.18) * s, _fillPaint);
      }
    }

    if (simulation.trashActive && simulation.bagAlpha > 0.01) {
      _drawTranslucentFluidBag(
        canvas,
        sceneSize: size,
        scale: s,
      );
    }
  }

  void _drawVerletLineAndHook(
    Canvas canvas, {
    required Offset hookEye,
    required double hookTilt,
    required double scale,
    required double alpha,
  }) {
    final lx = simulation.lineX;
    final ly = simulation.lineY;
    _linePath
      ..reset()
      ..moveTo(lx[0], ly[0]);
    for (var i = 1; i < _DemoSimulation.lineNodeCount - 1; i++) {
      final midX = (lx[i] + lx[i + 1]) * 0.5;
      final midY = (ly[i] + ly[i + 1]) * 0.5;
      _linePath.quadraticBezierTo(lx[i], ly[i], midX, midY);
    }
    _linePath.lineTo(
      lx[_DemoSimulation.lineNodeCount - 1],
      ly[_DemoSimulation.lineNodeCount - 1],
    );

    _linePaint
      ..strokeWidth = 0.9 * scale
      ..color = Color.fromRGBO(4, 24, 42, 0.12 * alpha);
    canvas.drawPath(_linePath, _linePaint);

    _linePaint
      ..strokeWidth = 0.50 * scale
      ..color = Color.fromRGBO(186, 238, 252, 0.36 * alpha);
    canvas.drawPath(_linePath, _linePaint);

    final sunGlint = 0.45 + 0.55 * math.sin(simulation.time * 1.85);
    canvas.save();
    canvas.translate(hookEye.dx, hookEye.dy);
    canvas.rotate(hookTilt);
    canvas.scale(scale, scale);

    _fillPaint.shader = null;
    _fillPaint.color = Color.fromRGBO(124, 182, 210, 0.72 * alpha);
    canvas.drawOval(const Rect.fromLTWH(-1.0, -2.5, 2.0, 1.6), _fillPaint);
    _strokePaint
      ..shader = null
      ..strokeWidth = 0.45
      ..color = Color.fromRGBO(5, 26, 44, 0.42 * alpha);
    canvas.drawOval(const Rect.fromLTWH(-1.0, -2.5, 2.0, 1.6), _strokePaint);

    _strokePaint
      ..strokeWidth = 1.35
      ..color = Color.fromRGBO(4, 24, 40, 0.42 * alpha);
    canvas.drawPath(_hookPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.92
      ..color = Color.fromRGBO(168, 220, 240, 0.80 * alpha);
    canvas.drawPath(_hookPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.42
      ..color = Color.fromRGBO(234, 252, 255, (0.48 + 0.36 * sunGlint) * alpha);
    canvas.drawPath(_glintPath, _strokePaint);

    _strokePaint
      ..strokeWidth = 0.75
      ..color = Color.fromRGBO(8, 34, 54, 0.48 * alpha);
    canvas.drawCircle(Offset.zero, 1.05, _strokePaint);
    _fillPaint.color = Color.fromRGBO(190, 232, 248, 0.78 * alpha);
    canvas.drawCircle(Offset.zero, 0.56, _fillPaint);

    canvas.restore();
  }

  /// Bịch nilon trong mờ bất đối xứng mềm rũ như sứa, bỏ nét viền cứng khép kín
  /// và chỉ bắt sáng nhẹ trên các nếp gấp hướng về nguồn nắng góc trên-phải.
  void _drawTranslucentFluidBag(
    Canvas canvas, {
    required Size sceneSize,
    required double scale,
  }) {
    final alpha = simulation.bagAlpha.clamp(0.0, 1.0);
    final s = scale;
    final sx = simulation.bagSkirtLagX / math.max(s, 0.01);
    final sy = simulation.bagSkirtLagY / math.max(s, 0.01);
    final hx = simulation.bagHandleLagX / math.max(s, 0.01);
    final hy = simulation.bagHandleLagY / math.max(s, 0.01);
    final stretch = simulation.bagStretch.clamp(0.90, 1.35);
    final invStretch = 1.0 / math.sqrt(stretch);

    final nx = simulation.bagX / math.max(sceneSize.width, 1.0);
    final ny = simulation.bagY / math.max(sceneSize.height, 1.0);
    final dxSun = (nx - 0.695) * 1.15;
    final dySun = (ny - 0.07) * 1.15;
    final sunProx = (1.0 - math.sqrt(dxSun * dxSun + dySun * dySun) * 0.85)
        .clamp(0.42, 1.0);

    final ph = simulation.bagBillowPhase;
    final r1 = math.sin(ph) * 1.9;
    final r2 = math.cos(ph * 1.35 + 0.9) * 1.6;
    final r3 = math.sin(ph * 0.78 + 2.2) * 1.7;
    final snagged = simulation.trashPhase == _DemoPhase.trashSnag ||
        simulation.trashPhase == _DemoPhase.trashReelUp;
    final pinch = snagged ? 0.50 : 1.0;

    canvas.save();
    canvas.translate(simulation.bagX, simulation.bagY);
    canvas.rotate(simulation.bagAngle);
    canvas.scale(s * 1.18 * invStretch, s * 1.18 * stretch);

    // 1. Hai quai nilon mềm rũ bất đối xứng xuôi theo dòng nước (tái sử dụng _bagPath & shader tĩnh, 0 cấp phát).
    final fillAlpha =
        (alpha * (0.72 + 0.28 * sunProx) * 255.0).round().clamp(0, 255);
    final glintAlpha = (alpha * sunProx * 255.0).round().clamp(0, 255);
    _fillPaint.color = Color.fromARGB(fillAlpha, 255, 255, 255);
    _bagPath
      ..reset()
      ..moveTo(-2.6 * pinch, -3.6)
      ..cubicTo(
        -5.8 + hx * 1.2 + r2 * 0.4,
        -6.8 + hy * 0.8,
        -9.2 + hx * 1.6 + r1 * 0.5,
        -4.2 + hy * 0.9,
        -6.6 + hx * 1.1 + r3 * 0.4,
        -0.8 + hy * 0.5,
      )
      ..quadraticBezierTo(
        -4.8 + hx * 0.5,
        -2.6 + hy * 0.3,
        -1.2 * pinch,
        -3.8,
      )
      ..close();
    _fillPaint.shader = _bagHandleLeftShader;
    canvas.drawPath(_bagPath, _fillPaint);

    _bagPath
      ..reset()
      ..moveTo(0.8 * pinch, -4.0)
      ..cubicTo(
        3.2 + hx * 0.6 + r1 * 0.3,
        -7.4 + hy * 0.7,
        6.4 + hx * 0.9 - r2 * 0.4,
        -6.2 + hy * 0.6,
        5.2 + hx * 0.7 + r3 * 0.3,
        -2.8 + hy * 0.4,
      )
      ..quadraticBezierTo(3.4 + hx * 0.3, -4.2, 2.2 * pinch, -3.2)
      ..close();
    _fillPaint.shader = _bagHandleRightShader;
    canvas.drawPath(_bagPath, _fillPaint);

    // 2. Màng nilon ngoài phồng rũ bất đối xứng như tán sứa trôi trong nước.
    _bagPath
      ..reset()
      ..moveTo(-3.4 * pinch, -3.8)
      ..cubicTo(
        -8.4 + r1 + sx * 0.32,
        -0.4 + sy * 0.25,
        -10.6 + sx * 0.72 - r2,
        6.0 + sy * 0.68,
        -7.4 + sx * 1.05 + r3 * 0.7,
        11.6 + sy * 0.96,
      )
      ..cubicTo(
        -4.2 + sx * 0.85,
        13.8 + sy * 1.08 + r2 * 0.4,
        -1.0 + sx * 0.75 + r1 * 0.5,
        9.8 + sy * 0.86,
        2.2 + sx * 0.82 - r3 * 0.5,
        12.4 + sy * 1.02,
      )
      ..cubicTo(
        6.4 + sx * 0.92 + r2 * 0.5,
        13.2 + sy * 0.92,
        9.4 + sx * 0.58 + r1 * 0.5,
        6.8 + sy * 0.55,
        8.2 + sx * 0.26 - r2 * 0.3,
        0.6 + sy * 0.22,
      )
      ..cubicTo(
        7.2 + sx * 0.14,
        -2.6 + hy * 0.2,
        3.8 * pinch,
        -4.4,
        0.4 * pinch,
        -4.0,
      )
      ..quadraticBezierTo(-1.6 * pinch, -3.5, -3.4 * pinch, -3.8)
      ..close();

    // Sáng nhẹ ở mép trên-phải (hướng mặt trời), trong suốt ở giữa, tối dịu ở góc dưới-trái.
    _fillPaint.shader = _bagOuterShader;
    canvas.drawPath(_bagPath, _fillPaint);

    // 3. Lớp màng gập chồng bất đối xứng bên trong (hiệu ứng hai lớp nilon mỏng đè lên nhau).
    _bagPath
      ..reset()
      ..moveTo(-1.2 * pinch, -3.0)
      ..cubicTo(
        -5.4 + sx * 0.42 + r2 * 0.5,
        1.2 + sy * 0.32,
        -6.2 + sx * 0.78 - r1 * 0.4,
        7.8 + sy * 0.76,
        -2.6 + sx * 0.88 + r3 * 0.4,
        10.4 + sy * 0.90,
      )
      ..cubicTo(
        1.6 + sx * 0.65,
        9.4 + sy * 0.72,
        4.2 + sx * 0.45 + r2 * 0.4,
        5.0 + sy * 0.45,
        3.6 + sx * 0.18,
        -1.2 + sy * 0.12,
      )
      ..close();
    _fillPaint.shader = _bagInnerLeftShader;
    canvas.drawPath(_bagPath, _fillPaint);

    _bagPath
      ..reset()
      ..moveTo(1.8 * pinch, -3.4)
      ..cubicTo(
        6.4 + sx * 0.30 + r1 * 0.4,
        -0.6 + sy * 0.20,
        7.6 + sx * 0.58 - r3 * 0.4,
        5.8 + sy * 0.58,
        4.4 + sx * 0.76 + r2 * 0.4,
        10.2 + sy * 0.88,
      )
      ..cubicTo(
        2.0 + sx * 0.52,
        7.6 + sy * 0.62,
        1.4 + sx * 0.28,
        2.6 + sy * 0.24,
        1.8 * pinch,
        -3.4,
      )
      ..close();
    _fillPaint.shader = _bagInnerRightShader;
    canvas.drawPath(_bagPath, _fillPaint);
    _fillPaint.shader = null;

    // 4. Vệt sáng khúc xạ mở (open Fresnel arcs) chỉ bắt sáng ở mặt hướng về góc trên-phải.
    _bagPath
      ..reset()
      ..moveTo(0.8 * pinch, -3.9)
      ..cubicTo(
        4.6 + sx * 0.14,
        -3.8 + hy * 0.15,
        7.4 + sx * 0.22 - r2 * 0.25,
        -1.2 + sy * 0.18,
        8.2 + sx * 0.34 + r1 * 0.35,
        3.6 + sy * 0.38,
      );
    _strokePaint
      ..strokeWidth = 1.15
      ..color = Color.fromARGB(glintAlpha, 255, 255, 255)
      ..shader = _bagFresnelTopShader;
    canvas.drawPath(_bagPath, _strokePaint);

    _bagPath
      ..reset()
      ..moveTo(2.4 + sx * 0.10, -1.6)
      ..quadraticBezierTo(
        4.4 + sx * 0.35 + r1 * 0.35,
        2.8 + sy * 0.32,
        2.8 + sx * 0.62 - r2 * 0.3,
        7.8 + sy * 0.68,
      );
    _strokePaint
      ..strokeWidth = 0.88
      ..shader = _bagFresnelMidShader;
    canvas.drawPath(_bagPath, _strokePaint);

    _bagPath
      ..reset()
      ..moveTo(1.2 + sx * 0.72, 11.4 + sy * 0.94)
      ..quadraticBezierTo(
        5.2 + sx * 0.85 + r2 * 0.4,
        12.4 + sy * 0.96,
        7.6 + sx * 0.62 + r1 * 0.4,
        8.2 + sy * 0.64,
      );
    _strokePaint
      ..strokeWidth = 0.65
      ..shader = _bagFresnelBottomShader;
    canvas.drawPath(_bagPath, _strokePaint);
    _strokePaint.shader = null;

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HookAndTrashPainter oldDelegate) =>
      oldDelegate.swirlCenter != swirlCenter ||
      oldDelegate.simulation != simulation;
}

class _DemoBubbleAtlasPainter extends CustomPainter {
  _DemoBubbleAtlasPainter({
    required this.atlas,
    required this.simulation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image atlas;
  final _DemoSimulation simulation;
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || simulation.bubbleCount == 0) return;
    simulation.ensureBubblesInitialized(size);
    canvas.drawRawAtlas(
      atlas,
      simulation.bubbleTransforms,
      simulation.bubbleRects,
      simulation.bubbleColors,
      BlendMode.modulate,
      Offset.zero & size,
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DemoBubbleAtlasPainter oldDelegate) =>
      oldDelegate.atlas != atlas || oldDelegate.simulation != simulation;
}

class _DemoBlinkPainter extends CustomPainter {
  _DemoBlinkPainter({
    required this.size,
    required this.center,
    required this.radiusY,
    required this.backdropTop,
    required this.backdropHeight,
    required this.openness,
  })  : _lidPaint = Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(0, -backdropTop),
            Offset(0, backdropHeight - backdropTop),
            _demoOceanBackdropColors,
            const [0.0, 0.5, 1.0],
          ),
        _wideShadowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.018
          ..color = const Color(0x18030C18),
        _narrowShadowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.009
          ..color = const Color(0x38030C18),
        _creasePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.006
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.30,
          ),
        _upperLinePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.011
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.62,
          ),
        _lowerLinePaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.006
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            _lineBase,
            0.38,
          ),
        _glintPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.004
          ..shader = ui.Gradient.linear(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            const [
              Color(0x008BE4F4),
              Color.fromRGBO(139, 228, 244, 0.26 * 0.65),
              Color.fromRGBO(216, 252, 255, 0.26 * 1.15),
              Color(0x008BE4F4),
            ],
            const [0.0, 0.34, 0.68, 1.0],
          ),
        _lowerGlowPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.022
          ..shader = _taper(
            Offset(center.dx - size.width * _halfWidthFactor, 0),
            Offset(center.dx + size.width * _halfWidthFactor, 0),
            const Color(0xFF42C8E8),
            0.15,
          ),
        _corneaArcPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.011
          ..shader = ui.Gradient.linear(
            Offset(center.dx - size.width * _halfWidthFactor * 0.52,
                radiusY * 0.52),
            Offset(center.dx + size.width * _halfWidthFactor * 0.18,
                radiusY * 0.12),
            const [
              Color(0x00E4FDFF),
              Color.fromRGBO(228, 253, 255, 0.16),
              Color.fromRGBO(236, 254, 255, 0.09),
              Color(0x00E4FDFF),
            ],
            const [0.0, 0.34, 0.72, 1.0],
          ),
        _corneaGlintRPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size.width * 0.0065
          ..shader = ui.Gradient.linear(
            Offset(center.dx + size.width * _halfWidthFactor * 0.34,
                radiusY * 0.24),
            Offset(center.dx + size.width * _halfWidthFactor * 0.55,
                radiusY * 0.50),
            const [
              Color(0x00E8FEFF),
              Color.fromRGBO(232, 254, 255, 0.18),
              Color(0x00E8FEFF),
            ],
            const [0.0, 0.48, 1.0],
          ),
        _upperCastShadowPaint = Paint()
          ..isAntiAlias = true
          ..shader = ui.Gradient.linear(
            Offset(center.dx, 0),
            Offset(center.dx, radiusY * 0.36),
            const [
              Color.fromRGBO(2, 10, 22, 0.42),
              Color.fromRGBO(3, 14, 28, 0.14),
              Color(0x00030E1C),
            ],
            const [0.0, 0.45, 1.0],
          ),
        _vignettePaint = Paint()
          ..isAntiAlias = true
          ..shader = _CoralEyeTextures._ellipseShader(
            Offset(center.dx, center.dy + radiusY * 0.04),
            math.max(size.width * 0.56, 1.0),
            math.max(radiusY * 1.48, 1.0),
            const [
              Color(0x00020B18),
              Color(0x00020B18),
              Color.fromRGBO(2, 11, 24, 0.44),
            ],
            const [0.0, 0.64, 1.0],
          ),
        _corneaArcPath = Path()
          ..moveTo(
            center.dx - size.width * _halfWidthFactor * 0.52,
            radiusY * 0.52,
          )
          ..cubicTo(
            center.dx - size.width * _halfWidthFactor * 0.30,
            radiusY * 0.14,
            center.dx - size.width * _halfWidthFactor * 0.02,
            radiusY * 0.10,
            center.dx + size.width * _halfWidthFactor * 0.16,
            radiusY * 0.14,
          ),
        _corneaGlintRPath = Path()
          ..moveTo(
            center.dx + size.width * _halfWidthFactor * 0.34,
            radiusY * 0.24,
          )
          ..quadraticBezierTo(
            center.dx + size.width * _halfWidthFactor * 0.47,
            radiusY * 0.34,
            center.dx + size.width * _halfWidthFactor * 0.55,
            radiusY * 0.50,
          ),
        _upperCastRect = Rect.fromLTWH(0, 0, size.width, radiusY * 0.38),
        super(repaint: openness);

  static const Color _lineBase = Color(0xFF010610);
  static const double _halfWidthFactor = 0.68;
  static const double _openUpper = 1.30;
  static const double _openLower = 1.30;
  static const double _upperShare = 0.80;
  static const double _closedBow = 0.12;

  final Size size;
  final Offset center;
  final double radiusY;
  final double backdropTop;
  final double backdropHeight;
  final ValueListenable<double> openness;
  final Paint _lidPaint;
  final Paint _wideShadowPaint;
  final Paint _narrowShadowPaint;
  final Paint _creasePaint;
  final Paint _upperLinePaint;
  final Paint _lowerLinePaint;
  final Paint _glintPaint;
  final Paint _lowerGlowPaint;
  final Paint _corneaArcPaint;
  final Paint _corneaGlintRPaint;
  final Paint _upperCastShadowPaint;
  final Paint _vignettePaint;
  final Path _corneaArcPath;
  final Path _corneaGlintRPath;
  final Rect _upperCastRect;
  final Path _upperPath = Path();
  final Path _lowerPath = Path();
  final Path _lensPath = Path();
  final Path _coverPath = Path();

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static ui.Shader _taper(
    Offset left,
    Offset right,
    Color color,
    double alpha,
  ) {
    return ui.Gradient.linear(
      left,
      right,
      [
        color.withValues(alpha: 0),
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha),
        color.withValues(alpha: 0),
      ],
      const [0.0, 0.22, 0.78, 1.0],
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final open = openness.value.clamp(0.0, 1.0).toDouble();
    final closed = 1.0 - open;
    final b = radiusY;
    final topY = center.dy - _openUpper * b;
    final bottomY = center.dy + _openLower * b;
    final meetY = topY + _upperShare * (bottomY - topY);
    final cornerY = meetY - _closedBow * b;
    final upperApex = _lerp(topY, meetY, closed);
    final lowerApex = _lerp(bottomY, meetY, closed);

    double ctrlY(double apex) => (apex - 0.25 * cornerY) / 0.75;
    final hw = size.width * _halfWidthFactor;
    final leftX = center.dx - hw;
    final rightX = center.dx + hw;
    final k = hw * 0.55;
    final upperCtrl = ctrlY(upperApex);
    final lowerCtrl = ctrlY(lowerApex);

    _upperPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        upperCtrl,
        center.dx + k,
        upperCtrl,
        rightX,
        cornerY,
      );
    _lowerPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        lowerCtrl,
        center.dx + k,
        lowerCtrl,
        rightX,
        cornerY,
      );
    _lensPath
      ..reset()
      ..moveTo(leftX, cornerY)
      ..cubicTo(
        center.dx - k,
        upperCtrl,
        center.dx + k,
        upperCtrl,
        rightX,
        cornerY,
      )
      ..cubicTo(
        center.dx + k,
        lowerCtrl,
        center.dx - k,
        lowerCtrl,
        leftX,
        cornerY,
      )
      ..close();
    final coverInflate = size.width * 0.04;
    _coverPath
      ..reset()
      ..fillType = PathFillType.evenOdd
      ..addRect(
        Rect.fromLTRB(
          -coverInflate,
          -coverInflate,
          size.width + coverInflate,
          size.height + coverInflate,
        ),
      )
      ..addPath(_lensPath, Offset.zero);

    final openAlpha = (open * 255.0).round().clamp(0, 255);
    final openTint = Color.fromARGB(openAlpha, 255, 255, 255);

    // Chiều sâu nhãn cầu 3D: bóng đổ mí mắt trên, độ cong cầu ở 2 khóe mắt & phản quang giác mạc mỏng.
    if (open > 0.04) {
      canvas.save();
      canvas.clipPath(_lensPath);

      // 1. Bóng đổ mềm sâu từ mí mắt trên hắt xuống vùng nước sát mí (dịch theo upperApex, 0 cấp phát).
      canvas.save();
      canvas.translate(0, upperApex);
      _upperCastShadowPaint.color = openTint;
      canvas.drawRect(_upperCastRect, _upperCastShadowPaint);

      // 3. Ánh phản chiếu giác mạc (corneal gloss) cong siêu mỏng theo độ cầu nhãn cầu.
      _corneaArcPaint.color = openTint;
      canvas.drawPath(_corneaArcPath, _corneaArcPaint);
      _corneaGlintRPaint.color = openTint;
      canvas.drawPath(_corneaGlintRPath, _corneaGlintRPaint);
      canvas.restore();

      // 2. Độ cong cầu tối nhẹ quanh 2 khóe mắt giúp tròng mắt có khối tròn thay vì lỗ cắt phẳng.
      _vignettePaint.color = openTint;
      canvas.drawRect(Offset.zero & size, _vignettePaint);

      canvas.restore();
    }

    canvas.drawPath(_upperPath, _wideShadowPaint);
    canvas.drawPath(_upperPath, _narrowShadowPaint);
    canvas.drawPath(_coverPath, _lidPaint);

    // Nếp mí trên: translate trực tiếp thay cho upper.shift() (shader ngang nên không lệch).
    canvas.save();
    canvas.translate(0, -b * (0.10 + 0.12 * open));
    canvas.drawPath(_upperPath, _creasePaint);
    canvas.restore();

    canvas.drawPath(_upperPath, _upperLinePaint);
    canvas.drawPath(_lowerPath, _lowerLinePaint);
    if (0.26 * open > 0.01) {
      _lowerGlowPaint.color = openTint;
      canvas.save();
      canvas.translate(0, b * 0.015);
      canvas.drawPath(_lowerPath, _lowerGlowPaint);
      canvas.restore();

      // Viền mí dưới ẩm ướt lấp lánh (wet waterline) bắt sáng mạnh hơn ở nửa phải hướng nắng.
      _glintPaint.color = openTint;
      canvas.save();
      canvas.translate(0, -b * 0.025);
      canvas.drawPath(_lowerPath, _glintPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _DemoBlinkPainter oldDelegate) =>
      oldDelegate.size != size ||
      oldDelegate.center != center ||
      oldDelegate.radiusY != radiusY ||
      oldDelegate.backdropTop != backdropTop ||
      oldDelegate.backdropHeight != backdropHeight ||
      oldDelegate.openness != openness;
}
