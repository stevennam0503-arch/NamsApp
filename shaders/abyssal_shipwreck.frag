#include <flutter/runtime_effect.glsl>

// Tầng 4 — The Sunken Wreck (Đèn Pin Thợ Lặn Trong Nước Sâu Sapphire-Cobalt).
// Samples `abyssal_wreck.webp` v2 (heroic tilted rusted ship, bridge, mast,
// anchor chain & tiny distant fish specks in deep cobalt water) and simulates
// murky-water diver flashlight volumetric scattering + marine snow glinting
// strictly inside the beam.

uniform vec2 uSize;          // [0..1]
uniform vec4 uUvRect;        // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;         // [6]
uniform float uReveal;       // [7] 0..1 gradual 0->4.5s atmospheric arrival

// Active touch/drag diver flashlight
uniform vec2 uTouchPos;      // [8..9]  normalized 0..1
uniform float uTouchPower;   // [10]    0..1 smooth fade

// Secondary trailing beam linger
uniform vec2 uTrailPos;      // [11..12] normalized 0..1
uniform float uTrailPower;   // [13]     0..1 smooth fade

// Broad underwater headlamp/sonar sweep
uniform vec2 uScanOrigin;    // [14..15] normalized 0..1
uniform float uScanProgress; // [16]     0..1 (>= 1.0 inactive)

// Subtle distant deep-water ambient drift / faint overhead shaft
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
  float n1 = noise(uv * 11.0 + vec2(t * 0.35, -t * 0.22));
  float n2 = noise(uv * 17.0 - vec2(t * 0.26, t * 0.31) + vec2(n1 * 1.15));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.6);
}

float marineSnowLayer(vec2 uv, float scale, vec2 drift, float seed) {
  vec2 p = uv * scale + drift;
  vec2 cell = floor(p);
  vec2 f = fract(p);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 19.3);
  vec2 center = vec2(0.18 + 0.64 * h1, 0.18 + 0.64 * h2);
  float d = length(f - center);
  float radius = 0.032 + 0.052 * hash21(cell + seed + 7.1);
  float speck = smoothstep(radius, radius * 0.15, d);
  float densityGate = step(0.60, hash21(cell + seed + 41.7));
  return speck * densityGate * (0.45 + 0.55 * h2);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  // Subtle living abyssal micro-refraction so water feels physically dense.
  float wobbleX = sin(uv.y * 13.0 + uTime * 0.52) * 0.0011;
  float wobbleY = cos(uv.x * 10.5 - uTime * 0.40) * 0.0009;
  vec2 coverUv = uUvRect.xy + (uv + vec2(wobbleX, wobbleY)) * uUvRect.zw;
  vec3 wreckPhoto = texture(uWreckTex, clamp(coverUv, 0.001, 0.999)).rgb;

  float lum = dot(wreckPhoto, vec3(0.299, 0.587, 0.114));
  vec3 wreckAlbedo = pow(max(wreckPhoto, vec3(0.0)), vec3(0.94)) * 1.24;

  // Deep velvet sapphire-abyss ink base (harmonized with Ocean Eye palette)
  vec3 abyssInk = mix(
    vec3(0.004, 0.015, 0.032),
    vec3(0.002, 0.008, 0.018),
    uv.y
  );

  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);

  vec2 dAmb = vec2((uv.x - uAmbientPos.x) * aspect, uv.y - uAmbientPos.y);
  float distAmb = length(dAmb);

  // 1. Murky-Water Diver Flashlight (soft volumetric cone + Tyndall turbidity)
  float turbidity = 0.86 + 0.28 * noise(uv * 5.0 + vec2(uTime * 0.12, -uTime * 0.09));
  float beamHotspot = exp(-distTouch * distTouch * 26.0) * uTouchPower;
  float beamCone = exp(-distTouch * distTouch * 6.2) * uTouchPower * turbidity;
  float beamScatter = exp(-distTouch * 2.85) * uTouchPower * 0.44 * turbidity;

  float trailCone = exp(-distTrail * distTrail * 7.2) * uTrailPower * 0.58;
  float trailScatter = exp(-distTrail * 3.3) * uTrailPower * 0.22;

  // 2. Broad underwater searchlight sweep across hull, mast & anchor chain
  float scanWave = 0.0;
  float scanWake = 0.0;
  if (uScanProgress > 0.0 && uScanProgress < 1.0) {
    vec2 dScan = vec2((uv.x - uScanOrigin.x) * aspect, uv.y - uScanOrigin.y);
    float distScan = length(dScan);
    float radius = uScanProgress * 1.45;
    float edge = distScan - radius;
    float env = (1.0 - uScanProgress) * smoothstep(0.0, 0.09, uScanProgress);
    scanWave = exp(-edge * edge * 135.0) * env * 0.96;
    scanWake = exp(-max(0.0, -edge) * 6.0) * step(edge, 0.04) * env * 0.65;
  }

  // 3. Quiet distant deep-water drift shaft every 7-14s
  float ambCone = exp(-distAmb * distAmb * 4.8) * uAmbientPower * 0.45 * turbidity;
  float ambHaze = exp(-distAmb * 2.4) * uAmbientPower * 0.16;

  float directBeam = clamp(
    beamHotspot * 0.96 + beamCone * 1.08 + trailCone * 0.85 + scanWave * 1.15 + scanWake * 0.88 + ambCone,
    0.0,
    1.75
  );
  float volumetricFog = clamp(
    beamScatter + trailScatter + ambHaze + scanWave * 0.24,
    0.0,
    1.0
  );

  // Haunting eerie cobalt-abyssal ghost presence (~4.2%) arriving gently over 0..4.5s
  float ghostlyPresence = (0.036 + 0.022 * smoothstep(0.22, 0.92, uv.y)) * uReveal;

  float caustic = directBeam > 0.02 ? subtleCaustics(uv, uTime) : 0.0;

  // Realistic underwater cool-halogen diver beam (zero neon!)
  vec3 torchTint = mix(
    vec3(0.42, 0.76, 0.92),  // turbid deep sapphire-cerulean outer cone
    vec3(0.92, 0.97, 0.98),  // crisp diver LED/halogen inner hotspot
    clamp(beamHotspot * 1.2 + beamCone * 0.35, 0.0, 1.0)
  );

  vec3 litWreck =
      wreckAlbedo * ghostlyPresence +
      wreckAlbedo * torchTint * directBeam * (0.98 + 0.30 * caustic);

  // Murky sapphire-teal Tyndall fog suspended between viewer and hull
  vec3 tyndallFog = vec3(0.14, 0.38, 0.54) * (volumetricFog * 0.34 + beamHotspot * 0.12);

  // Suspended marine snow sparkling strictly inside illuminated pools
  float snowVisibility = clamp(directBeam * 0.92 + volumetricFog * 0.65, 0.0, 1.0);
  float snow = 0.0;
  if (snowVisibility > 0.03) {
    float s1 = marineSnowLayer(vec2(uv.x * aspect, uv.y), 26.0, vec2(uTime * 0.052, -uTime * 0.032), 1.7);
    float s2 = marineSnowLayer(vec2(uv.x * aspect, uv.y), 44.0, vec2(-uTime * 0.030, uTime * 0.026), 9.4);
    snow = (s1 * 0.75 + s2 * 0.55) * snowVisibility;
  }
  vec3 snowGlint = vec3(0.76, 0.92, 0.98) * snow * 0.68;

  vec3 scanCrest = vec3(0.54, 0.86, 0.96) * scanWave * (0.08 + lum * 0.42);

  vec3 col = abyssInk + litWreck + tyndallFog + snowGlint + scanCrest;

  float vigY = smoothstep(0.0, 0.11, uv.y) * smoothstep(1.0, 0.89, uv.y);
  col *= mix(0.76, 1.0, vigY);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
