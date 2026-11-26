#include <flutter/runtime_effect.glsl>

// Tầng 1B — Bãi Biển Tảo Phát Quang (Pandora Sea of Stars v2).
// Samples `bioluminescent_shore.webp` v2 (rich sapphire night surf + real lacy
// Pandora glowing wave foam) and breathes live electric-cobalt & aquamarine
// bioluminescent plankton sparkles directly out of the photograph's OWN real
// foam lace + calm rolling swash + interactive finger-drag plankton ignition!

uniform vec2 uSize;        // [0..1]
uniform vec4 uUvRect;      // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;       // [6]
uniform float uReveal;     // [7] 0..1 progressive 0->4.5s draw-in
uniform vec2 uTouchPos;    // [8..9]  normalized 0..1
uniform float uTouchPower; // [10]    0..1 smooth fade
uniform vec2 uTrailPos;    // [11..12] normalized 0..1
uniform float uTrailPower; // [13]     0..1 smooth fade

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
  float twinkle = 0.30 + 0.70 * sin(t * (2.5 + h3 * 3.8) + h1 * 18.0);
  float dotSize = 0.065 + 0.095 * h2;
  float star = smoothstep(dotSize, 0.015, d) * step(0.44, h3);
  return star * max(0.0, twinkle);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.34, uReveal);
  float sShore = smoothstep(0.16, 0.66, uReveal);
  float sGlow = smoothstep(0.40, 1.00, uReveal);

  // Natural curved diagonal shoreline matching `bioluminescent_shore.webp` v2
  float baseShore = mix(0.715, 0.305, uv.x) +
      sin(uv.x * 5.8 + 0.5) * 0.016 -
      sin(uv.x * 12.0 - 0.8) * 0.010;

  // Calm nocturnal wave breathing gently over the real glowing shoreline
  float wavePhase = uTime * 0.52 + uv.x * 1.25;
  float swashOffset = sin(wavePhase) * 0.032 + sin(uTime * 0.28 - uv.x * 2.2) * 0.014;
  float liveShore = baseShore + swashOffset;

  float waterSide = 1.0 - smoothstep(liveShore - 0.02, liveShore + 0.03, uv.y);
  vec2 waterWarp = vec2(
    sin(uv.y * 24.0 - uTime * 0.80 + uv.x * 5.0) * 0.0020,
    cos(uv.x * 18.0 + uTime * 0.58) * 0.0016
  ) * waterSide * sShore;

  vec2 sampleUv = uUvRect.xy + (uv + waterWarp) * uUvRect.zw;
  vec3 photo = texture(uShoreTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  // Extract the photograph's OWN real lacy bioluminescent foam & wet reflection energy!
  // This makes the live shader pulse organically OUT of the real surf, zero pasted stripe!
  float photoBioMask = clamp((photo.b * 0.78 + photo.g * 0.52 - photo.r * 0.35), 0.0, 1.0);
  float realFoamLace = smoothstep(0.20, 0.72, photoBioMask);

  vec3 midnightSapphire = vec3(0.005, 0.014, 0.030);
  vec3 col = mix(midnightSapphire, photo, mix(sAtmo * 0.55, 1.0, sShore));

  // Organic wave breath rolling along the real lacy foam & gentle advancing swash
  float foamNoise = noise(vec2(uv.x * aspect * 18.0, uv.y * 18.0 - uTime * 0.34));
  float fineNoise = noise(vec2(uv.x * aspect * 40.0 + 3.1, uv.y * 40.0 + uTime * 0.22));
  float breathWave = 0.58 + 0.42 * sin(wavePhase + foamNoise * 2.2);

  float distToLive = uv.y - liveShore;
  float swashBand = exp(-pow(distToLive * 34.0, 2.0)) * (0.35 + 0.65 * foamNoise) * 0.45;

  // Interactive finger plankton ignition across the night water & wet sand
  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);
  float touchAura = exp(-distTouch * distTouch * 36.0) * uTouchPower * (0.65 + 0.55 * foamNoise);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);
  float trailAura = exp(-distTrail * distTrail * 30.0) * uTrailPower * 0.65 * (0.55 + 0.55 * fineNoise);

  float agitation = clamp(
    (realFoamLace * breathWave * 1.15 + swashBand) * sGlow + touchAura * 1.40 + trailAura,
    0.0,
    1.85
  );

  // Pinpoint Pandora electric-blue & aquamarine starlight sparkles
  vec2 starCoord = vec2(uv.x * aspect, uv.y);
  float stars = 0.0;
  if (agitation > 0.03) {
    float st1 = planktonSparkles(starCoord + vec2(0.0, -uTime * 0.007), 40.0, uTime, 3.1);
    float st2 = planktonSparkles(starCoord + vec2(uTime * 0.005, 0.0), 72.0, uTime * 1.15, 19.7);
    float st3 = planktonSparkles(starCoord, 114.0, uTime * 0.85, 47.3);
    stars = st1 * 0.52 + st2 * 0.68 + st3 * 0.85;
  }

  vec3 bioCobalt = vec3(0.06, 0.48, 1.00);
  vec3 bioAquaStar = vec3(0.58, 0.95, 1.00);

  // Amplify the real surf glow rhythmically + burst bright starlight on touch/drag
  col += bioCobalt * (realFoamLace * (breathWave - 0.5) * 0.34 + swashBand * 0.42 + touchAura * 0.62 + trailAura * 0.30) * sGlow;
  col += bioCobalt * (touchAura * 0.32);
  col += bioAquaStar * stars * agitation * 0.88;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
