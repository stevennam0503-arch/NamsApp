#include <flutter/runtime_effect.glsl>

// Tầng 1A — Ngước Lên Mặt Biển Đang Mưa (Looking Up Through Rain / Snell's Window).
// Samples real upward-looking underwater night surface photography
// (`underwater_rain_sky.webp`) and computes physical raindrop impact rings
// refracting overhead stormy silver-blue light from underneath, plus delicate
// descending refracted light curtains over a calm dark lyric reading corridor.

uniform vec2 uSize;       // [0..1]
uniform vec4 uUvRect;     // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;      // [6]
uniform float uReveal;    // [7] 0..1 progressive 0->4.0s draw-in
uniform vec2 uDropPos;    // [8..9] interactive touch raindrop normalized 0..1
uniform float uDropAge;   // [10]   0..1 expanding progress
uniform float uDropPower; // [11]   0..1 intensity

uniform sampler2D uRainSkyTex; // sampler 0

out vec4 fragColor;

float hash11(float p) {
  p = fract(p * 0.1031);
  p *= p + 33.33;
  p *= p + p;
  return fract(p);
}

// Evaluates a single physical raindrop ring viewed from below Snell's Window.
// Returns vec3(refractionOffsetX, refractionOffsetY, specularCrestGlint).
vec3 rainRing(vec2 uv, vec2 center, float aspect, float age, float maxRadius, float strength) {
  if (age <= 0.0 || age >= 1.0) return vec3(0.0);
  vec2 d = vec2((uv.x - center.x) * aspect, uv.y - center.y);
  // Slight perspective foreshortening looking up at an overhead water ceiling
  d.y *= 1.32;
  float dist = length(d);
  float r = age * maxRadius;
  float delta = dist - r;

  // Capillary ring packet (2-3 delicate concentric crests trailing the front)
  float packet = exp(-delta * delta * 620.0);
  float secondary = exp(-pow(delta + 0.022, 2.0) * 900.0) * 0.55;
  float env = (packet + secondary) * smoothstep(0.0, 0.08, age) * (1.0 - age) * strength;

  float wave = sin(delta * 135.0 - age * 14.0) * env;
  vec2 dir = d / max(dist, 0.003);
  float glint = max(0.0, cos(delta * 135.0 - age * 14.0)) * env;
  return vec3(dir * wave * 0.014, glint);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.36, uReveal);
  float sCeiling = smoothstep(0.18, 0.70, uReveal);
  float sRain = smoothstep(0.45, 1.00, uReveal);

  // Snell's Window mask (upper luminous circular ceiling ~ center (0.50, 0.24))
  vec2 snellDelta = vec2((uv.x - 0.50) * aspect, (uv.y - 0.24) * 1.18);
  float snellDist = length(snellDelta);
  float snellMask = 1.0 - smoothstep(0.18, 0.44, snellDist);

  // Accumulate 9 continuous staggered raindrop impacts across Snell's Window!
  vec2 refractOffset = vec2(0.0);
  float rainGlint = 0.0;
  for (int i = 0; i < 9; i++) {
    float fi = float(i);
    float period = 1.85 + hash11(fi * 7.13) * 1.35;
    float phase = uTime / period + hash11(fi * 19.71);
    float cycle = floor(phase);
    float age = fract(phase);

    // Place each raindrop organically inside the overhead Snell's Window ellipse
    float ang = hash11(cycle * 31.7 + fi * 13.3) * 6.28318;
    float rad = sqrt(hash11(cycle * 17.9 + fi * 29.1)) * 0.26;
    vec2 center = vec2(
      0.50 + cos(ang) * rad / max(aspect, 0.5),
      0.23 + sin(ang) * rad * 0.68
    );
    float maxR = 0.095 + hash11(cycle * 11.3 + fi * 5.7) * 0.09;
    vec3 res = rainRing(uv, center, aspect, age, maxR, sRain * (0.65 + 0.35 * snellMask));
    refractOffset += res.xy;
    rainGlint += res.z;
  }

  // Interactive user raindrop ripple wherever they touch the screen!
  if (uDropPower > 0.005 && uDropAge < 1.0) {
    vec3 userRes = rainRing(uv, uDropPos, aspect, uDropAge, 0.28, uDropPower * 1.35);
    refractOffset += userRes.xy * 1.4;
    rainGlint += userRes.z * 1.45;
  }

  // Gentle overhead water ceiling undulation
  vec2 swell = vec2(
    sin(uv.y * 16.0 + uTime * 0.72) * 0.0018,
    cos(uv.x * 14.0 - uTime * 0.58) * 0.0014
  ) * (0.25 + 0.75 * snellMask) * sCeiling;

  vec2 sampleUv = uUvRect.xy + (uv + refractOffset + swell) * uUvRect.zw;
  vec3 photo = texture(uRainSkyTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 midnightWater = mix(
    vec3(0.006, 0.018, 0.036),
    vec3(0.003, 0.010, 0.022),
    uv.y
  );

  vec3 col = mix(midnightWater, photo, mix(sAtmo * 0.45, 1.0, sCeiling));

  // Silver-teal Fresnel specular shimmer along breaking raindrop rings
  col += vec3(0.66, 0.86, 0.94) * rainGlint * (0.22 + 0.34 * snellMask);

  // Soft silky refracted light filaments descending downward from the rain-rippled ceiling
  float rayCoord = (uv.x - 0.50) * (1.0 + uv.y * 0.55);
  float filament =
      pow(0.5 + 0.5 * sin(rayCoord * 24.0 + uTime * 0.45 + sin(uTime * 0.31) * 0.8), 4.0) * 0.6 +
      pow(0.5 + 0.5 * sin(rayCoord * 38.0 - uTime * 0.33 + 1.4), 5.0) * 0.4;
  float shaftEnvelope = smoothstep(0.26, 0.44, uv.y) * smoothstep(0.92, 0.42, uv.y) *
      exp(-pow((uv.x - 0.50) * 2.7, 2.0));
  col += vec3(0.32, 0.56, 0.68) * filament * shaftEnvelope * 0.14 * sRain;

  // Keep the middle-to-lower lyric corridor calm and contrast-rich
  float lyricScrim = smoothstep(0.34, 0.78, uv.y) * 0.28;
  col = mix(col, vec3(0.004, 0.012, 0.026), lyricScrim);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
