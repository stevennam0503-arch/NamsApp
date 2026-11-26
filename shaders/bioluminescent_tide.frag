#include <flutter/runtime_effect.glsl>

// Tầng 1B — Bãi Biển Tảo Phát Quang (Sea of Stars — Bioluminescent Tide).
// Samples high-angle night photography of black volcanic sand meeting dark
// midnight ocean waves (`bioluminescent_shore.webp`), animates a calm rolling
// nocturnal tide washing onto the wet sand, and ignites thousands of pinpoint
// electric-blue bioluminescent plankton sparkles right along the breaking surf
// edge AND wherever the user's finger touches or glides!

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

// Micro-scale sparkling starlight plankton grid (zero chunky blobs!).
float planktonSparkles(vec2 p, float scale, float t, float seed) {
  vec2 g = p * scale;
  vec2 cell = floor(g);
  vec2 f = fract(g);
  float h1 = hash21(cell + seed);
  float h2 = hash21(cell * 1.37 + seed + 17.3);
  float h3 = hash21(cell * 0.73 + seed + 53.1);
  vec2 center = vec2(0.15 + 0.70 * h1, 0.15 + 0.70 * h2);
  float d = length(f - center);
  float twinkle = 0.35 + 0.65 * sin(t * (2.6 + h3 * 3.8) + h1 * 18.0);
  float dotSize = 0.07 + 0.10 * h2;
  float star = smoothstep(dotSize, 0.015, d) * step(0.46, h3);
  return star * max(0.0, twinkle);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.36, uReveal);
  float sShore = smoothstep(0.18, 0.68, uReveal);
  float sGlow = smoothstep(0.44, 1.00, uReveal);

  // Match the natural diagonal volcanic shoreline of `bioluminescent_shore.webp`:
  // runs organically from lower-left (~0.69) up-right (~0.30).
  float baseShore = mix(0.69, 0.30, uv.x) +
      sin(uv.x * 5.2 + 0.6) * 0.018 +
      (noise(vec2(uv.x * 7.5, uTime * 0.08)) - 0.5) * 0.026;

  // Slow calm midnight wave swashing onto wet volcanic sand and receding
  float tideCycle = sin(uTime * 0.52 + uv.x * 1.15);
  float swashOffset = tideCycle * 0.048 + sin(uTime * 0.29 - uv.x * 2.1) * 0.018;
  float liveShore = baseShore + swashOffset;

  // Second softer incoming wave ridge farther out in the dark water
  float outerWave = baseShore - 0.16 + sin(uTime * 0.52 + uv.x * 1.15 - 1.35) * 0.036;

  // Subtle surface water movement ONLY on the ocean side above the live shoreline
  float waterSide = 1.0 - smoothstep(liveShore - 0.015, liveShore + 0.025, uv.y);
  vec2 waterWarp = vec2(
    sin(uv.y * 24.0 - uTime * 0.85 + uv.x * 5.0) * 0.0022,
    cos(uv.x * 18.0 + uTime * 0.62) * 0.0018
  ) * waterSide * sShore;

  vec2 sampleUv = uUvRect.xy + (uv + waterWarp) * uUvRect.zw;
  vec3 photo = texture(uShoreTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  vec3 volcanicNight = vec3(0.008, 0.012, 0.020);
  vec3 col = mix(volcanicNight, photo, mix(sAtmo * 0.5, 1.0, sShore));

  // Fine organic foam noise modulating the breaking bioluminescent crest
  float foamNoise = noise(vec2(uv.x * aspect * 18.0, uv.y * 18.0 - uTime * 0.35));
  float fineNoise = noise(vec2(uv.x * aspect * 42.0 + 3.1, uv.y * 42.0 + uTime * 0.22));
  float foamTexture = clamp(foamNoise * 0.65 + fineNoise * 0.35, 0.0, 1.0);

  // 1. Primary breaking shoreline bioluminescence (flares brightest as wave surges onto sand!)
  float distToShore = uv.y - liveShore;
  float surgeBoost = 0.68 + 0.32 * smoothstep(-0.3, 0.9, cos(uTime * 0.52 + uv.x * 1.15));
  float crestBand = exp(-pow(distToShore * 30.0, 2.0)) * (0.45 + 0.85 * foamTexture) * surgeBoost;
  // Trailing luminous wet-sand starfield left behind right below the retreating crest
  float wetSandTrail = smoothstep(0.11, 0.0, distToShore) * smoothstep(-0.01, 0.025, distToShore) *
      (0.35 + 0.65 * fineNoise) * 0.58;

  // 2. Secondary gentler incoming sea crest behind the shoreline
  float distToOuter = uv.y - outerWave;
  float outerCrest = exp(-pow(distToOuter * 24.0, 2.0)) * (0.35 + 0.65 * foamNoise) * 0.45;

  // 3. Interactive Finger Plankton Ignition (touch/drag stirs glowing blue stars!)
  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);
  float touchAura = exp(-distTouch * distTouch * 38.0) * uTouchPower * (0.62 + 0.58 * foamTexture);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);
  float trailAura = exp(-distTrail * distTrail * 32.0) * uTrailPower * 0.65 * (0.55 + 0.55 * fineNoise);

  float agitation = clamp(
    (crestBand + wetSandTrail + outerCrest) * sGlow + touchAura * 1.35 + trailAura,
    0.0,
    1.8
  );

  // Thousands of razor-fine electric-blue bioluminescent plankton stars!
  vec2 starCoord = vec2(uv.x * aspect, uv.y);
  float stars = 0.0;
  if (agitation > 0.02) {
    float st1 = planktonSparkles(starCoord + vec2(0.0, -uTime * 0.008), 38.0, uTime, 3.1);
    float st2 = planktonSparkles(starCoord + vec2(uTime * 0.005, 0.0), 68.0, uTime * 1.15, 19.7);
    float st3 = planktonSparkles(starCoord, 108.0, uTime * 0.85, 47.3);
    stars = st1 * 0.55 + st2 * 0.70 + st3 * 0.85;
  }

  // Deep electric ocean cobalt glow + razor-crisp Vaadhoo starlight aqua points
  vec3 bioCobalt = vec3(0.05, 0.46, 0.98);
  vec3 bioSparkle = vec3(0.56, 0.93, 1.00);

  vec3 tideLight =
      bioCobalt * (crestBand * 0.58 + outerCrest * 0.34 + wetSandTrail * 0.22 + touchAura * 0.52 + trailAura * 0.28) * sGlow +
      bioCobalt * (touchAura * 0.35) +
      bioSparkle * stars * agitation * 0.95;

  // Wet volcanic sand subtly reflects the glowing blue wave right beside it
  float wetSheen = smoothstep(0.18, 0.0, abs(distToShore - 0.05)) * 0.14 * sGlow;
  col += tideLight + vec3(0.04, 0.24, 0.52) * wetSheen;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
