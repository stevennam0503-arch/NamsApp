#include <flutter/runtime_effect.glsl>

// Tầng 4 — The Sunken Wreck (Đèn Pin Thợ Lặn Mờ Ảo Trong Bóng Tối Đáy Biển).
// Deliberately DIM, moody, murky deep-sea diver's torchlight:
// - Untouched abyss sits in haunting near-total darkness (~1.4% eerie silhouette).
// - Touch/drag casts a tight, low-exposure turbid underwater beam (NO blinding
//   white floodlight, NO stadium glare) softly uncovering rusted steel & barnacles.
// - Subtle marine snow glints faintly strictly inside the dim light cone.

uniform vec2 uSize;          // [0..1]
uniform vec4 uUvRect;        // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;         // [6]
uniform float uReveal;       // [7] 0..1 gradual 0->4.5s atmospheric arrival

// Active touch/drag dim diver flashlight
uniform vec2 uTouchPos;      // [8..9]  normalized 0..1
uniform float uTouchPower;   // [10]    0..1 smooth fade

// Secondary trailing beam linger
uniform vec2 uTrailPos;      // [11..12] normalized 0..1
uniform float uTrailPower;   // [13]     0..1 smooth fade

// Soft muted deep-water search sweep
uniform vec2 uScanOrigin;    // [14..15] normalized 0..1
uniform float uScanProgress; // [16]     0..1 (>= 1.0 inactive)

// Subtle distant deep-water ambient drift every 7-14s
uniform vec2 uAmbientPos;    // [17..18] normalized 0..1
uniform float uAmbientPower; // [19]     0..1

uniform sampler2D uWreckTex; // sampler 0

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(234.34, 435.345));
  p += dot(p, p + 34.23);
  return fract(p.x * p.y);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
    mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
    u.y
  );
}

float subtleCaustics(vec2 uv, float t) {
  float n1 = noise(uv * 11.0 + vec2(t * 0.30, -t * 0.18));
  float n2 = noise(uv * 17.0 - vec2(t * 0.22, t * 0.26) + vec2(n1 * 1.1));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 4.0);
}

float marineSnowLayer(vec2 uv, float scale, vec2 drift, float seed) {
  vec2 p = uv * scale + drift;
  vec2 cell = floor(p);
  vec2 f = fract(p);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 19.3);
  vec2 center = vec2(0.18 + 0.64 * h1, 0.18 + 0.64 * h2);
  float d = length(f - center);
  float radius = 0.026 + 0.042 * hash21(cell + seed + 7.1);
  float speck = smoothstep(radius, radius * 0.15, d);
  float densityGate = step(0.66, hash21(cell + seed + 41.7));
  return speck * densityGate * (0.40 + 0.60 * h2);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  // Subtle heavy deep-water micro-refraction
  float wobbleX = sin(uv.y * 12.0 + uTime * 0.45) * 0.0009;
  float wobbleY = cos(uv.x * 10.0 - uTime * 0.36) * 0.0008;
  vec2 coverUv = uUvRect.xy + (uv + vec2(wobbleX, wobbleY)) * uUvRect.zw;
  vec3 wreckPhoto = texture(uWreckTex, clamp(coverUv, 0.001, 0.999)).rgb;

  // Natural unboosted deep-water albedo (NEVER overexposed!)
  float lum = dot(wreckPhoto, vec3(0.299, 0.587, 0.114));
  vec3 wreckAlbedo = wreckPhoto * 0.92;

  // Near-pitch-black abyssal trench base
  vec3 abyssInk = mix(
    vec3(0.002, 0.008, 0.017),
    vec3(0.001, 0.004, 0.009),
    uv.y
  );

  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);

  vec2 dAmb = vec2((uv.x - uAmbientPos.x) * aspect, uv.y - uAmbientPos.y);
  float distAmb = length(dAmb);

  // 1. DIM, TIGHT, MURKY-WATER DIVER'S FLASHLIGHT (intimate & eerie!)
  float turbidity = 0.80 + 0.36 * noise(uv * 6.0 + vec2(uTime * 0.10, -uTime * 0.08));
  float beamCore = exp(-distTouch * distTouch * 56.0) * uTouchPower;
  float beamCone = exp(-distTouch * distTouch * 16.5) * uTouchPower * turbidity;
  float beamScatter = exp(-distTouch * 4.8) * uTouchPower * 0.22 * turbidity;

  float trailCone = exp(-distTrail * distTrail * 18.0) * uTrailPower * 0.34;
  float trailScatter = exp(-distTrail * 5.2) * uTrailPower * 0.10;

  // 2. Soft muted deep-water search sweep (subtle ghostly reveal, not bright laser)
  float scanWave = 0.0;
  float scanWake = 0.0;
  if (uScanProgress > 0.0 && uScanProgress < 1.0) {
    vec2 dScan = vec2((uv.x - uScanOrigin.x) * aspect, uv.y - uScanOrigin.y);
    float distScan = length(dScan);
    float radius = uScanProgress * 1.38;
    float edge = distScan - radius;
    float env = (1.0 - uScanProgress) * smoothstep(0.0, 0.10, uScanProgress);
    scanWave = exp(-edge * edge * 140.0) * env * 0.48;
    scanWake = exp(-max(0.0, -edge) * 7.2) * step(edge, 0.04) * env * 0.34;
  }

  // 3. Very quiet distant deep-water drift shaft every 7-14s
  float ambCone = exp(-distAmb * distAmb * 8.5) * uAmbientPower * 0.22 * turbidity;
  float ambHaze = exp(-distAmb * 3.8) * uAmbientPower * 0.07;

  // Cap direct beam strictly at 0.68 -> moody murky diver's torch, ZERO glare!
  float directBeam = clamp(
    beamCore * 0.42 + beamCone * 0.48 + trailCone * 0.42 + scanWave * 0.56 + scanWake * 0.45 + ambCone,
    0.0,
    0.68
  );
  float volumetricFog = clamp(
    beamScatter + trailScatter + ambHaze + scanWave * 0.10,
    0.0,
    0.45
  );

  // Barely perceptible eerie phantom outline (~1.5%) in darkness
  float ghostlyPresence = (0.012 + 0.010 * smoothstep(0.25, 0.90, uv.y)) * uReveal;

  float caustic = directBeam > 0.02 ? subtleCaustics(uv, uTime) : 0.0;

  // Muted murky underwater halogen tint (deep slate-blue outer -> soft dim pale-cyan core)
  vec3 torchTint = mix(
    vec3(0.28, 0.52, 0.64),
    vec3(0.68, 0.80, 0.84),
    clamp(beamCore * 1.15 + beamCone * 0.28, 0.0, 1.0)
  );

  vec3 litWreck =
      wreckAlbedo * ghostlyPresence +
      wreckAlbedo * torchTint * directBeam * (0.94 + 0.18 * caustic);

  // Whisper-soft murky water scatter (75% dimmer than before — no white haze!)
  vec3 tyndallFog = vec3(0.08, 0.22, 0.32) * (volumetricFog * 0.20 + beamCore * 0.045);

  // Fine marine snow dust sparkling faintly ONLY inside the dim beam
  float snowVis = clamp(directBeam * 0.85 + volumetricFog * 0.40, 0.0, 0.65);
  float snow = 0.0;
  if (snowVis > 0.02) {
    float s1 = marineSnowLayer(vec2(uv.x * aspect, uv.y), 28.0, vec2(uTime * 0.045, -uTime * 0.028), 1.7);
    float s2 = marineSnowLayer(vec2(uv.x * aspect, uv.y), 48.0, vec2(-uTime * 0.026, uTime * 0.022), 9.4);
    snow = (s1 * 0.70 + s2 * 0.50) * snowVis;
  }
  vec3 snowGlint = vec3(0.56, 0.74, 0.82) * snow * 0.38;

  vec3 scanCrest = vec3(0.32, 0.58, 0.70) * scanWave * (0.04 + lum * 0.22);

  vec3 col = abyssInk + litWreck + tyndallFog + snowGlint + scanCrest;

  float vigY = smoothstep(0.0, 0.12, uv.y) * smoothstep(1.0, 0.88, uv.y);
  col *= mix(0.72, 1.0, vigY);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
