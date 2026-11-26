#include <flutter/runtime_effect.glsl>

// Tầng 1A — Ngước Lên Mặt Biển Đang Mưa (Moonlit Snell's Window v2).
// Samples `underwater_rain_sky.webp` v2 (Makoto Shinkai × Avatar luminous
// moonlit cerulean Snell's Window + royal sapphire depths) and animates live
// physical raindrop impact rings refracting across the glowing overhead ceiling.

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

vec3 rainRing(vec2 uv, vec2 center, float aspect, float age, float maxRadius, float strength) {
  if (age <= 0.0 || age >= 1.0) return vec3(0.0);
  vec2 d = vec2((uv.x - center.x) * aspect, uv.y - center.y);
  d.y *= 1.42;
  float dist = length(d);
  float r = age * maxRadius;
  float delta = dist - r;

  float packet = exp(-delta * delta * 640.0);
  float secondary = exp(-pow(delta + 0.020, 2.0) * 920.0) * 0.55;
  float env = (packet + secondary) * smoothstep(0.0, 0.08, age) * (1.0 - age) * strength;

  float wave = sin(delta * 138.0 - age * 14.0) * env;
  vec2 dir = d / max(dist, 0.003);
  float glint = max(0.0, cos(delta * 138.0 - age * 14.0)) * env;
  return vec3(dir * wave * 0.013, glint);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.34, uReveal);
  float sCeiling = smoothstep(0.16, 0.68, uReveal);
  float sRain = smoothstep(0.42, 1.00, uReveal);

  // Align precisely with the luminous oval moonlit Snell's Window in v2 (~0.50, 0.175)
  vec2 snellDelta = vec2((uv.x - 0.50) * aspect, (uv.y - 0.175) * 1.48);
  float snellDist = length(snellDelta);
  float snellMask = 1.0 - smoothstep(0.16, 0.38, snellDist);

  // 9 continuous staggered raindrop impacts inside the overhead moonlit Snell's Window
  vec2 refractOffset = vec2(0.0);
  float rainGlint = 0.0;
  for (int i = 0; i < 9; i++) {
    float fi = float(i);
    float period = 1.80 + hash11(fi * 7.13) * 1.35;
    float phase = uTime / period + hash11(fi * 19.71);
    float cycle = floor(phase);
    float age = fract(phase);

    float ang = hash11(cycle * 31.7 + fi * 13.3) * 6.28318;
    float rad = sqrt(hash11(cycle * 17.9 + fi * 29.1)) * 0.24;
    vec2 center = vec2(
      0.50 + cos(ang) * rad / max(aspect, 0.5),
      0.175 + sin(ang) * rad * 0.56
    );
    float maxR = 0.090 + hash11(cycle * 11.3 + fi * 5.7) * 0.085;
    vec3 res = rainRing(uv, center, aspect, age, maxR, sRain * (0.65 + 0.35 * snellMask));
    refractOffset += res.xy;
    rainGlint += res.z;
  }

  // Interactive user raindrop ripple wherever they tap
  if (uDropPower > 0.005 && uDropAge < 1.0) {
    vec3 userRes = rainRing(uv, uDropPos, aspect, uDropAge, 0.28, uDropPower * 1.35);
    refractOffset += userRes.xy * 1.35;
    rainGlint += userRes.z * 1.45;
  }

  vec2 swell = vec2(
    sin(uv.y * 16.0 + uTime * 0.70) * 0.0017,
    cos(uv.x * 14.0 - uTime * 0.56) * 0.0013
  ) * (0.28 + 0.72 * snellMask) * sCeiling;

  vec2 sampleUv = uUvRect.xy + (uv + refractOffset + swell) * uUvRect.zw;
  vec3 photo = texture(uRainSkyTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 royalSapphire = mix(
    vec3(0.012, 0.042, 0.090),
    vec3(0.005, 0.016, 0.040),
    uv.y
  );

  vec3 col = mix(royalSapphire, photo, mix(sAtmo * 0.52, 1.0, sCeiling));

  // Luminous silver-aqua Fresnel specular crests on breaking rain rings
  col += vec3(0.68, 0.92, 1.00) * rainGlint * (0.22 + 0.36 * snellMask);

  // Ethereal dancing moonlit curtains cascading downward from Snell's Window
  float rayCoord = (uv.x - 0.50) * (1.0 + uv.y * 0.52);
  float filament =
      pow(0.5 + 0.5 * sin(rayCoord * 22.0 + uTime * 0.44 + sin(uTime * 0.29) * 0.8), 4.0) * 0.6 +
      pow(0.5 + 0.5 * sin(rayCoord * 36.0 - uTime * 0.32 + 1.3), 5.0) * 0.4;
  float shaftEnvelope = smoothstep(0.22, 0.40, uv.y) * smoothstep(0.92, 0.38, uv.y) *
      exp(-pow((uv.x - 0.50) * 2.5, 2.0));
  col += vec3(0.32, 0.72, 0.92) * filament * shaftEnvelope * 0.14 * sRain;

  // Gentle contrast protection ONLY in the deep lower lyric zone (keeps sapphire rich!)
  float lyricScrim = smoothstep(0.42, 0.86, uv.y) * 0.20;
  col = mix(col, vec3(0.005, 0.016, 0.038), lyricScrim);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
