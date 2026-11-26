#include <flutter/runtime_effect.glsl>

// Tầng 1B — Bãi Biển Tảo Phát Quang (Softened Pandora Sea of Stars + 6-Slot Trail).
// Preserves the EXACT beloved electric-cobalt & aquamarine color palette while
// lowering overall glow brightness by ~38% so it feels soothing and velvet-rich,
// plus 6 independent smooth decaying touch/drag plankton blooms (zero jitter!).

uniform vec2 uSize;    // [0..1]
uniform vec4 uUvRect;  // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;   // [6]
uniform float uReveal; // [7] 0..1 progressive 0->4.5s draw-in

// 6 independent plankton touch/drag bloom slots: vec4(posX, posY, age [0..1], power [0..1])
uniform vec4 uP0;      // [8..11]
uniform vec4 uP1;      // [12..15]
uniform vec4 uP2;      // [16..19]
uniform vec4 uP3;      // [20..23]
uniform vec4 uP4;      // [24..27]
uniform vec4 uP5;      // [28..31]

uniform sampler2D uShoreTex; // sampler 0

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

float planktonSparkles(vec2 p, float scale, float t, float seed) {
  vec2 g = p * scale;
  vec2 cell = floor(g);
  vec2 f = fract(g);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 17.3);
  float h3 = hash21(cell * 0.73 + seed + 53.1);
  vec2 center = vec2(0.15 + 0.70 * h1, 0.15 + 0.70 * h2);
  float d = length(f - center);
  float twinkle = 0.30 + 0.70 * sin(t * (2.2 + h3 * 3.2) + h1 * 18.0);
  float dotSize = 0.060 + 0.085 * h2;
  float star = smoothstep(dotSize, 0.015, d) * step(0.48, h3);
  return star * max(0.0, twinkle);
}

float evalBloom(vec2 uv, float aspect, vec4 b, float foamNoise) {
  float age = b.z;
  float power = b.w;
  if (power <= 0.005 || age >= 1.0) return 0.0;
  vec2 d = vec2((uv.x - b.x) * aspect, uv.y - b.y);
  float dist = length(d);
  // Gently expands outward as stirred plankton cloud disperses & fades
  float spread = 42.0 - age * 18.0;
  float fadeIn = smoothstep(0.0, 0.08, age);
  float fadeOut = (1.0 - age) * (1.0 - age * 0.35);
  return exp(-dist * dist * spread) * fadeIn * fadeOut * power * (0.62 + 0.55 * foamNoise);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.34, uReveal);
  float sShore = smoothstep(0.16, 0.66, uReveal);
  float sGlow = smoothstep(0.40, 1.00, uReveal);

  float baseShore = mix(0.715, 0.305, uv.x) +
      sin(uv.x * 5.8 + 0.5) * 0.016 -
      sin(uv.x * 12.0 - 0.8) * 0.010;

  float wavePhase = uTime * 0.48 + uv.x * 1.25;
  float swashOffset = sin(wavePhase) * 0.028 + sin(uTime * 0.26 - uv.x * 2.2) * 0.012;
  float liveShore = baseShore + swashOffset;

  float waterSide = 1.0 - smoothstep(liveShore - 0.02, liveShore + 0.03, uv.y);
  vec2 waterWarp = vec2(
    sin(uv.y * 24.0 - uTime * 0.78 + uv.x * 5.0) * 0.0019,
    cos(uv.x * 18.0 + uTime * 0.56) * 0.0015
  ) * waterSide * sShore;

  vec2 sampleUv = uUvRect.xy + (uv + waterWarp) * uUvRect.zw;
  vec3 photo = texture(uShoreTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  // Read the photo's real bioluminescent foam lace (already softened in WebP)
  float photoBioMask = clamp((photo.b * 0.78 + photo.g * 0.52 - photo.r * 0.35), 0.0, 1.0);
  float realFoamLace = smoothstep(0.18, 0.66, photoBioMask);

  vec3 midnightSapphire = vec3(0.004, 0.011, 0.024);
  vec3 col = mix(midnightSapphire, photo, mix(sAtmo * 0.55, 1.0, sShore));

  float foamNoise = noise(vec2(uv.x * aspect * 18.0, uv.y * 18.0 - uTime * 0.32));
  float breathWave = 0.58 + 0.42 * sin(wavePhase + foamNoise * 2.2);

  float distToLive = uv.y - liveShore;
  float swashBand = exp(-pow(distToLive * 36.0, 2.0)) * (0.32 + 0.68 * foamNoise) * 0.28;

  // 6 simultaneous smooth decaying finger-stirred plankton blooms (zero jump/jitter!)
  float touchBlooms = clamp(
    evalBloom(uv, aspect, uP0, foamNoise) +
    evalBloom(uv, aspect, uP1, foamNoise) +
    evalBloom(uv, aspect, uP2, foamNoise) +
    evalBloom(uv, aspect, uP3, foamNoise) +
    evalBloom(uv, aspect, uP4, foamNoise) +
    evalBloom(uv, aspect, uP5, foamNoise),
    0.0,
    1.15
  );

  float agitation = clamp(
    (realFoamLace * breathWave * 0.85 + swashBand) * sGlow + touchBlooms * 1.15,
    0.0,
    1.35
  );

  vec2 starCoord = vec2(uv.x * aspect, uv.y);
  float stars = 0.0;
  if (agitation > 0.03) {
    float st1 = planktonSparkles(starCoord + vec2(0.0, -uTime * 0.007), 40.0, uTime, 3.1);
    float st2 = planktonSparkles(starCoord + vec2(uTime * 0.005, 0.0), 72.0, uTime * 1.12, 19.7);
    float st3 = planktonSparkles(starCoord, 114.0, uTime * 0.85, 47.3);
    stars = st1 * 0.48 + st2 * 0.62 + st3 * 0.78;
  }

  // Identical beloved electric-cobalt + aquamarine hue, calmed ~38% in brightness!
  vec3 bioCobalt = vec3(0.05, 0.44, 0.95);
  vec3 bioAquaStar = vec3(0.50, 0.88, 0.98);

  col += bioCobalt * (realFoamLace * (breathWave - 0.5) * 0.20 + swashBand * 0.26 + touchBlooms * 0.42) * sGlow;
  col += bioCobalt * (touchBlooms * 0.22);
  col += bioAquaStar * stars * agitation * 0.54;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
