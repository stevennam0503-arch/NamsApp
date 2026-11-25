part of 'ocean_eye_demo_background.dart';

class _DemoSimulation {
  _DemoSimulation({
    required this.fishCount,
    required this.bubbleCount,
    required this.secondsPerRevolution,
    required math.Random rng,
  })  : _rng = rng,
        _angle = Float32List(fishCount),
        _orbitR = Float32List(fishCount),
        _depth = Float32List(fishCount),
        _angSpeed = Float32List(fishCount),
        _sizeScale = Float32List(fishCount),
        _swimPhase = Float32List(fishCount),
        _swimFreq = Float32List(fishCount),
        _radialBobPhase = Float32List(fishCount),
        _shimmerPhase = Float32List(fishCount),
        _velX = Float32List(fishCount),
        _velY = Float32List(fishCount),
        _curX = Float32List(fishCount),
        _curY = Float32List(fishCount),
        _curHeading = Float32List(fishCount),
        _startHeading = Float32List(fishCount),
        _targetHeading = Float32List(fishCount),
        _fled = Uint8List(fishCount),
        _fishSpooked = Uint8List(fishCount),
        _avoidX = Float32List(fishCount),
        _avoidY = Float32List(fishCount),
        _avoidVx = Float32List(fishCount),
        _avoidVy = Float32List(fishCount),
        _panicEnergy = Float32List(fishCount),
        _fishTurnBias = Float32List(fishCount),
        _fishSensitivity = Float32List(fishCount),
        _shockReacted = Uint8List(fishCount),
        _bubbleX = Float32List(bubbleCount),
        _bubbleY = Float32List(bubbleCount),
        _bubbleSpeed = Float32List(bubbleCount),
        _bubbleScale = Float32List(bubbleCount),
        _bubblePhase = Float32List(bubbleCount),
        fishTransforms = Float32List(fishCount * 4),
        fishRects = Float32List(fishCount * 4),
        fishColors = Int32List(fishCount),
        bubbleTransforms = Float32List(bubbleCount * 4),
        bubbleRects = Float32List(bubbleCount * 4),
        bubbleColors = Int32List(bubbleCount) {
    final rnd = math.Random(613);
    final basePeriod = (secondsPerRevolution * 0.36).clamp(16.0, 26.0);
    for (var i = 0; i < fishCount; i++) {
      final depth = fishCount <= 1 ? 1.0 : i / (fishCount - 1);
      _depth[i] = depth;

      final arm = i % 3;
      final along = rnd.nextDouble();
      final armAngle = arm * (math.pi * 2.0 / 3.0) +
          along * math.pi * 2.0 +
          (rnd.nextDouble() - 0.5) * 0.55;
      _angle[i] = armAngle % (math.pi * 2.0);

      // Giữ tâm đồng tử thông thoáng cho móc câu với rìa trong/ngoài nhấp nhô tự nhiên.
      final u = (rnd.nextDouble() + rnd.nextDouble()) * 0.5;
      final clusterRipple = math.sin(armAngle * 3.0 + arm * 1.4) * 0.032;
      _orbitR[i] = (0.39 + u * 0.62 + clusterRipple).clamp(0.38, 1.03);

      _angSpeed[i] =
          (math.pi * 2.0 / (basePeriod * (0.88 + rnd.nextDouble() * 0.24))) *
              (1.12 - _orbitR[i] * 0.18);
      _sizeScale[i] = (0.072 +
              0.048 * depth +
              rnd.nextDouble() * 0.022 +
              _orbitR[i] * 0.013)
          .clamp(0.070, 0.156);
      _swimPhase[i] = rnd.nextDouble() * 8.0;
      _swimFreq[i] = 7.2 + rnd.nextDouble() * 4.2;
      _radialBobPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      _shimmerPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      _fishTurnBias[i] = rnd.nextBool() ? 1.0 : -1.0;
      _fishSensitivity[i] = rnd.nextDouble();
    }
    for (var i = 0; i < bubbleCount; i++) {
      _bubbleX[i] = rnd.nextDouble();
      _bubbleY[i] = rnd.nextDouble();
      _bubbleSpeed[i] = 0.022 + rnd.nextDouble() * 0.036;
      _bubbleScale[i] = 0.024 + rnd.nextDouble() * 0.036;
      _bubblePhase[i] = rnd.nextDouble() * math.pi * 2.0;
      final o = i * 4;
      bubbleRects[o] = 0.0;
      bubbleRects[o + 1] = 0.0;
      bubbleRects[o + 2] = 128.0;
      bubbleRects[o + 3] = 128.0;
    }

    // 32 hạt bụi nước mảnh lấp lánh nhẹ trong luồng nắng (không vẽ bọt tròn phẳng).
    for (var i = 0; i < moteCount; i++) {
      moteX[i] = 0.10 + rnd.nextDouble() * 0.80;
      moteY[i] = 0.14 + rnd.nextDouble() * 0.72;
      _moteDriftX[i] = (rnd.nextDouble() - 0.5) * 0.010;
      _moteDriftY[i] = -0.006 + (rnd.nextDouble() - 0.5) * 0.010;
      _moteRadius[i] = 0.55 + rnd.nextDouble() * 0.90;
      _motePhase[i] = rnd.nextDouble() * math.pi * 2.0;
    }

    // 14 đốm phát quang sinh học (Pandora bioluminescence) thở chậm ẩn trong 2 góc rạn san hô tối.
    for (var i = 0; i < reefBioCount; i++) {
      final isLeft = i < 7;
      reefBioX[i] = isLeft
          ? 0.07 + rnd.nextDouble() * 0.21
          : 0.72 + rnd.nextDouble() * 0.20;
      reefBioY[i] = 0.72 + rnd.nextDouble() * 0.15;
      _reefBioPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      _reefBioSize[i] = 0.85 + rnd.nextDouble() * 0.70;
      _reefBioCyan[i] = rnd.nextDouble();
    }

    // 28 hạt phù du phát quang sinh học phản ứng bừng sáng khi bịch rác hoặc cú chạm khuấy nước.
    for (var i = 0; i < bioPlanktonCount; i++) {
      bioX[i] = 0.12 + rnd.nextDouble() * 0.76;
      bioY[i] = 0.16 + rnd.nextDouble() * 0.68;
      _bioDriftX[i] = (rnd.nextDouble() - 0.5) * 0.014;
      _bioDriftY[i] = -0.007 + (rnd.nextDouble() - 0.5) * 0.012;
      _bioPhase[i] = rnd.nextDouble() * math.pi * 2.0;
      bioGlow[i] = 0.06;
    }

    // 14 bóng cá nhỏ ở xa bơi lững lờ xuôi dòng gần rạn san hô sâu (sống động thay vì cá nền tĩnh).
    for (var i = 0; i < bgFishCount; i++) {
      // Chia thành 3 tầng sâu tự nhiên rải đều 2 cánh trái/phải & sát đáy biển (hướng mũi phải để vây lưng xuôi chiều).
      final band = i % 3;
      final baseX =
          (i / bgFishCount) * 0.84 + 0.08 + (rnd.nextDouble() - 0.5) * 0.06;
      _bgFishX[i] = baseX.clamp(0.06, 0.94);
      _bgFishY[i] = switch (band) {
        0 => 0.72 + rnd.nextDouble() * 0.13, // sát rạn san hô đáy
        1 => 0.54 + rnd.nextDouble() * 0.15, // tầm trung xa 2 bên vòng cá
        _ => 0.34 + rnd.nextDouble() * 0.16, // vùng nước sáng phía trên
      };
      _bgFishVx[i] = 0.024 + rnd.nextDouble() * 0.024;
      _bgFishScale[i] = 0.052 + rnd.nextDouble() * 0.024;
      _bgFishSwim[i] = rnd.nextDouble() * 8.0;
      _bgFishBob[i] = rnd.nextDouble() * math.pi * 2.0;
    }

    // Khởi tạo sẵn source rect cố định cho 116 sprite khí quyển (32 hạt bụi + 14*2 san hô + 28*2 phù du)
    // để vẽ toàn bộ bằng 1 lệnh drawRawAtlas duy nhất (0 Gradient.radial mỗi frame).
    var slot = 0;
    for (var i = 0; i < moteCount; i++) {
      final o = slot * 4;
      atmoRects[o] = 128.0;
      atmoRects[o + 1] = 0.0;
      atmoRects[o + 2] = 256.0;
      atmoRects[o + 3] = 128.0;
      slot++;
    }
    for (var i = 0; i < reefBioCount; i++) {
      final oHalo = slot * 4;
      atmoRects[oHalo] = 0.0;
      atmoRects[oHalo + 1] = 0.0;
      atmoRects[oHalo + 2] = 128.0;
      atmoRects[oHalo + 3] = 128.0;
      slot++;
      final oCore = slot * 4;
      atmoRects[oCore] = 128.0;
      atmoRects[oCore + 1] = 0.0;
      atmoRects[oCore + 2] = 256.0;
      atmoRects[oCore + 3] = 128.0;
      slot++;
    }
    for (var i = 0; i < bioPlanktonCount; i++) {
      final oHalo = slot * 4;
      atmoRects[oHalo] = 0.0;
      atmoRects[oHalo + 1] = 0.0;
      atmoRects[oHalo + 2] = 128.0;
      atmoRects[oHalo + 3] = 128.0;
      slot++;
      final oCore = slot * 4;
      atmoRects[oCore] = 128.0;
      atmoRects[oCore + 1] = 0.0;
      atmoRects[oCore + 2] = 256.0;
      atmoRects[oCore + 3] = 128.0;
      slot++;
    }
  }

  static const double _anchorX = 144.0;
  static const double _anchorY = 64.0;
  static const int lineNodeCount = 10;
  static const int moteCount = 32;
  static const int reefBioCount = 14;
  static const int bioPlanktonCount = 28;
  static const int atmoSpriteCount =
      moteCount + reefBioCount * 2 + bioPlanktonCount * 2;
  static const int bgFishCount = 14;

  final math.Random _rng;
  final int fishCount;
  final int bubbleCount;
  final int secondsPerRevolution;

  final Float32List _angle;
  final Float32List _orbitR;
  final Float32List _depth;
  final Float32List _angSpeed;
  final Float32List _sizeScale;
  final Float32List _swimPhase;
  final Float32List _swimFreq;
  final Float32List _radialBobPhase;
  final Float32List _shimmerPhase;
  final Float32List _velX;
  final Float32List _velY;
  final Float32List _curX;
  final Float32List _curY;
  final Float32List _curHeading;
  final Float32List _startHeading;
  final Float32List _targetHeading;
  final Uint8List _fled;
  final Uint8List _fishSpooked;
  final Float32List _avoidX;
  final Float32List _avoidY;
  final Float32List _avoidVx;
  final Float32List _avoidVy;
  final Float32List _panicEnergy;
  final Float32List _fishTurnBias;
  final Float32List _fishSensitivity;
  final Uint8List _shockReacted;

  final Float32List _bubbleX;
  final Float32List _bubbleY;
  final Float32List _bubbleSpeed;
  final Float32List _bubbleScale;
  final Float32List _bubblePhase;

  final Float32List moteX = Float32List(moteCount);
  final Float32List moteY = Float32List(moteCount);
  final Float32List _moteDriftX = Float32List(moteCount);
  final Float32List _moteDriftY = Float32List(moteCount);
  final Float32List _moteRadius = Float32List(moteCount);
  final Float32List _motePhase = Float32List(moteCount);

  final Float32List reefBioX = Float32List(reefBioCount);
  final Float32List reefBioY = Float32List(reefBioCount);
  final Float32List _reefBioPhase = Float32List(reefBioCount);
  final Float32List _reefBioSize = Float32List(reefBioCount);
  final Float32List _reefBioCyan = Float32List(reefBioCount);

  final Float32List bioX = Float32List(bioPlanktonCount);
  final Float32List bioY = Float32List(bioPlanktonCount);
  final Float32List _bioDriftX = Float32List(bioPlanktonCount);
  final Float32List _bioDriftY = Float32List(bioPlanktonCount);
  final Float32List _bioPhase = Float32List(bioPlanktonCount);
  final Float32List bioGlow = Float32List(bioPlanktonCount);

  final Float32List _bgFishX = Float32List(bgFishCount);
  final Float32List _bgFishY = Float32List(bgFishCount);
  final Float32List _bgFishVx = Float32List(bgFishCount);
  final Float32List _bgFishScale = Float32List(bgFishCount);
  final Float32List _bgFishSwim = Float32List(bgFishCount);
  final Float32List _bgFishBob = Float32List(bgFishCount);

  final Float32List bgFishTransforms = Float32List(bgFishCount * 4);
  final Float32List bgFishRects = Float32List(bgFishCount * 4);
  final Int32List bgFishColors = Int32List(bgFishCount);

  final Float32List atmoTransforms = Float32List(atmoSpriteCount * 4);
  final Float32List atmoRects = Float32List(atmoSpriteCount * 4);
  final Int32List atmoColors = Int32List(atmoSpriteCount);

  final Float32List fishTransforms;
  final Float32List fishRects;
  final Int32List fishColors;

  final Float32List bubbleTransforms;
  final Float32List bubbleRects;
  final Int32List bubbleColors;

  // Chuỗi Verlet 10 đốt cho dây câu cước mảnh trong dòng nước.
  final Float32List lineX = Float32List(lineNodeCount);
  final Float32List lineY = Float32List(lineNodeCount);
  final Float32List _linePrevX = Float32List(lineNodeCount);
  final Float32List _linePrevY = Float32List(lineNodeCount);

  bool _scattering = false;
  bool _fishInitialized = false;
  bool _bubblesInitialized = false;
  bool _physicsInitialized = false;
  double _settleBoost = 1.0;
  double _scatterElapsed = 0.0;
  double _tapX = 0.0;
  double _tapY = 0.0;
  double _time = 0.0;
  Size _lastFishSize = Size.zero;
  Size _lastBubbleSize = Size.zero;
  Size _lastPhysicsSize = Size.zero;
  final math.Random _scatterRandom = math.Random(715);

  // Vật lý thuyền nhỏ, lực kéo dây & xung kích thích đàn cá
  double boatX = 0.0;
  double boatY = 0.0;
  double _boatVelY = 0.0;
  double boatAngle = 0.0;
  double _boatAngularVel = 0.0;
  double _boatTugImpulse = 0.0;
  double hookAngle = 0.0;
  double hookAlpha = 1.0;
  double _snagPullX = 0.0;
  double _snagPullY = 0.0;
  double _prevHookTipX = 0.0;
  double _prevHookTipY = 0.0;
  double snagRipple = -1.0;
  double _snagShockX = 0.0;
  double _snagShockY = 0.0;
  double _snagWaveRadius = 0.0;
  double _bagFishBuffetX = 0.0;
  double _bagFishBuffetY = 0.0;
  double _bagFishTurbulence = 0.0;

  // Vật lý bịch nilon biến dạng mềm theo dòng chảy 2D
  bool trashActive = false;
  bool trashFromLeft = true;
  _DemoPhase trashPhase = _DemoPhase.idle;
  double trashProgress = 0.0;
  double bagX = 0.0;
  double bagY = 0.0;
  double bagVx = 0.0;
  double bagVy = 0.0;
  double bagAngle = 0.0;
  double bagOmega = 0.0;
  double bagAlpha = 0.0;
  double bagSkirtLagX = 0.0;
  double bagSkirtLagY = 0.0;
  double bagHandleLagX = 0.0;
  double bagHandleLagY = 0.0;
  double bagStretch = 1.0;
  double bagBillowPhase = 0.0;

  bool get isScattering => _scattering;
  double get scatterElapsed => _scatterElapsed;
  double get tapX => _tapX;
  double get tapY => _tapY;
  double get time => _time;

  double moteRadiusAt(int index) => _moteRadius[index];
  double motePhaseAt(int index) => _motePhase[index];
  double reefBioPhaseAt(int index) => _reefBioPhase[index];
  double reefBioSizeAt(int index) => _reefBioSize[index];
  double reefBioCyanAt(int index) => _reefBioCyan[index];
  double bioPhaseAt(int index) => _bioPhase[index];

  Offset get boatLineAnchor {
    final h = _lastPhysicsSize.height;
    final s = h > 0 ? (h / 202.0).clamp(0.65, 1.6) : 1.0;
    const localX = 5.4;
    const localY = 4.2;
    final ca = math.cos(boatAngle);
    final sa = math.sin(boatAngle);
    return Offset(
      boatX + (localX * ca - localY * sa) * s,
      boatY + (localX * sa + localY * ca) * s,
    );
  }

  double surfaceWaveDisplacement(double nx, double t, double scale) {
    final s1 = math.sin(nx * math.pi * 3.2 - t * 1.15);
    final s2 = math.sin(nx * math.pi * 6.2 + t * 1.65 + 0.9) * 0.55;
    final s3 = math.sin(nx * math.pi * 11.6 - t * 2.45 + 2.1) * 0.25;
    return (s1 + s2 + s3) * 2.1 * scale;
  }

  /// Trần mặt nước sáng phía trên tạo khoảng thở thanh thoát giữa mí mắt trên và vòng cá.
  double surfaceYAt(double x, Size size, double t) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final nx = (x / math.max(w, 1.0)).clamp(0.0, 1.0);
    final u = (nx - 0.5) * 2.0;
    final perspectiveArch = (0.124 + 0.034 * u * u) * h;
    return perspectiveArch + surfaceWaveDisplacement(nx, t, s);
  }

  void ensurePhysicsInitialized(Size size, {required Offset swirlCenter}) {
    if (size.isEmpty) return;
    if (!_physicsInitialized || _lastPhysicsSize != size) {
      _lastPhysicsSize = size;
      _initBoatAndChain(size, swirlCenter);
      _stepAtmosphereParticles(0.0, size, trashPhase);
      _physicsInitialized = true;
    }
  }

  void _initBoatAndChain(Size size, Offset swirlCenter) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final boatLen = w * 0.20;
    final halfLen = boatLen * 0.5;
    boatX = w * 0.486 + math.sin(_time * 0.42) * 4.5 * s;
    final yBow = surfaceYAt(boatX - halfLen, size, _time);
    final yStern = surfaceYAt(boatX + halfLen, size, _time);
    boatY = (yBow + yStern) * 0.5 - 0.3 * s;
    boatAngle =
        -0.068 + math.atan2(yStern - yBow, math.max(boatLen, 1.0)) * 0.95;
    _boatVelY = 0.0;
    _boatAngularVel = 0.0;

    final anchor = boatLineAnchor;
    final tipX = swirlCenter.dx * w;
    final tipY = swirlCenter.dy * h;
    for (var i = 0; i < lineNodeCount; i++) {
      final frac = i / (lineNodeCount - 1);
      final nx = anchor.dx + (tipX - anchor.dx) * frac;
      final ny = anchor.dy + (tipY - anchor.dy) * frac;
      lineX[i] = nx;
      lineY[i] = ny;
      _linePrevX[i] = nx;
      _linePrevY[i] = ny;
    }
    _prevHookTipX = lineX[lineNodeCount - 1];
    _prevHookTipY = lineY[lineNodeCount - 1];
    hookAngle = 0.0;
    hookAlpha = 1.0;
  }

  void _clearBagInteractionBuffers({bool clearDisplacement = true}) {
    _shockReacted.fillRange(0, fishCount, 0);
    _snagWaveRadius = 0.0;
    _bagFishBuffetX = 0.0;
    _bagFishBuffetY = 0.0;
    _bagFishTurbulence = 0.0;
    if (clearDisplacement) {
      _avoidX.fillRange(0, fishCount, 0.0);
      _avoidY.fillRange(0, fishCount, 0.0);
      _avoidVx.fillRange(0, fishCount, 0.0);
      _avoidVy.fillRange(0, fishCount, 0.0);
      _panicEnergy.fillRange(0, fishCount, 0.0);
    }
  }

  void startTrashEvent({
    required bool fromLeft,
    Size swirlSize = Size.zero,
    Offset swirlCenter = const Offset(0.506, 0.488),
  }) {
    trashActive = true;
    trashFromLeft = fromLeft;
    trashPhase = _DemoPhase.trashDriftIn;
    trashProgress = 0.0;
    snagRipple = -1.0;
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);

    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    if (!size.isEmpty) {
      ensurePhysicsInitialized(size, swirlCenter: swirlCenter);
      final w = size.width;
      final h = size.height;
      final s = (h / 202.0).clamp(0.65, 1.6);
      final dir = fromLeft ? 1.0 : -1.0;
      bagX = fromLeft ? w * 0.05 : w * 0.95;
      bagY =
          swirlCenter.dy * h + (_rng.nextDouble() - 0.5) * 18.0 * s + 6.0 * s;
      bagVx = dir * 15.0 * s;
      bagVy = (_rng.nextDouble() - 0.5) * 4.0 * s;
      bagAngle = dir * 0.10;
      bagOmega = 0.0;
      bagAlpha = 0.0;
      bagSkirtLagX = -dir * 2.5 * s;
      bagSkirtLagY = 0.0;
      bagHandleLagX = -dir * 1.2 * s;
      bagHandleLagY = -1.0 * s;
      bagStretch = 1.0;
    }
  }

  void onTrashSnagStart(Size swirlSize) {
    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    final h = size.height > 0 ? size.height : 202.0;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final dir = trashFromLeft ? 1.0 : -1.0;
    _boatTugImpulse = 3.2 * s;
    _snagPullX = dir * 165.0 * s;
    _snagPullY = 90.0 * s;
    bagOmega += -dir * 1.4;
    snagRipple = 0.0;
    _snagWaveRadius = 0.0;
    _shockReacted.fillRange(0, fishCount, 0);
    _snagShockX = lineX[lineNodeCount - 1];
    _snagShockY = lineY[lineNodeCount - 1];
  }

  void setTrashTiming({required _DemoPhase phase, required double progress}) {
    trashActive = true;
    trashPhase = phase;
    trashProgress = progress;
  }

  void resetTrashToIdleHook([
    Size swirlSize = Size.zero,
    Offset swirlCenter = const Offset(0.506, 0.488),
  ]) {
    trashActive = false;
    trashPhase = _DemoPhase.idle;
    trashProgress = 0.0;
    bagAlpha = 0.0;
    bagVx = 0.0;
    bagVy = 0.0;
    bagOmega = 0.0;
    bagSkirtLagX = 0.0;
    bagSkirtLagY = 0.0;
    bagHandleLagX = 0.0;
    bagHandleLagY = 0.0;
    bagStretch = 1.0;
    hookAlpha = 1.0;
    _boatTugImpulse = 0.0;
    _snagPullX = 0.0;
    _snagPullY = 0.0;
    snagRipple = -1.0;
    _clearBagInteractionBuffers(clearDisplacement: false);

    final size = swirlSize.isEmpty ? _lastPhysicsSize : swirlSize;
    if (!size.isEmpty) {
      _initBoatAndChain(size, swirlCenter);
    }
  }

  void ensureFishInitialized(
    Size swirlSize, {
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    if (fishCount == 0 || swirlSize.isEmpty) return;
    if (!_fishInitialized || _lastFishSize != swirlSize) {
      _lastFishSize = swirlSize;
      _stepBgFish(
        0.0,
        swirlSize,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
      );
      _stepFish(
        0.0,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: trashPhase,
      );
      _fishInitialized = true;
    }
  }

  void ensureBubblesInitialized(Size boxSize) {
    if (bubbleCount == 0 || boxSize.isEmpty) return;
    if (!_bubblesInitialized || _lastBubbleSize != boxSize) {
      _lastBubbleSize = boxSize;
      _stepBubbles(0.0, boxSize);
      _bubblesInitialized = true;
    }
  }

  void triggerScatter(double tapX, double tapY) {
    if (fishCount == 0) return;
    _scattering = true;
    _scatterElapsed = 0.0;
    _tapX = tapX;
    _tapY = tapY;
    _fled.fillRange(0, fishCount, 0);
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);
    final widthScale = _lastFishSize.isEmpty
        ? 1.0
        : (_lastFishSize.width / 360.0).clamp(0.75, 1.35);
    for (var i = 0; i < fishCount; i++) {
      _startHeading[i] = _curHeading[i];
      var dx = _curX[i] - tapX;
      var dy = _curY[i] - tapY;
      var dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 1.0) {
        dx = math.cos(_angle[i]);
        dy = math.sin(_angle[i]);
        dist = 1.0;
      }
      final nx = dx / dist;
      final ny = dy / dist;
      final noise = _scatterRandom.nextDouble() * 1.30 - 0.65;
      final cn = math.cos(noise);
      final sn = math.sin(noise);
      final rxDir = nx * cn - ny * sn;
      final ryDir = nx * sn + ny * cn;
      final speed =
          (78.0 + 107.0 * (1.0 - (dist / 320.0).clamp(0.0, 1.0))) * widthScale;
      _velX[i] = rxDir * speed;
      _velY[i] = ryDir * speed;
      _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
    }
  }

  void resetFishToCircle({
    required Size swirlSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    _scattering = false;
    _scatterElapsed = 0.0;
    _settleBoost = 1.25;
    _fled.fillRange(0, fishCount, 0);
    _fishSpooked.fillRange(0, fishCount, 0);
    _clearBagInteractionBuffers(clearDisplacement: true);
    for (var i = 0; i < fishCount; i++) {
      _velX[i] = 0.0;
      _velY[i] = 0.0;
    }
    if (!swirlSize.isEmpty && fishCount > 0) {
      _lastFishSize = swirlSize;
      _stepFish(
        0.0,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: _DemoPhase.idle,
      );
      _fishInitialized = true;
    }
  }

  void resetAll({
    required Size swirlSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    resetTrashToIdleHook(swirlSize, swirlCenter);
    resetFishToCircle(
      swirlSize: swirlSize,
      swirlCenter: swirlCenter,
      eyeCenter: eyeCenter,
      eyeRadiusY: eyeRadiusY,
      irisRadiusFactor: irisRadiusFactor,
      clockwise: clockwise,
    );
  }

  void step(
    double dt, {
    required Size swirlSize,
    required Size boxSize,
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
    required _DemoPhase trashPhase,
  }) {
    _time += dt;
    if (_settleBoost > 1.0) {
      _settleBoost = math.max(1.0, _settleBoost - 0.40 * dt);
    }
    if (!swirlSize.isEmpty) {
      ensurePhysicsInitialized(swirlSize, swirlCenter: swirlCenter);
      final substeps = trashActive && dt > 0.030 ? 2 : 1;
      final subDt = dt / substeps;
      for (var k = 0; k < substeps; k++) {
        _stepBoatAndLine(subDt, swirlSize, swirlCenter, trashPhase);
        _stepTrashBag(
          subDt,
          swirlSize,
          swirlCenter,
          trashPhase,
          irisRadiusFactor: irisRadiusFactor,
          clockwise: clockwise,
        );
      }
      _stepAtmosphereParticles(dt, swirlSize, trashPhase);
    }
    if (fishCount > 0 && !swirlSize.isEmpty) {
      _lastFishSize = swirlSize;
      _stepBgFish(
        dt,
        swirlSize,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
      );
      _stepFish(
        dt,
        swirlSize,
        swirlCenter: swirlCenter,
        eyeCenter: eyeCenter,
        eyeRadiusY: eyeRadiusY,
        irisRadiusFactor: irisRadiusFactor,
        clockwise: clockwise,
        trashPhase: trashPhase,
      );
      _fishInitialized = true;
    }
    if (bubbleCount > 0 && !boxSize.isEmpty) {
      _lastBubbleSize = boxSize;
      _stepBubbles(dt, boxSize);
      _bubblesInitialized = true;
    }
  }

  void _stepAtmosphereParticles(double dt, Size swirlSize, _DemoPhase phase) {
    final w = math.max(swirlSize.width, 1.0);
    final h = math.max(swirlSize.height, 1.0);
    final s = (h / 202.0).clamp(0.65, 1.6);
    const invAtlasRadius = 1.0 / 48.0;

    var slot = 0;
    for (var i = 0; i < moteCount; i++) {
      var x = moteX[i] +
          (_moteDriftX[i] + math.sin(_time * 0.55 + _motePhase[i]) * 0.005) *
              dt;
      var y = moteY[i] + _moteDriftY[i] * dt;
      if (x < 0.08) x += 0.84;
      if (x > 0.92) x -= 0.84;
      if (y < 0.12) y += 0.76;
      if (y > 0.88) y -= 0.76;
      moteX[i] = x;
      moteY[i] = y;

      final sunBoost = (1.0 - (x - 0.62).abs() * 1.55).clamp(0.18, 1.0) *
          (1.0 - y * 0.48).clamp(0.28, 1.0);
      final twinkle = 0.40 + 0.60 * math.sin(_time * 2.1 + _motePhase[i]);
      final alpha = (0.30 * sunBoost * twinkle * 255.0).round().clamp(8, 82);
      final scale = _moteRadius[i] * s * 1.18 * invAtlasRadius;
      final o = slot * 4;
      atmoTransforms[o] = scale;
      atmoTransforms[o + 1] = 0.0;
      atmoTransforms[o + 2] = x * w - 64.0 * scale;
      atmoTransforms[o + 3] = y * h - 64.0 * scale;
      atmoColors[slot] = (alpha << 24) | 0xD8FAFF;
      slot++;
    }

    // 14 đốm phát quang sinh học rạn san hô (vẽ bằng drawRawAtlas, 0 Gradient.radial).
    for (var i = 0; i < reefBioCount; i++) {
      final bx = reefBioX[i] * w;
      final by = reefBioY[i] * h;
      final pulse =
          0.22 + 0.78 * (0.5 + 0.5 * math.sin(_time * 0.85 + _reefBioPhase[i]));
      final rCore = _reefBioSize[i] * s;
      final isSeafoam = _reefBioCyan[i] > 0.42;
      final rHalo = rCore * (3.6 + 1.4 * pulse);

      final haloScale = rHalo * invAtlasRadius;
      final oHalo = slot * 4;
      atmoTransforms[oHalo] = haloScale;
      atmoTransforms[oHalo + 1] = 0.0;
      atmoTransforms[oHalo + 2] = bx - 64.0 * haloScale;
      atmoTransforms[oHalo + 3] = by - 64.0 * haloScale;
      final haloAlpha =
          ((isSeafoam ? 0.28 : 0.26) * pulse * 255.0).round().clamp(0, 255);
      atmoColors[slot] = (haloAlpha << 24) | (isSeafoam ? 0x5EF8EC : 0x60C6FF);
      slot++;

      final coreScale = rCore * 0.82 * invAtlasRadius;
      final oCore = slot * 4;
      atmoTransforms[oCore] = coreScale;
      atmoTransforms[oCore + 1] = 0.0;
      atmoTransforms[oCore + 2] = bx - 64.0 * coreScale;
      atmoTransforms[oCore + 3] = by - 64.0 * coreScale;
      final coreAlpha =
          ((isSeafoam ? 0.62 : 0.58) * pulse * 255.0).round().clamp(0, 255);
      atmoColors[slot] = (coreAlpha << 24) | (isSeafoam ? 0xBAFFF8 : 0xB6E8FF);
      slot++;
    }

    // Phù du phát quang sinh học (Pandora plankton) tự bừng sáng nhẹ khi có nhiễu động nước.
    final bioDecay = math.exp(-1.15 * dt);
    final bagDisturb = trashActive &&
        bagAlpha > 0.08 &&
        (phase == _DemoPhase.trashDriftIn ||
            phase == _DemoPhase.trashSnag ||
            phase == _DemoPhase.trashReelUp);
    final disturbRadius = 62.0 * s;
    final disturbRadiusSq = disturbRadius * disturbRadius;
    final tapWaveR = _scattering ? (14.0 + _scatterElapsed * 150.0) * s : -1.0;

    for (var i = 0; i < bioPlanktonCount; i++) {
      var x = bioX[i] +
          (_bioDriftX[i] + math.sin(_time * 0.7 + _bioPhase[i]) * 0.006) * dt;
      var y = bioY[i] + _bioDriftY[i] * dt;
      if (x < 0.10) x += 0.80;
      if (x > 0.90) x -= 0.80;
      if (y < 0.14) y += 0.72;
      if (y > 0.86) y -= 0.72;
      bioX[i] = x;
      bioY[i] = y;

      var glow = 0.06 + (bioGlow[i] - 0.06) * bioDecay;
      final px = x * w;
      final py = y * h;

      if (bagDisturb) {
        final dx = px - bagX;
        final dy = py - bagY;
        final distSq = dx * dx + dy * dy;
        if (distSq < disturbRadiusSq) {
          final excite =
              (1.0 - math.sqrt(distSq) / disturbRadius).clamp(0.0, 1.0);
          glow = math.max(glow, 0.25 + 0.75 * excite);
        }
      }
      if (phase == _DemoPhase.trashSnag && _snagWaveRadius > 1.0) {
        final dx = px - _snagShockX;
        final dy = py - _snagShockY;
        final d = math.sqrt(dx * dx + dy * dy);
        if ((d - _snagWaveRadius).abs() < 22.0 * s) {
          glow = math.max(glow, 0.92);
        }
      }
      if (_scattering && tapWaveR > 0.0 && _scatterElapsed < 0.85) {
        final dx = px - _tapX;
        final dy = py - _tapY;
        final d = math.sqrt(dx * dx + dy * dy);
        if ((d - tapWaveR).abs() < 26.0 * s) {
          glow = math.max(glow, 0.95);
        }
      }
      glow = glow.clamp(0.05, 1.0);
      bioGlow[i] = glow;

      if (glow <= 0.08) {
        final oHalo = slot * 4;
        atmoTransforms[oHalo] = 0.0;
        atmoTransforms[oHalo + 1] = 0.0;
        atmoTransforms[oHalo + 2] = 0.0;
        atmoTransforms[oHalo + 3] = 0.0;
        atmoColors[slot] = 0;
        slot++;
        final oCore = slot * 4;
        atmoTransforms[oCore] = 0.0;
        atmoTransforms[oCore + 1] = 0.0;
        atmoTransforms[oCore + 2] = 0.0;
        atmoTransforms[oCore + 3] = 0.0;
        atmoColors[slot] = 0;
        slot++;
        continue;
      }

      final twinkle = 0.7 + 0.3 * math.sin(_time * 3.8 + _bioPhase[i]);
      final g = (glow * twinkle).clamp(0.0, 1.0);

      final haloScale = (2.6 + 3.4 * g) * s * invAtlasRadius;
      final oHalo = slot * 4;
      atmoTransforms[oHalo] = haloScale;
      atmoTransforms[oHalo + 1] = 0.0;
      atmoTransforms[oHalo + 2] = px - 64.0 * haloScale;
      atmoTransforms[oHalo + 3] = py - 64.0 * haloScale;
      atmoColors[slot] =
          ((0.42 * g * 255.0).round().clamp(0, 255) << 24) | 0x6EFCF4;
      slot++;

      final coreScale = (0.72 + 0.55 * g) * s * invAtlasRadius;
      final oCore = slot * 4;
      atmoTransforms[oCore] = coreScale;
      atmoTransforms[oCore + 1] = 0.0;
      atmoTransforms[oCore + 2] = px - 64.0 * coreScale;
      atmoTransforms[oCore + 3] = py - 64.0 * coreScale;
      atmoColors[slot] =
          ((0.75 * g * 255.0).round().clamp(0, 255) << 24) | 0xDEFFFC;
      slot++;
    }
  }

  void _stepBoatAndLine(
    double dt,
    Size size,
    Offset swirlCenter,
    _DemoPhase phase,
  ) {
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);

    final boatLen = w * 0.20;
    final halfLen = boatLen * 0.5;
    boatX = w * 0.486 + math.sin(_time * 0.42) * 4.5 * s;
    final yBow = surfaceYAt(boatX - halfLen, size, _time);
    final yStern = surfaceYAt(boatX + halfLen, size, _time);
    final targetY = (yBow + yStern) * 0.5 - 0.3 * s;
    final targetAngle =
        -0.068 + math.atan2(yStern - yBow, math.max(boatLen, 1.0)) * 0.95;

    _boatTugImpulse *= math.exp(-3.2 * dt);
    _boatVelY +=
        ((targetY + _boatTugImpulse - boatY) * 28.0 - _boatVelY * 7.5) * dt;
    boatY += _boatVelY * dt;
    _boatAngularVel +=
        ((targetAngle - boatAngle) * 24.0 - _boatAngularVel * 6.2) * dt;
    boatAngle += _boatAngularVel * dt;

    final anchor = boatLineAnchor;
    final baseLen = math.max(10.0 * s, swirlCenter.dy * h - anchor.dy);
    var activeLen = baseLen;
    var reelT = 0.0;
    if (phase == _DemoPhase.trashReelUp) {
      reelT = Curves.easeInOutCubic.transform(trashProgress.clamp(0.0, 1.0));
      activeLen = baseLen * (1.0 - reelT * 0.86);
    } else if (phase == _DemoPhase.trashBlink) {
      reelT = 1.0;
      activeLen = baseLen * 0.14;
    }
    final segLen = activeLen / (lineNodeCount - 1);

    final isReeling =
        phase == _DemoPhase.trashReelUp || phase == _DemoPhase.trashBlink;
    final damping = math.exp(-(isReeling ? 6.4 : 4.2) * dt).clamp(0.70, 0.97);
    final dtSq = dt * dt;
    _snagPullX *= math.exp(-4.5 * dt);
    _snagPullY *= math.exp(-4.5 * dt);

    lineX[0] = anchor.dx;
    lineY[0] = anchor.dy;
    _linePrevX[0] = anchor.dx;
    _linePrevY[0] = anchor.dy;

    final minReelVy = -110.0 * s * dt;
    for (var i = 1; i < lineNodeCount; i++) {
      final curX = lineX[i];
      final curY = lineY[i];
      final vx = (curX - _linePrevX[i]) * damping;
      var vy = (curY - _linePrevY[i]) * damping;
      if (isReeling && vy < minReelVy) {
        vy = minReelVy;
      }
      _linePrevX[i] = curX;
      _linePrevY[i] = curY;

      final depthFrac = i / (lineNodeCount - 1);
      final flowScale = isReeling ? (0.35 * (1.0 - reelT * 0.6)) : 1.0;
      final currentAx = (math.sin(_time * 0.92 - depthFrac * 2.1) * 44.0 +
              math.cos(_time * 1.54 + depthFrac * 1.4) * 18.0) *
          s *
          flowScale;
      final gravityAy = (isReeling ? 260.0 : 220.0) * s;

      var ax = currentAx;
      var ay = gravityAy;
      if (isReeling) {
        ax += (anchor.dx - curX) * (8.0 + 16.0 * reelT);
      }
      if (i == lineNodeCount - 1 && phase == _DemoPhase.trashSnag) {
        ax += _snagPullX;
        ay += _snagPullY;
      }

      lineX[i] = curX + vx + ax * dtSq;
      var nextY = curY + vy + ay * dtSq;
      // Giữ mọi đốt dây câu luôn nằm dưới đáy thuyền, triệt tiêu quán tính vọt ngược qua mí mắt trên.
      final minNodeY = anchor.dy + segLen * i * 0.45;
      if (nextY < minNodeY) {
        nextY = minNodeY;
        if (_linePrevY[i] > minNodeY) _linePrevY[i] = minNodeY;
      }
      lineY[i] = nextY;
    }

    final constraintIters = isReeling || phase == _DemoPhase.trashSnag ? 6 : 4;
    for (var iter = 0; iter < constraintIters; iter++) {
      lineX[0] = anchor.dx;
      lineY[0] = anchor.dy;
      for (var i = 1; i < lineNodeCount; i++) {
        final dx = lineX[i] - lineX[i - 1];
        final dy = lineY[i] - lineY[i - 1];
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 1e-4) {
          lineY[i] = lineY[i - 1] + segLen;
          continue;
        }
        final diff = (dist - segLen) / dist;
        if (i == 1) {
          lineX[i] -= dx * diff;
          lineY[i] -= dy * diff;
        } else {
          final corrX = dx * diff * 0.5;
          final corrY = dy * diff * 0.5;
          lineX[i - 1] += corrX;
          lineY[i - 1] += corrY;
          lineX[i] -= corrX;
          lineY[i] -= corrY;
        }
        final floorY = math.max(
          anchor.dy + 1.0,
          lineY[i - 1] + segLen * 0.25,
        );
        if (lineY[i] < floorY) {
          lineY[i] = floorY;
        }
      }
    }

    if (isReeling) {
      for (var i = 1; i < lineNodeCount; i++) {
        final minNodeY = anchor.dy + segLen * i * 0.35;
        if (lineY[i] < minNodeY) lineY[i] = minNodeY;
        if (_linePrevY[i] < anchor.dy) _linePrevY[i] = lineY[i];
      }
    }

    final tipDx = lineX[lineNodeCount - 1] - lineX[lineNodeCount - 2];
    final tipDy = lineY[lineNodeCount - 1] - lineY[lineNodeCount - 2];
    final targetHookAngle = -math.atan2(tipDx, math.max(tipDy, 0.5)) * 0.85 +
        math.sin(_time * 1.4) * 0.04;
    hookAngle += (targetHookAngle - hookAngle) * (1.0 - math.exp(-10.0 * dt));
  }

  void _stepTrashBag(
    double dt,
    Size size,
    Offset swirlCenter,
    _DemoPhase phase, {
    required double irisRadiusFactor,
    required bool clockwise,
  }) {
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    bagBillowPhase += dt * (3.2 + _bagFishTurbulence * 3.0);

    final tipX = lineX[lineNodeCount - 1];
    final tipY = lineY[lineNodeCount - 1];
    final snagTargetX = tipX - math.sin(hookAngle) * 5.2 * s;
    final snagTargetY = tipY + math.cos(hookAngle) * 5.6 * s;

    final tipVx = (tipX - _prevHookTipX) / math.max(dt, 1e-3);
    final tipVy = (tipY - _prevHookTipY) / math.max(dt, 1e-3);
    _prevHookTipX = tipX;
    _prevHookTipY = tipY;

    if (!trashActive) {
      hookAlpha = 1.0;
      bagAlpha = 0.0;
      snagRipple = -1.0;
      final wakeDecay = math.exp(-4.5 * dt);
      _bagFishBuffetX *= wakeDecay;
      _bagFishBuffetY *= wakeDecay;
      _bagFishTurbulence *= wakeDecay;
      return;
    }

    switch (phase) {
      case _DemoPhase.trashDriftIn:
        hookAlpha = 1.0;
        final p = trashProgress.clamp(0.0, 1.0);
        bagAlpha = (p / 0.14).clamp(0.0, 1.0);
        snagRipple = -1.0;

        final toX = snagTargetX - bagX;
        final toY = snagTargetY - bagY;
        final remainingSec = math.max(0.25, (1.0 - p) * 7.2);
        final eddyVy =
            math.sin(_time * 1.45 + bagX * 0.025) * 10.5 * s * (1.0 - p * 0.65);

        final swDx = bagX - swirlCenter.dx * size.width;
        final swDy = bagY - swirlCenter.dy * h;
        final distC = math.sqrt(swDx * swDx + swDy * swDy);
        final rNorm = distC / math.max(h * irisRadiusFactor, 1.0);
        var vortexVx = 0.0;
        var vortexVy = 0.0;
        if (rNorm > 0.36 && rNorm < 1.12 && distC > 1.0) {
          final ringBand =
              math.sin(((rNorm - 0.36) / 0.76).clamp(0.0, 1.0) * math.pi);
          final ringFade = 1.0 - ((p - 0.58) / 0.36).clamp(0.0, 1.0);
          final swirlDir = clockwise ? 1.0 : -1.0;
          final tanX = -swirlDir * swDy / distC;
          final tanY = swirlDir * swDx / distC;
          final vortexSpeed = 19.0 * s * ringBand * ringFade;
          vortexVx = tanX * vortexSpeed + _bagFishBuffetX * ringFade;
          vortexVy = tanY * vortexSpeed + _bagFishBuffetY * ringFade;
          bagOmega += math.sin(_time * 6.4) * _bagFishTurbulence * 1.8 * dt;
        }

        final desiredVx = toX / remainingSec + vortexVx;
        final desiredVy = toY / remainingSec + eddyVy + vortexVy;

        final blend = (1.0 - math.exp(-2.8 * dt)).clamp(0.0, 1.0);
        bagVx += (desiredVx - bagVx) * blend;
        bagVy += (desiredVy - bagVy) * blend;
        final speed = math.sqrt(bagVx * bagVx + bagVy * bagVy);
        final dragFactor = math.exp(-(0.65 + 0.012 * speed) * dt);
        bagVx *= dragFactor;
        bagVy *= dragFactor;

        bagX += bagVx * dt;
        bagY += bagVy * dt;

        final targetTilt = (bagVy * 0.012 - bagVx * 0.008).clamp(-0.34, 0.34) +
            math.sin(_time * 1.65) * 0.09;
        bagOmega += ((targetTilt - bagAngle) * 14.0 - bagOmega * 5.2) * dt;
        bagAngle += bagOmega * dt;

        final lagLerp = 1.0 - math.exp(-6.5 * dt);
        bagSkirtLagX += (-bagVx * 0.16 - bagSkirtLagX) * lagLerp;
        bagSkirtLagY += (-bagVy * 0.16 + 1.2 * s - bagSkirtLagY) * lagLerp;
        bagHandleLagX += (-bagVx * 0.10 - bagHandleLagX) * lagLerp;
        bagHandleLagY += (-bagVy * 0.08 - bagHandleLagY) * lagLerp;
        final targetStretch =
            (1.0 + (speed / (180.0 * s)) * 0.14).clamp(0.92, 1.18);
        bagStretch += (targetStretch - bagStretch) * lagLerp;
        break;

      case _DemoPhase.trashSnag:
        hookAlpha = 1.0;
        bagAlpha = 1.0;
        snagRipple = trashProgress.clamp(0.0, 1.0);
        bagX = snagTargetX;
        bagY = snagTargetY + 4.2 * s;
        bagVx = tipVx;
        bagVy = tipVy;

        final springAlpha = 1.0 - math.exp(-7.0 * dt);
        final pendTarget = (-tipVx * 0.0045).clamp(-0.42, 0.42);
        bagOmega += ((pendTarget - bagAngle) * 22.0 - bagOmega * 4.2) * dt;
        bagAngle += bagOmega * dt;
        bagSkirtLagX += (-tipVx * 0.08 - bagSkirtLagX) * springAlpha;
        bagSkirtLagY += (2.8 * s - bagSkirtLagY) * springAlpha;
        bagHandleLagX *= math.exp(-8.0 * dt);
        bagHandleLagY *= math.exp(-8.0 * dt);
        bagStretch += (1.10 - bagStretch) * springAlpha;
        break;

      case _DemoPhase.trashReelUp:
        snagRipple = -1.0;
        final p = trashProgress.clamp(0.0, 1.0);
        // Mờ tan êm dưới bóng đáy thuyền ngay trong lòng mắt (không vượt quá mặt nước/mí trên).
        final exitFade = p > 0.56 ? (1.0 - (p - 0.56) / 0.30) : 1.0;
        bagAlpha = exitFade.clamp(0.0, 1.0);
        hookAlpha = p > 0.72 ? (1.0 - (p - 0.72) / 0.20).clamp(0.0, 1.0) : 1.0;

        bagX = snagTargetX;
        bagY = math.max(boatY + 5.5 * s, snagTargetY + 4.8 * s);
        bagVx = tipVx;
        bagVy = tipVy;

        final lagAlpha = 1.0 - math.exp(-8.5 * dt);
        final pendTarget =
            (-tipVx * 0.004 + math.sin(_time * 4.8) * 0.05).clamp(-0.35, 0.35);
        bagOmega += ((pendTarget - bagAngle) * 24.0 - bagOmega * 5.0) * dt;
        bagAngle += bagOmega * dt;

        final upwardSpeed = (-tipVy).clamp(0.0, 180.0 * s);
        final targetLagY =
            (2.6 * s + upwardSpeed * 0.045).clamp(1.5 * s, 7.2 * s);
        bagSkirtLagX += (-tipVx * 0.06 - bagSkirtLagX) * lagAlpha;
        bagSkirtLagY += (targetLagY - bagSkirtLagY) * lagAlpha;
        bagHandleLagX += (-tipVx * 0.04 - bagHandleLagX) * lagAlpha;
        bagHandleLagY += (-1.2 * s - bagHandleLagY) * lagAlpha;
        final targetStretch =
            (1.08 + (upwardSpeed / (90.0 * s)) * 0.22).clamp(1.04, 1.32);
        bagStretch += (targetStretch - bagStretch) * lagAlpha;
        break;

      case _DemoPhase.trashBlink:
        snagRipple = -1.0;
        hookAlpha = 0.0;
        bagAlpha = 0.0;
        break;

      case _DemoPhase.idle:
      case _DemoPhase.idleBlink:
      case _DemoPhase.scatterDelay:
      case _DemoPhase.scatterBlink:
        snagRipple = -1.0;
        hookAlpha = 1.0;
        bagAlpha = 0.0;
        break;
    }

    final wakeDecay = math.exp(-4.5 * dt);
    _bagFishBuffetX *= wakeDecay;
    _bagFishBuffetY *= wakeDecay;
    _bagFishTurbulence *= wakeDecay;
  }

  void _stepFish(
    double dt,
    Size size, {
    required Offset swirlCenter,
    required Offset eyeCenter,
    required double eyeRadiusY,
    required double irisRadiusFactor,
    required bool clockwise,
    required _DemoPhase trashPhase,
  }) {
    if (_scattering) _scatterElapsed += dt;
    final w = size.width;
    final h = size.height;
    final s = (h / 202.0).clamp(0.65, 1.6);
    final cx = swirlCenter.dx * w;
    final cy = swirlCenter.dy * h;
    final rCircle = h * irisRadiusFactor;
    final widthScale = (w / 360.0).clamp(0.75, 1.35);
    final damping = (1.0 - 0.90 * dt).clamp(0.0, 1.0);
    final fleeDamping = math.exp(-1.10 * dt).clamp(0.0, 1.0);
    final dir = clockwise ? 1.0 : -1.0;
    final turnT = _scattering ? (_scatterElapsed / 0.10).clamp(0.0, 1.0) : 1.0;

    final eyeCx = eyeCenter.dx * w;
    final eyeCy = eyeCenter.dy * h;
    final eyeB = eyeRadiusY * h;
    final topY = eyeCy - _DemoBlinkPainter._openUpper * eyeB;
    final bottomY = eyeCy + _DemoBlinkPainter._openLower * eyeB;
    final meetY = topY + _DemoBlinkPainter._upperShare * (bottomY - topY);
    final cornerY = meetY - _DemoBlinkPainter._closedBow * eyeB;
    final eyeHw = w * _DemoBlinkPainter._halfWidthFactor;
    final lidFadeBand = math.max(14.0, eyeB * 0.24);
    final sideFadeBand = math.max(20.0, w * 0.07);
    final eyeRx = w * 0.46;
    final eyeRy = eyeB * 1.22;

    if (trashPhase == _DemoPhase.trashSnag) {
      _snagWaveRadius += rCircle * 2.35 * dt;
    }

    final anchor = boatLineAnchor;
    final bagInteract = trashActive &&
        bagAlpha > 0.05 &&
        (trashPhase == _DemoPhase.trashDriftIn ||
            trashPhase == _DemoPhase.trashSnag);
    final leadX = bagX + bagVx * 0.22;
    final leadY = bagY + bagVy * 0.22;
    final senseRadius = 58.0 * s;
    final coreRadius = 25.0 * s;
    final hardRadius = 21.0 * s;
    final halfPiDir = clockwise ? math.pi * 0.5 : -math.pi * 0.5;
    final idleDrag = math.exp(-3.3 * dt);
    final nearBagDrag = math.exp(-2.8 * dt);
    final fleeTurnAlpha = (1.0 - math.exp(-12.5 * dt)).clamp(0.0, 1.0);
    final idleTurnAlpha = (1.0 - math.exp(-8.5 * dt)).clamp(0.0, 1.0);
    final invW = 1.0 / math.max(w, 1.0);
    final invH = 1.0 / math.max(h, 1.0);
    final invRCircle = 1.0 / math.max(rCircle, 1.0);

    var buffetAccX = 0.0;
    var buffetAccY = 0.0;
    var turbAcc = 0.0;

    for (var i = 0; i < fishCount; i++) {
      final o = i * 4;
      final inFlight = _scattering || _fishSpooked[i] == 1;
      if (inFlight && _fled[i] == 1) {
        fishTransforms[o] = 0.0;
        fishTransforms[o + 1] = 0.0;
        fishTransforms[o + 2] = 0.0;
        fishTransforms[o + 3] = 0.0;
        fishColors[i] = 0;
        continue;
      }

      double px;
      double py;
      double heading;
      double rimFade = 1.0;
      double swimRateMult = 1.0;
      double shockGlint = 0.0;

      if (_scattering) {
        _velX[i] *= damping;
        _velY[i] *= damping;
        px = _curX[i] + _velX[i] * dt;
        py = _curY[i] + _velY[i] * dt;
        final diff = math.atan2(
          math.sin(_targetHeading[i] - _startHeading[i]),
          math.cos(_targetHeading[i] - _startHeading[i]),
        );
        heading = _startHeading[i] + diff * turnT;
        swimRateMult = 1.85;
      } else if (_fishSpooked[i] == 1) {
        _velX[i] *= fleeDamping;
        _velY[i] *= fleeDamping;
        px = _curX[i] + _velX[i] * dt;
        py = _curY[i] + _velY[i] * dt;
        _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
        final diff = math.atan2(
          math.sin(_targetHeading[i] - _curHeading[i]),
          math.cos(_targetHeading[i] - _curHeading[i]),
        );
        heading = _curHeading[i] + diff * fleeTurnAlpha;
        swimRateMult = 2.15;
        shockGlint = 0.20;
      } else {
        var ang = _angle[i] + dir * _angSpeed[i] * _settleBoost * dt;
        ang %= math.pi * 2.0;
        if (ang < 0) ang += math.pi * 2.0;
        _angle[i] = ang;

        final bob = math.sin(_time * 1.15 + _radialBobPhase[i]) * 0.016;
        var radiusNorm = (_orbitR[i] + bob).clamp(0.37, 1.04);
        if (trashPhase == _DemoPhase.trashReelUp) {
          radiusNorm = (radiusNorm + 0.05 * trashProgress).clamp(0.37, 1.08);
        }

        final r = rCircle * radiusNorm;
        final ca = math.cos(ang);
        final sa = math.sin(ang);
        final baseX = cx + ca * r;
        final baseY = cy + sa * r;
        final orbitalHeading = ang + halfPiDir;
        final hasAvoidState = _avoidX[i] != 0.0 ||
            _avoidY[i] != 0.0 ||
            _avoidVx[i] != 0.0 ||
            _avoidVy[i] != 0.0 ||
            _panicEnergy[i] != 0.0;

        if (!bagInteract &&
            trashPhase != _DemoPhase.trashSnag &&
            trashPhase != _DemoPhase.trashReelUp &&
            !hasAvoidState) {
          // Fast path cho 95% thời gian bơi quỹ đạo bình thường: 0 sqrt/atan2/exp.
          px = baseX;
          py = baseY;
          heading = orbitalHeading;
        } else {
          final orbSpeed = r * dir * _angSpeed[i] * _settleBoost;
          final orbVx = -sa * orbSpeed;
          final orbVy = ca * orbSpeed;

          final curPx = baseX + _avoidX[i];
          final curPy = baseY + _avoidY[i];
          var nearBag = false;

          // A. Né dòng chảy liên tục tích phân vận tốc quanh bịch rác.
          if (bagInteract) {
            final dx = curPx - bagX;
            final dy = curPy - bagY;
            final dist = math.sqrt(dx * dx + dy * dy);
            final ldx = curPx - leadX;
            final ldy = curPy - leadY;
            final leadDist = math.sqrt(ldx * ldx + ldy * ldy);
            final effDist = math.min(dist, leadDist);

            if (effDist < senseRadius) {
              nearBag = true;
              final safeDist = math.max(dist, 0.5);
              final nx = dx / safeDist;
              final ny = dy / safeDist;
              final prox =
                  ((senseRadius - effDist) / senseRadius).clamp(0.0, 1.0);
              final corePush =
                  dist < coreRadius ? (coreRadius - dist) / coreRadius : 0.0;

              final perpX = -ny;
              final perpY = nx;
              final dotSide = perpX * orbVx + perpY * orbVy;
              final sideSign = dotSide.abs() < 2.0
                  ? _fishTurnBias[i]
                  : (dotSide >= 0.0 ? 1.0 : -1.0);
              final flowX = perpX * sideSign;
              final flowY = perpY * sideSign;

              final radialAccel = (prox * prox * 165.0 + corePush * 360.0) * s;
              final tangentialAccel = prox * (1.0 - 0.3 * corePush) * 110.0 * s;
              _avoidVx[i] += (nx * radialAccel + flowX * tangentialAccel) * dt;
              _avoidVy[i] += (ny * radialAccel + flowY * tangentialAccel) * dt;

              _panicEnergy[i] = math.max(
                _panicEnergy[i],
                (prox * 0.55 + corePush * 0.35).clamp(0.0, 0.85),
              );
              buffetAccX += (-nx * 0.45 * s + orbVx * 0.010) * prox;
              buffetAccY += (-ny * 0.45 * s + orbVy * 0.010) * prox;
              turbAcc += prox * 0.055;
            }
          }

          // B. Sóng chấn động lan tỏa theo khoảng cách khi bịch rác mắc câu.
          if (trashPhase == _DemoPhase.trashSnag && _shockReacted[i] == 0) {
            final sx = curPx - _snagShockX;
            final sy = curPy - _snagShockY;
            final sDist = math.sqrt(sx * sx + sy * sy);
            final triggerR = sDist * (0.88 + 0.24 * _fishSensitivity[i]);
            if (_snagWaveRadius >= triggerR) {
              _shockReacted[i] = 1;
              final proxShock = (1.18 - sDist / math.max(rCircle * 1.25, 1.0))
                  .clamp(0.22, 1.0);
              final imp = (62.0 + 78.0 * proxShock) * s;
              final safeSDist = math.max(sDist, 1.0);
              _avoidVx[i] += (sx / safeSDist) * imp;
              _avoidVy[i] += (sy / safeSDist) * imp;
              _panicEnergy[i] = math.max(
                _panicEnergy[i],
                (0.55 + 0.45 * proxShock).clamp(0.0, 1.0),
              );
            }
          }

          // C. Tích phân độ dạt & hồi về quỹ đạo mượt sau khi bịch rác đi qua.
          final springK = nearBag ? 0.55 : 2.4;
          final drag = nearBag ? nearBagDrag : idleDrag;
          _avoidVx[i] = (_avoidVx[i] - _avoidX[i] * springK * dt) * drag;
          _avoidVy[i] = (_avoidVy[i] - _avoidY[i] * springK * dt) * drag;
          _avoidX[i] += _avoidVx[i] * dt;
          _avoidY[i] += _avoidVy[i] * dt;

          if (!nearBag &&
              _avoidX[i].abs() < 0.05 &&
              _avoidY[i].abs() < 0.05 &&
              _avoidVx[i].abs() < 0.05 &&
              _avoidVy[i].abs() < 0.05) {
            _avoidX[i] = 0.0;
            _avoidY[i] = 0.0;
            _avoidVx[i] = 0.0;
            _avoidVy[i] = 0.0;
          }

          if (bagInteract) {
            final adx = (baseX + _avoidX[i]) - bagX;
            final ady = (baseY + _avoidY[i]) - bagY;
            final distAfter = math.sqrt(adx * adx + ady * ady);
            if (distAfter < hardRadius && distAfter > 1e-3) {
              final pushOut = hardRadius - distAfter;
              _avoidX[i] += (adx / distAfter) * pushOut;
              _avoidY[i] += (ady / distAfter) * pushOut;
            }
          }

          final maxOffset = rCircle * 0.58;
          final offSq = _avoidX[i] * _avoidX[i] + _avoidY[i] * _avoidY[i];
          if (offSq > maxOffset * maxOffset) {
            final k = maxOffset / math.sqrt(offSq);
            _avoidX[i] *= k;
            _avoidY[i] *= k;
          }

          px = baseX + _avoidX[i];
          py = baseY + _avoidY[i];

          final totalVx = orbVx + _avoidVx[i];
          final totalVy = orbVy + _avoidVy[i];
          final desiredHeading = (totalVx * totalVx + totalVy * totalVy) > 0.25
              ? math.atan2(totalVy, totalVx)
              : orbitalHeading;
          if (!_fishInitialized || dt <= 0.0) {
            heading = desiredHeading;
          } else {
            final turnAlpha = _panicEnergy[i] > 0.0
                ? (1.0 - math.exp(-(8.5 + 6.5 * _panicEnergy[i]) * dt))
                    .clamp(0.0, 1.0)
                : idleTurnAlpha;
            final hDiff = math.atan2(
              math.sin(desiredHeading - _curHeading[i]),
              math.cos(desiredHeading - _curHeading[i]),
            );
            heading = _curHeading[i] + hDiff * turnAlpha;
          }

          _panicEnergy[i] = math.max(0.0, _panicEnergy[i] - 0.85 * dt);
          swimRateMult = 1.0 + 1.35 * _panicEnergy[i];
          shockGlint = 0.28 * _panicEnergy[i];

          // D. Tách luồng trái/phải & hiệu ứng domino giật mình khi bịch rác bị kéo vụt lên.
          if (trashPhase == _DemoPhase.trashReelUp) {
            final dxBag = px - bagX;
            final dyBag = py - bagY;
            final distBag = math.sqrt(dxBag * dxBag + dyBag * dyBag);
            final segDx = bagX - anchor.dx;
            final segDy = bagY - anchor.dy;
            final segLenSq = segDx * segDx + segDy * segDy;
            final proj = segLenSq > 1.0
                ? (((px - anchor.dx) * segDx + (py - anchor.dy) * segDy) /
                        segLenSq)
                    .clamp(0.0, 1.0)
                : 0.0;
            final closestX = anchor.dx + proj * segDx;
            final closestY = anchor.dy + proj * segDy;
            final dxLine = px - closestX;
            final dyLine = py - closestY;
            final distLine = math.sqrt(dxLine * dxLine + dyLine * dyLine);

            var angFromTop = (ang + math.pi * 0.5) % (math.pi * 2.0);
            if (angFromTop > math.pi) {
              angFromTop = math.pi * 2.0 - angFromTop;
            }
            final waveSpan = ((trashProgress - 0.18) / 0.65).clamp(0.0, 1.0) *
                math.pi *
                0.90;
            final bagTriggerR =
                (44.0 + trashProgress * 58.0 - _fishSensitivity[i] * 18.0) * s;
            final lineTriggerR =
                (28.0 + trashProgress * 36.0 - _fishSensitivity[i] * 14.0) * s;
            final dominoHit = trashProgress > 0.22 &&
                angFromTop < waveSpan &&
                _fishSensitivity[i] < 0.72;

            if (distBag < bagTriggerR || distLine < lineTriggerR || dominoHit) {
              _fishSpooked[i] = 1;
              _startHeading[i] = heading;
              final sideSign = px >= bagX ? 1.0 : -1.0;
              final rxOut = ca;
              final ryOut = sa;
              final rawEx = sideSign * 0.85 + rxOut * 0.65;
              final rawEy = 0.25 + ryOut * 0.55;
              final exLen =
                  math.max(math.sqrt(rawEx * rawEx + rawEy * rawEy), 1e-3);
              final nx = rawEx / exLen;
              final ny = rawEy / exLen;
              final spread = _scatterRandom.nextDouble() * 0.70 - 0.35;
              final cs = math.cos(spread);
              final sn = math.sin(spread);
              final escX = nx * cs - ny * sn;
              final escY = nx * sn + ny * cs;
              final speed =
                  (105.0 + _scatterRandom.nextDouble() * 90.0) * widthScale;
              _velX[i] = totalVx * 0.25 + escX * speed;
              _velY[i] = totalVy * 0.25 + escY * speed;
              _targetHeading[i] = math.atan2(_velY[i], _velX[i]);
              _panicEnergy[i] = 1.0;
              swimRateMult = 2.15;
              shockGlint = 0.20;
            }
          }
        }
      }

      if (_scattering || _fishSpooked[i] == 1) {
        final u = ((px - eyeCx) / math.max(eyeHw, 1.0)).clamp(-1.0, 1.0);
        final arch = (1.0 - 0.85 * u * u).clamp(0.0, 1.0);
        final upperRimY = cornerY + (topY - cornerY) * arch;
        final lowerRimY = cornerY + (bottomY - cornerY) * arch;
        final lidDist = math.min(py - upperRimY, lowerRimY - py);
        final lidFade = (lidDist / lidFadeBand).clamp(0.0, 1.0);

        final sideDist = math.min(px, w - px);
        final sideFade = (sideDist / sideFadeBand).clamp(0.0, 1.0);

        final ex = (px - eyeCx) / math.max(eyeRx, 1.0);
        final ey = (py - eyeCy) / math.max(eyeRy, 1.0);
        final eDist = math.sqrt(ex * ex + ey * ey);
        final ellipseFade = ((1.0 - eDist) / 0.22).clamp(0.0, 1.0);

        rimFade = math.min(lidFade, math.min(sideFade, ellipseFade));
        if (rimFade <= 0.01) {
          _fled[i] = 1;
          fishTransforms[o] = 0.0;
          fishTransforms[o + 1] = 0.0;
          fishTransforms[o + 2] = 0.0;
          fishTransforms[o + 3] = 0.0;
          fishColors[i] = 0;
          continue;
        }
      }

      _curX[i] = px;
      _curY[i] = py;
      _curHeading[i] = heading;

      var phase = _swimPhase[i] + _swimFreq[i] * swimRateMult * dt;
      if (phase >= 8.0) phase %= 8.0;
      _swimPhase[i] = phase;
      final frame = phase.floor() & 7;

      final depth = _depth[i];
      final isDeepLayer = depth < 0.48;
      final nx = ((px - cx) * invRCircle).clamp(-1.0, 1.0);
      final ny = ((py - cy) * invRCircle).clamp(-1.0, 1.0);
      final sun = (0.40 + 0.40 * nx - 0.36 * ny).clamp(0.0, 1.0);

      // Sunbeam Subsurface Bloom tối ưu không dùng atan2/sqrt: bỏ qua nửa trái ngoài nón nắng.
      final fxNorm = px * invW;
      final fyNorm = py * invH;
      var beamBloom = 0.0;
      final dsy = fyNorm - 0.055;
      if (dsy > 0.02) {
        final dsx = (fxNorm - 0.695) * 1.778;
        final absX = dsx.abs();
        if (absX < dsy * 0.72) {
          final relAngle = -dsx / dsy;
          final beamAlign =
              (1.0 - (relAngle + 0.0108).abs() * 1.613).clamp(0.0, 1.0);
          if (beamAlign > 0.0) {
            final sunDist =
                dsy >= absX ? dsy + 0.414 * absX : absX + 0.414 * dsy;
            final beamShaft = 0.62 +
                0.38 * math.sin((1.5708 + relAngle) * 16.0 + _time * 0.85);
            beamBloom = beamAlign *
                beamAlign *
                beamShaft *
                (1.0 - sunDist * 0.72).clamp(0.22, 1.0);
          }
        }
      }
      final shadowDip = ((0.46 - fxNorm) * 1.4).clamp(0.0, 0.28);

      final glint =
          (math.sin(_time * 2.4 + _shimmerPhase[i] + _angle[i] * 2.0) + 1.0) *
              0.5;
      final light = (depth * 0.48 +
              sun * 0.28 +
              glint * 0.12 +
              beamBloom * 0.42 +
              shockGlint -
              shadowDip)
          .clamp(0.0, 1.0);

      final outerSoft = _orbitR[i] > 0.92
          ? (1.0 - (_orbitR[i] - 0.92) / 0.22).clamp(0.68, 1.0)
          : 1.0;
      final innerSoft = _orbitR[i] < 0.44
          ? (0.78 + ((_orbitR[i] - 0.38) / 0.06).clamp(0.0, 1.0) * 0.22)
          : 1.0;
      final edgeSoft = outerSoft * innerSoft;

      // Chiều sâu nước: lớp cá sâu hòa vào sắc xanh đại dương dịu mắt, lớp gần sắc & ánh bạc.
      final baseAlpha = isDeepLayer
          ? (122 + 54 * (depth / 0.48) + 26 * sun + 24 * beamBloom)
          : (192 +
              52 * ((depth - 0.48) / 0.52) * 0.72 +
              16 * sun +
              18 * beamBloom);
      final alpha = (baseAlpha * edgeSoft * rimFade).round().clamp(0, 255);
      final red = isDeepLayer
          ? (78 + 106 * light).round().clamp(78, 226)
          : (108 + 147 * light).round().clamp(108, 255);
      final green = isDeepLayer
          ? (154 + 80 * light).round().clamp(154, 242)
          : (170 + 85 * light).round().clamp(170, 255);
      final blue = isDeepLayer
          ? (202 + 50 * light).round().clamp(202, 255)
          : (208 + 47 * light).round().clamp(208, 255);
      fishColors[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;

      final shrinkAtRim = inFlight ? (0.78 + 0.22 * rimFade) : 1.0;
      final scale = _sizeScale[i] * widthScale * shrinkAtRim;
      final scos = math.cos(heading) * scale;
      final ssin = math.sin(heading) * scale;
      fishTransforms[o] = scos;
      fishTransforms[o + 1] = ssin;
      fishTransforms[o + 2] = px - scos * _anchorX + ssin * _anchorY;
      fishTransforms[o + 3] = py - ssin * _anchorX - scos * _anchorY;

      final left = frame * 256.0;
      final rowTop = isDeepLayer ? 128.0 : 0.0;
      fishRects[o] = left;
      fishRects[o + 1] = rowTop;
      fishRects[o + 2] = left + 256.0;
      fishRects[o + 3] = rowTop + 128.0;
    }

    if (bagInteract && dt > 0.0) {
      final wakeBlend = (1.0 - math.exp(-7.0 * dt)).clamp(0.0, 1.0);
      final maxBuffet = 22.0 * s;
      _bagFishBuffetX +=
          (buffetAccX.clamp(-maxBuffet, maxBuffet) - _bagFishBuffetX) *
              wakeBlend;
      _bagFishBuffetY +=
          (buffetAccY.clamp(-maxBuffet, maxBuffet) - _bagFishBuffetY) *
              wakeBlend;
      _bagFishTurbulence +=
          (turbAcc.clamp(0.0, 1.4) - _bagFishTurbulence) * wakeBlend;
    }
  }

  /// Bước di chuyển cho 14 bóng cá nền sâu ở xa (ngoài vòng tròn) bơi lững lờ xuôi dòng
  /// qua rạn san hô và luồng nắng, tạo chiều sâu đại dương sống động hoàn toàn.
  void _stepBgFish(
    double dt,
    Size size, {
    required Offset eyeCenter,
    required double eyeRadiusY,
  }) {
    final w = size.width;
    final h = size.height;
    final widthScale = (w / 360.0).clamp(0.75, 1.35);
    final eyeCx = eyeCenter.dx * w;
    final eyeCy = eyeCenter.dy * h;
    final eyeRx = w * 0.46;
    final eyeRy = eyeRadiusY * h * 1.18;

    for (var i = 0; i < bgFishCount; i++) {
      var nx = _bgFishX[i] + _bgFishVx[i] * dt;
      if (nx > 1.06) nx -= 1.12;
      if (nx < -0.06) nx += 1.12;
      _bgFishX[i] = nx;

      final bobFreq = 0.72 + (i % 3) * 0.16;
      final bobOffset = math.sin(_time * bobFreq + _bgFishBob[i]) * 0.018;
      final bobDeriv =
          math.cos(_time * bobFreq + _bgFishBob[i]) * 0.018 * bobFreq;
      final ny = (_bgFishY[i] + bobOffset).clamp(0.24, 0.88);
      final px = nx * w;
      final py = ny * h;

      // Tính góc bơi mềm theo đường lượn dọc (luôn hướng sang phải nên vây lưng tự nhiên).
      final vxPx = _bgFishVx[i] * w;
      final vyPx = bobDeriv * h;
      final heading = math.atan2(vyPx, math.max(vxPx, 1.0)).clamp(-0.24, 0.24);

      var swim = _bgFishSwim[i] + (5.2 + (i % 4) * 0.45) * dt;
      if (swim >= 8.0) swim %= 8.0;
      _bgFishSwim[i] = swim;
      final frame = swim.floor() & 7;

      // Mờ êm ở 2 khóe mắt và viền elip để không lộ điểm xuất hiện/biến mất.
      final ex = (px - eyeCx) / math.max(eyeRx, 1.0);
      final ey = (py - eyeCy) / math.max(eyeRy, 1.0);
      final eDist = math.sqrt(ex * ex + ey * ey);
      final ellipseFade = ((1.0 - eDist) / 0.24).clamp(0.0, 1.0);
      final edgeXFade = (math.min(nx, 1.0 - nx) / 0.12).clamp(0.0, 1.0);
      final fade = ellipseFade * edgeXFade;

      final o = i * 4;
      if (fade <= 0.01) {
        bgFishTransforms[o] = 0.0;
        bgFishTransforms[o + 1] = 0.0;
        bgFishTransforms[o + 2] = 0.0;
        bgFishTransforms[o + 3] = 0.0;
        bgFishColors[i] = 0;
        continue;
      }

      // Cá đi qua vùng nắng sáng bên phải mang sắc bóng ngược nắng rõ nét hơn, bên trái dịu sáng xanh nước sâu.
      final rightSun = ((nx - 0.38) / 0.44).clamp(0.0, 1.0);
      final alpha = ((165 + 65 * rightSun) * fade).round().clamp(0, 236);
      final red = (82 - 64 * rightSun).round().clamp(14, 92);
      final green = (168 - 98 * rightSun).round().clamp(62, 182);
      final blue = (212 - 102 * rightSun).round().clamp(100, 224);
      bgFishColors[i] = (alpha << 24) | (red << 16) | (green << 8) | blue;

      final scale = _bgFishScale[i] * widthScale;
      final scos = math.cos(heading) * scale;
      final ssin = math.sin(heading) * scale;
      bgFishTransforms[o] = scos;
      bgFishTransforms[o + 1] = ssin;
      bgFishTransforms[o + 2] = px - scos * _anchorX + ssin * _anchorY;
      bgFishTransforms[o + 3] = py - ssin * _anchorX - scos * _anchorY;

      final left = frame * 256.0;
      bgFishRects[o] = left;
      bgFishRects[o + 1] = 128.0;
      bgFishRects[o + 2] = left + 256.0;
      bgFishRects[o + 3] = 256.0;
    }
  }

  void _stepBubbles(double dt, Size boxSize) {
    final w = boxSize.width;
    final h = boxSize.height;
    for (var i = 0; i < bubbleCount; i++) {
      var y = _bubbleY[i] - _bubbleSpeed[i] * dt;
      if (y < 0.40) y += 0.64;
      _bubbleY[i] = y;
      final px = _bubbleX[i] * w + math.sin(_time * 0.9 + _bubblePhase[i]) * 7;
      final py = y * h;
      final scale = _bubbleScale[i];
      final o = i * 4;
      bubbleTransforms[o] = scale;
      bubbleTransforms[o + 1] = 0.0;
      bubbleTransforms[o + 2] = px - 64.0 * scale;
      bubbleTransforms[o + 3] = py - 64.0 * scale;

      // Chỉ lấp lánh dịu ở nền tối bên dưới mí mắt, không tạo bọt tròn phẳng trong lòng mắt.
      final belowEyeFade = ((y - 0.44) / 0.14).clamp(0.0, 1.0);
      final bottomFade = ((1.0 - y) * 5.0).clamp(0.0, 1.0);
      final twinkle = 0.45 + 0.55 * math.sin(_time * 1.9 + _bubblePhase[i]);
      final alpha =
          (belowEyeFade * bottomFade * twinkle * 88).round().clamp(0, 255);
      bubbleColors[i] = (alpha << 24) | 0x8CEEFD;
    }
  }
}
