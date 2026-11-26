#include <flutter/runtime_effect.glsl>

// Tầng 3 — Lòng Biển Rực Rỡ & Cá Heo (Live Shimmering Water Surface + Sunbeams + 4-Slot Ripples).
// Upgrades the top liquid water ceiling (uv.y < 0.28) with unmistakable,
// fluid multi-octave wave refraction & sparkling sunlight wave crests, dynamic
// sweeping cathedral sunbeams, and 4 simultaneous non-jittering acoustic ripples.

uniform vec2 uSize;    // [0..1]
uniform vec4 uUvRect;  // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;   // [6]
uniform float uReveal; // [7] 0..1 progressive 0->4.5s draw-in

// 4 independent 52Hz sonar / water ripple slots: vec4(posX, posY, age, power)
uniform vec4 uP0;      // [8..11]
uniform vec4 uP1;      // [12..15]
uniform vec4 uP2;      // [16..19]
uniform vec4 uP3;      // [20..23]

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
  float r = 0.024 + 0.038 * hash21(cell + seed + 3.9);
  return smoothstep(r, r * 0.2, d) * step(0.66, hash21(cell + seed + 29.1));
}

vec3 evalSonar(vec2 uv, float aspect, vec4 p) {
  float age = p.z;
  float power = p.w;
  if (power <= 0.005 || age <= 0.0 || age >= 1.0) return vec3(0.0);
  vec2 d = vec2((uv.x - p.x) * aspect, uv.y - p.y);
  float dist = length(d);
  float radius = age * 0.62;
  float edge = dist - radius;
  float fadeIn = smoothstep(0.0, 0.08, age);
  float env = exp(-edge * edge * 240.0) * fadeIn * (1.0 - age) * power;
  vec2 warp = (d / max(dist, 0.004)) * sin(edge * 68.0 - age * 10.0) * env * 0.009;
  return vec3(warp, env * 0.26);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.36, uReveal);
  float sBeams = smoothstep(0.18, 0.72, uReveal);
  float sLife = smoothstep(0.42, 1.00, uReveal);

  // 1. UNMISTAKABLY ALIVE LIQUID WATER CEILING AT THE TOP (uv.y < 0.28)!
  // Strong, realistic multi-octave surface wave undulation + caustic ripples
  float ceilingMask = smoothstep(0.30, 0.02, uv.y);
  float w1 = sin(uv.x * 16.0 - uTime * 1.55 + uv.y * 22.0);
  float w2 = cos(uv.x * 27.0 + uTime * 1.15 - uv.y * 34.0);
  float w3 = noise(vec2(uv.x * 9.0 + uTime * 0.55, uv.y * 14.0 - uTime * 0.42)) * 2.0 - 1.0;

  // Dramatic liquid wave motion at ceiling (~8x stronger than before), tapering to gentle swell below
  vec2 ceilingWarp = vec2(
    (w1 * 0.011 + w2 * 0.006 + w3 * 0.008) * ceilingMask,
    (w2 * 0.007 - w1 * 0.005 + w3 * 0.005) * ceilingMask
  ) * sBeams;

  vec2 deepSwell = vec2(
    sin(uv.y * 8.0 + uTime * 0.65) * 0.0030,
    cos(uv.x * 6.5 - uTime * 0.50) * 0.0020
  ) * sBeams;

  // 2. Superposition of 4 simultaneous 52Hz touch ripples (zero jitter!)
  vec3 sonarSum =
      evalSonar(uv, aspect, uP0) +
      evalSonar(uv, aspect, uP1) +
      evalSonar(uv, aspect, uP2) +
      evalSonar(uv, aspect, uP3);
  vec2 pulseWarp = clamp(sonarSum.xy, vec2(-0.022), vec2(0.022));
  float pulseRing = clamp(sonarSum.z, 0.0, 0.65);

  vec2 sampleUv = uUvRect.xy + (uv + ceilingWarp + deepSwell + pulseWarp) * uUvRect.zw;
  vec3 photo = texture(uPelagicTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 pelagicDeep = mix(
    vec3(0.016, 0.072, 0.145),
    vec3(0.006, 0.022, 0.052),
    uv.y
  );

  vec3 col = mix(pelagicDeep, photo, mix(sAtmo * 0.62, 1.0, sBeams));

  // Sparkling animated sunlight wave crests dancing across the liquid water ceiling!
  float nC1 = noise(vec2(uv.x * 13.0 + uTime * 0.72, uv.y * 26.0 - uTime * 0.58));
  float nC2 = noise(vec2(uv.x * 21.0 - uTime * 0.64, uv.y * 36.0 + uTime * 0.44) + vec2(nC1 * 1.4));
  float crestSparkle = pow(clamp(1.0 - abs(nC2 * 2.0 - 1.0), 0.0, 1.0), 3.2);
  vec3 sunCrestColor = mix(vec3(0.45, 0.92, 1.0), vec3(1.0, 0.97, 0.82), smoothstep(0.35, 0.92, uv.x));
  col += sunCrestColor * crestSparkle * ceilingMask * 0.34 * sBeams;

  // Dynamic sweeping volumetric cathedral sunbeams radiating from upper-right sun (0.84, 0.03)
  vec2 fromSun = vec2((uv.x - 0.84) * aspect, uv.y - 0.03);
  float sunAngle = atan(fromSun.y, -fromSun.x);
  float sunDist = length(fromSun);
  float rayA = pow(0.5 + 0.5 * sin(sunAngle * 13.0 + uTime * 0.75 + w3 * 0.55), 2.8);
  float rayB = pow(0.5 + 0.5 * sin(sunAngle * 22.0 - uTime * 0.52 + 1.4), 3.6);
  float rayAtten = smoothstep(0.96, 0.06, uv.y) * exp(-sunDist * 1.08);
  vec3 rayColor = mix(vec3(0.32, 0.86, 0.98), vec3(1.0, 0.95, 0.78), smoothstep(0.58, 0.08, sunDist));
  col += rayColor * (rayA * 0.62 + rayB * 0.38) * rayAtten * 0.22 * sBeams;

  // Sunlit plankton motes drifting in the water column
  float d1 = pelagicDust(vec2(uv.x * aspect, uv.y), 20.0, vec2(-uTime * 0.032, -uTime * 0.022), 2.3);
  float d2 = pelagicDust(vec2(uv.x * aspect, uv.y), 35.0, vec2(uTime * 0.020, -uTime * 0.038), 11.1);
  float dustLit = (0.30 + 0.70 * smoothstep(0.88, 0.12, uv.y)) * sLife;
  col += vec3(0.76, 0.96, 1.00) * (d1 * 0.55 + d2 * 0.42) * dustLit * 0.28;

  col += vec3(0.46, 0.90, 0.98) * pulseRing;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
