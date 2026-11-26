#include <flutter/runtime_effect.glsl>

// Tầng 3 — Tiếng Gọi 52Hz (Pelagic Cathedral v2 — Avatar × Makoto Shinkai).
// Samples `pelagic_sunbeams.webp` v2 and radiates softly swaying golden-cyan
// volumetric god-rays directly from the real painted sun at (0.84, 0.03),
// paired with luminous plankton dust and 52Hz acoustic refraction ripples.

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

float pelagicDust(vec2 uv, float scale, vec2 drift, float seed) {
  vec2 p = uv * scale + drift;
  vec2 cell = floor(p);
  vec2 f = fract(p);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.41 + seed + 13.7);
  vec2 c = vec2(0.2 + 0.6 * h1, 0.2 + 0.6 * h2);
  float d = length(f - c);
  float r = 0.024 + 0.038 * hash21(cell + seed + 3.9);
  return smoothstep(r, r * 0.2, d) * step(0.68, hash21(cell + seed + 29.1));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.38, uReveal);
  float sBeams = smoothstep(0.20, 0.74, uReveal);
  float sLife = smoothstep(0.46, 1.00, uReveal);

  // Subtle liquid underwater swell breathing (stronger near sunlit surface ceiling)
  float surfaceBias = smoothstep(0.75, 0.0, uv.y);
  float swayX = sin(uv.y * 8.5 + uTime * 0.48) * 0.0022 * (0.4 + 0.6 * surfaceBias) * sBeams;
  float swayY = cos(uv.x * 7.0 - uTime * 0.36) * 0.0014 * (0.4 + 0.6 * surfaceBias) * sBeams;

  // 52Hz sonar/acoustic refraction ripple on tap
  vec2 pulseWarp = vec2(0.0);
  float pulseRing = 0.0;
  if (uPulsePower > 0.005 && uPulseAge < 1.0) {
    vec2 dP = vec2((uv.x - uPulsePos.x) * aspect, uv.y - uPulsePos.y);
    float distP = length(dP);
    float radius = uPulseAge * 0.64;
    float edge = distP - radius;
    float env = exp(-edge * edge * 200.0) * (1.0 - uPulseAge) * uPulsePower;
    pulseWarp = (dP / max(distP, 0.004)) * sin(edge * 62.0) * env * 0.009;
    pulseRing = env * 0.28;
  }

  vec2 sampleUv = uUvRect.xy + (uv + vec2(swayX, swayY) + pulseWarp) * uUvRect.zw;
  vec3 photo = texture(uPelagicTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 pelagicDeep = mix(
    vec3(0.016, 0.072, 0.145),
    vec3(0.006, 0.022, 0.052),
    uv.y
  );

  vec3 col = mix(pelagicDeep, photo, mix(sAtmo * 0.62, 1.0, sBeams));

  // Volumetric sunbeams radiating directly from the real painted sun at upper-right (0.84, 0.03)
  vec2 fromSun = vec2((uv.x - 0.84) * aspect, uv.y - 0.03);
  float sunAngle = atan(fromSun.y, -fromSun.x);
  float sunDist = length(fromSun);
  float rayA = pow(0.5 + 0.5 * sin(sunAngle * 14.0 + uTime * 0.42), 3.0);
  float rayB = pow(0.5 + 0.5 * sin(sunAngle * 23.0 - uTime * 0.31 + 1.4), 4.0);
  float rayAtten = smoothstep(0.95, 0.08, uv.y) * exp(-sunDist * 1.15);
  vec3 rayColor = mix(vec3(0.32, 0.84, 0.96), vec3(0.96, 0.94, 0.78), smoothstep(0.55, 0.08, sunDist));
  col += rayColor * (rayA * 0.60 + rayB * 0.40) * rayAtten * 0.15 * sBeams;

  // Floating sunlit plankton motes catching the golden-cyan cathedral rays
  float d1 = pelagicDust(vec2(uv.x * aspect, uv.y), 20.0, vec2(-uTime * 0.030, -uTime * 0.022), 2.3);
  float d2 = pelagicDust(vec2(uv.x * aspect, uv.y), 35.0, vec2(uTime * 0.018, -uTime * 0.036), 11.1);
  float dustLit = (0.30 + 0.70 * smoothstep(0.88, 0.12, uv.y)) * sLife;
  col += vec3(0.76, 0.96, 1.00) * (d1 * 0.55 + d2 * 0.42) * dustLit * 0.30;

  col += vec3(0.46, 0.90, 0.98) * pulseRing;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
