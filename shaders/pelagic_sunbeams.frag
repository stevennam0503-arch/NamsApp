#include <flutter/runtime_effect.glsl>

// Tầng 3 — Tiếng Gọi 52Hz (Pelagic Sunbeams & Deep Haze).
// Samples vast open-ocean pelagic photography (`pelagic_sunbeams.webp`) and
// adds gently swaying volumetric diagonal cathedral sunbeams, drifting pelagic
// plankton specks, and haunting 52Hz acoustic water ripples on touch.

uniform vec2 uSize;        // [0..1]
uniform vec4 uUvRect;      // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;       // [6]
uniform float uReveal;     // [7] 0..1 progressive 0->4.5s draw-in
uniform vec2 uPulsePos;    // [8..9] normalized 0..1
uniform float uPulseAge;   // [10]   0..1 acoustic ring expansion
uniform float uPulsePower; // [11]   0..1 intensity

uniform sampler2D uPelagicTex; // sampler 0

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(127.1, 311.7));
  p += dot(p, p + 34.53);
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

float pelagicDust(vec2 uv, float scale, vec2 drift, float seed) {
  vec2 p = uv * scale + drift;
  vec2 cell = floor(p);
  vec2 f = fract(p);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.41 + seed + 13.7);
  vec2 c = vec2(0.2 + 0.6 * h1, 0.2 + 0.6 * h2);
  float d = length(f - c);
  float r = 0.025 + 0.04 * hash21(cell + seed + 3.9);
  return smoothstep(r, r * 0.2, d) * step(0.68, hash21(cell + seed + 29.1));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.40, uReveal);
  float sBeams = smoothstep(0.22, 0.78, uReveal);
  float sLife = smoothstep(0.50, 1.00, uReveal);

  // Slow open-ocean underwater swell distortion
  float swayX = sin(uv.y * 7.5 + uTime * 0.42) * 0.0024 * sBeams;
  float swayY = cos(uv.x * 6.0 - uTime * 0.34) * 0.0016 * sBeams;

  // 52Hz sonar/acoustic refraction wave on tap
  vec2 pulseWarp = vec2(0.0);
  float pulseRing = 0.0;
  if (uPulsePower > 0.005 && uPulseAge < 1.0) {
    vec2 dP = vec2((uv.x - uPulsePos.x) * aspect, uv.y - uPulsePos.y);
    float distP = length(dP);
    float radius = uPulseAge * 0.62;
    float edge = distP - radius;
    float env = exp(-edge * edge * 210.0) * (1.0 - uPulseAge) * uPulsePower;
    pulseWarp = (dP / max(distP, 0.004)) * sin(edge * 65.0) * env * 0.009;
    pulseRing = env * 0.26;
  }

  vec2 sampleUv = uUvRect.xy + (uv + vec2(swayX, swayY) + pulseWarp) * uUvRect.zw;
  vec3 photo = texture(uPelagicTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 pelagicDeep = mix(
    vec3(0.014, 0.056, 0.105),
    vec3(0.006, 0.020, 0.044),
    uv.y
  );

  vec3 col = mix(pelagicDeep, photo, mix(sAtmo * 0.6, 1.0, sBeams));

  // Softly swaying diagonal pelagic god-rays matching the photo's real light angle (~24 deg from upper-right)
  float diag = uv.x * 1.15 + uv.y * 0.42;
  float beam1 = pow(0.5 + 0.5 * sin(diag * 15.0 + uTime * 0.36 + noise(vec2(diag * 3.0, uTime * 0.14)) * 1.8), 3.0);
  float beam2 = pow(0.5 + 0.5 * sin(diag * 25.0 - uTime * 0.28 + 1.7), 4.0);
  float depthAtten = smoothstep(0.92, 0.08, uv.y) * smoothstep(0.02, 0.16, uv.y);
  float sunShafts = (beam1 * 0.65 + beam2 * 0.35) * depthAtten * sBeams;
  col += vec3(0.32, 0.68, 0.80) * sunShafts * 0.16;

  // Microscopic illuminated plankton dust drifting serenely in the water column
  float d1 = pelagicDust(vec2(uv.x * aspect, uv.y), 20.0, vec2(-uTime * 0.032, -uTime * 0.020), 2.3);
  float d2 = pelagicDust(vec2(uv.x * aspect, uv.y), 36.0, vec2(uTime * 0.018, -uTime * 0.034), 11.1);
  float dustLit = (0.35 + 0.65 * depthAtten) * sLife;
  col += vec3(0.68, 0.90, 0.96) * (d1 * 0.55 + d2 * 0.42) * dustLit * 0.32;

  // Quiet 52Hz sonar glow halo
  col += vec3(0.42, 0.86, 0.95) * pulseRing;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
