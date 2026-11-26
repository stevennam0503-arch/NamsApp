#include <flutter/runtime_effect.glsl>

// Tầng 4 — The Sunken Wreck (Đèn Pin Thợ Lặn Trong Nước Đục).
// Samples real deep-sea rusted steel shipwreck photography (`abyssal_wreck.webp`)
// and simulates murky-water diver flashlight volumetric scattering, suspended
// marine snow glinting strictly inside the light cone, subtle underwater caustics,
// and an eerie distant search sweep — ZERO cartoon lines, ZERO garish neon.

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

// Soft underwater caustic shimmer on rusted steel plates inside the torch beam.
float subtleCaustics(vec2 uv, float t) {
  float n1 = noise(uv * 11.0 + vec2(t * 0.35, -t * 0.22));
  float n2 = noise(uv * 17.0 - vec2(t * 0.26, t * 0.31) + vec2(n1 * 1.15));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.6);
}

// Suspended microscopic marine snow that glints ONLY when caught in a light beam.
float marineSnowLayer(vec2 uv, float scale, vec2 drift, float seed) {
  vec2 p = uv * scale + drift;
  vec2 cell = floor(p);
  vec2 f = fract(p);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 19.3);
  vec2 center = vec2(0.18 + 0.64 * h1, 0.18 + 0.64 * h2);
  float d = length(f - center);
  float radius = 0.035 + 0.055 * hash21(cell + seed + 7.1);
  float speck = smoothstep(radius, radius * 0.15, d);
  float densityGate = step(0.62, hash21(cell + seed + 41.7));
  return speck * densityGate * (0.45 + 0.55 * h2);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  // Subtle living abyssal micro-refraction so water feels physically dense.
  float wobbleX = sin(uv.y * 14.0 + uTime * 0.55) * 0.0012;
  float wobbleY = cos(uv.x * 11.0 - uTime * 0.42) * 0.0010;
  vec2 coverUv = uUvRect.xy + (uv + vec2(wobbleX, wobbleY)) * uUvRect.zw;
  vec3 wreckPhoto = texture(uWreckTex, clamp(coverUv, 0.001, 0.999)).rgb;

  // Enhance real rusted steel & barnacle micro-contrast slightly under torchlight.
  float lum = dot(wreckPhoto, vec3(0.299, 0.587, 0.114));
  vec3 wreckAlbedo = mix(vec3(lum), wreckPhoto, 1.18);
  wreckAlbedo = pow(max(wreckAlbedo, vec3(0.0)), vec3(0.92)) * 1.28;

  // Pitch-dark abyssal trench water floor (~1.5% cool-dark ink)
  vec3 abyssInk = mix(
    vec3(0.005, 0.015, 0.025),
    vec3(0.002, 0.007, 0.013),
    uv.y
  );

  // Aspect-corrected offsets to light sources
  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);

  vec2 dAmb = vec2((uv.x - uAmbientPos.x) * aspect, uv.y - uAmbientPos.y);
  float distAmb = length(dAmb);

  // 1. Murky-Water Diver Flashlight (soft dual-cone volumetric beam + Tyndall scatter)
  // Slight organic turbid cloudiness across the cone edge so it feels underwater, not a laser circle.
  float turbidity = 0.86 + 0.28 * noise(uv * 5.2 + vec2(uTime * 0.12, -uTime * 0.09));
  float beamHotspot = exp(-distTouch * distTouch * 28.0) * uTouchPower;
  float beamCone = exp(-distTouch * distTouch * 6.8) * uTouchPower * turbidity;
  float beamScatter = exp(-distTouch * 2.95) * uTouchPower * 0.42 * turbidity;

  // Soft trailing afterglow from where the diver's beam just swept
  float trailCone = exp(-distTrail * distTrail * 7.5) * uTrailPower * 0.58;
  float trailScatter = exp(-distTrail * 3.4) * uTrailPower * 0.22;

  // 2. Broad, eerie deep-water headlamp sweep (when user taps scan/sonar button)
  float scanWave = 0.0;
  float scanWake = 0.0;
  if (uScanProgress > 0.0 && uScanProgress < 1.0) {
    vec2 dScan = vec2((uv.x - uScanOrigin.x) * aspect, uv.y - uScanOrigin.y);
    float distScan = length(dScan);
    float radius = uScanProgress * 1.42;
    float edge = distScan - radius;
    float env = (1.0 - uScanProgress) * smoothstep(0.0, 0.09, uScanProgress);
    scanWave = exp(-edge * edge * 140.0) * env * 0.95;
    scanWake = exp(-max(0.0, -edge) * 6.5) * step(edge, 0.04) * env * 0.62;
  }

  // 3. Quiet distant ambient drift light (faint murky surface shaft / deep glow)
  float ambCone = exp(-distAmb * distAmb * 5.2) * uAmbientPower * 0.42 * turbidity;
  float ambHaze = exp(-distAmb * 2.5) * uAmbientPower * 0.16;

  // Total physical light reaching the sunken rusted wreck
  float directBeam = clamp(
    beamHotspot * 0.95 + beamCone * 1.05 + trailCone * 0.85 + scanWave * 1.15 + scanWake * 0.85 + ambCone,
    0.0,
    1.75
  );
  float volumetricFog = clamp(
    beamScatter + trailScatter + ambHaze + scanWave * 0.25,
    0.0,
    1.0
  );

  // Barely visible ghostly presence (~2.8%) when untouched, arriving gently over 0..4.5s
  float ghostlyPresence = (0.022 + 0.020 * smoothstep(0.25, 0.95, uv.y)) * uReveal;

  // Underwater caustics shimmer softly only where light actually hits the metal
  float caustic = directBeam > 0.02 ? subtleCaustics(uv, uTime) : 0.0;

  // Diver torch color temperature: neutral-cool pale halogen-cyan (#D4E8E6 -> #6399AD)
  // Noticeably realistic & cinematic, NEVER neon green/cyan!
  vec3 torchTint = mix(
    vec3(0.46, 0.72, 0.82),  // turbid deep-water outer cone
    vec3(0.90, 0.96, 0.95),  // pale diver LED/halogen inner core
    clamp(beamHotspot * 1.2 + beamCone * 0.35, 0.0, 1.0)
  );

  vec3 litWreck =
      wreckAlbedo * ghostlyPresence +
      wreckAlbedo * torchTint * directBeam * (0.95 + 0.32 * caustic);

  // Murky-water volumetric Tyndall haze suspended between camera and wreck
  vec3 murkyHazeColor = vec3(0.18, 0.36, 0.44);
  vec3 tyndallFog = murkyHazeColor * (volumetricFog * 0.34 + beamHotspot * 0.14);

  // Suspended microscopic marine snow glinting strictly inside the light cone!
  float snowVisibility = clamp(directBeam * 0.9 + volumetricFog * 0.65, 0.0, 1.0);
  float snow = 0.0;
  if (snowVisibility > 0.03) {
    float s1 = marineSnowLayer(
      vec2(uv.x * aspect, uv.y),
      26.0,
      vec2(uTime * 0.055, -uTime * 0.035),
      1.7
    );
    float s2 = marineSnowLayer(
      vec2(uv.x * aspect, uv.y),
      44.0,
      vec2(-uTime * 0.032, uTime * 0.028),
      9.4
    );
    snow = (s1 * 0.75 + s2 * 0.55) * snowVisibility;
  }
  vec3 snowGlint = vec3(0.78, 0.90, 0.94) * snow * 0.65;

  // Subtle scan crest highlight tracing barnacles & broken steel edges
  vec3 scanCrest = vec3(0.58, 0.84, 0.90) * scanWave * (0.08 + lum * 0.42);

  vec3 col = abyssInk + litWreck + tyndallFog + snowGlint + scanCrest;

  // Deep atmospheric vignette at extreme top/bottom for effortless glass card contrast
  float vigY = smoothstep(0.0, 0.12, uv.y) * smoothstep(1.0, 0.88, uv.y);
  col *= mix(0.72, 1.0, vigY);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
