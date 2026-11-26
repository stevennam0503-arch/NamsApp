#include <flutter/runtime_effect.glsl>

// Tầng 1A — Vịnh Lân Tinh Đêm (Pandora Bioluminescent Night Current for Lyrics).
// Replaces the scrapped Rain scene with the user's preferred calming deep-sapphire
// & soft electric-blue bioluminescent palette: slow silky nocturnal water currents,
// rising pinpoint bioluminescent spores, and 4 simultaneous non-jittering acoustic
// light ripples when tapping or stepping lyrics.

uniform vec2 uSize;    // [0..1]
uniform float uTime;   // [2]
uniform float uReveal; // [3] 0..1 progressive 0->4.0s draw-in

// 4 simultaneous smooth acoustic light ripples: vec4(posX, posY, age, power)
uniform vec4 uR0;      // [4..7]
uniform vec4 uR1;      // [8..11]
uniform vec4 uR2;      // [12..15]
uniform vec4 uR3;      // [16..19]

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

float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    v += a * noise(p);
    p = vec2(p.x * 1.62 - p.y * 1.18, p.x * 1.18 + p.y * 1.62) + vec2(1.7, 9.2);
    a *= 0.5;
  }
  return v;
}

float sporeLayer(vec2 p, float scale, float t, float seed) {
  vec2 g = p * scale;
  vec2 cell = floor(g);
  vec2 f = fract(g);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 13.7);
  float h3 = hash21(cell * 0.79 + seed + 41.3);
  vec2 center = vec2(0.18 + 0.64 * h1, 0.18 + 0.64 * h2);
  float d = length(f - center);
  float twinkle = 0.35 + 0.65 * sin(t * (1.4 + h3 * 2.2) + h1 * 18.0);
  float r = 0.032 + 0.052 * h2;
  return smoothstep(r, 0.008, d) * step(0.62, h3) * max(0.0, twinkle);
}

float evalBioRipple(vec2 uv, float aspect, vec4 r) {
  float age = r.z;
  float power = r.w;
  if (power <= 0.005 || age <= 0.0 || age >= 1.0) return 0.0;
  vec2 d = vec2((uv.x - r.x) * aspect, uv.y - r.y);
  float dist = length(d);
  float radius = age * 0.58;
  float edge = dist - radius;
  float fadeIn = smoothstep(0.0, 0.10, age);
  float fadeOut = (1.0 - age) * (1.0 - age * 0.3);
  float ring = exp(-edge * edge * 210.0) * 0.75 + exp(-pow(edge + 0.035, 2.0) * 320.0) * 0.35;
  return ring * fadeIn * fadeOut * power;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.42, uReveal);
  float sFlow = smoothstep(0.20, 0.76, uReveal);
  float sLife = smoothstep(0.45, 1.00, uReveal);

  // Calming velvet midnight-sapphire ocean depth base
  vec3 baseCol = mix(
    vec3(0.009, 0.028, 0.062),
    vec3(0.004, 0.012, 0.028),
    uv.y
  );

  // Silky domain-warped nocturnal bioluminescent current veils (soothing, low-glare)
  vec2 p = vec2(uv.x * aspect, uv.y);
  float q1 = fbm(p * 1.9 + vec2(uTime * 0.06, -uTime * 0.08));
  float q2 = fbm(p * 2.4 + vec2(q1 * 1.5 - uTime * 0.05, q1 * 1.1 + uTime * 0.07));
  float ribbon = pow(clamp(1.0 - abs(q2 * 2.0 - 1.0), 0.0, 1.0), 2.8);

  // Soft diagonal breathing flow bands echoing the user's beloved Pandora cobalt-aqua palette
  float flowEnvelope = smoothstep(0.05, 0.45, uv.y) * smoothstep(0.98, 0.30, uv.y);
  vec3 cobaltVeil = vec3(0.03, 0.24, 0.56) * q2 * 0.32 * sAtmo;
  vec3 aquaSilk = vec3(0.10, 0.58, 0.80) * ribbon * flowEnvelope * 0.26 * sFlow;

  // 4 simultaneous gentle acoustic light ripples on touch or lyric change
  float rip = clamp(
    evalBioRipple(uv, aspect, uR0) +
    evalBioRipple(uv, aspect, uR1) +
    evalBioRipple(uv, aspect, uR2) +
    evalBioRipple(uv, aspect, uR3),
    0.0,
    1.1
  );
  vec3 rippleGlow = vec3(0.16, 0.68, 0.96) * rip * (0.28 + 0.35 * ribbon);

  // Delicate slow-rising Pandora bioluminescent spores across 3 parallax layers
  float sp1 = sporeLayer(p + vec2(sin(uTime * 0.14) * 0.04, uTime * 0.024), 16.0, uTime, 3.1);
  float sp2 = sporeLayer(p + vec2(-cos(uTime * 0.11) * 0.03, uTime * 0.038), 28.0, uTime * 1.1, 17.9);
  float sp3 = sporeLayer(p + vec2(0.0, uTime * 0.016), 46.0, uTime * 0.8, 43.7);
  float sporeMask = (0.35 + 0.65 * ribbon + rip * 0.9) * sLife;
  vec3 spores = vec3(0.42, 0.86, 1.00) * (sp1 * 0.48 + sp2 * 0.38 + sp3 * 0.32) * sporeMask * 0.56;

  vec3 col = baseCol + cobaltVeil + aquaSilk + rippleGlow + spores;

  // Keep central lyric corridor softly poised so centered white lyrics pop cleanly
  float centerCalm = exp(-pow((uv.x - 0.5) * 2.1, 2.0)) * smoothstep(0.18, 0.50, uv.y) * smoothstep(0.92, 0.55, uv.y);
  col *= 1.0 - centerCalm * 0.14;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
