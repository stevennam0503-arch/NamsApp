#include <flutter/runtime_effect.glsl>

// Tầng 0 — Hố Xanh Đại Dương (The Great Blue Hole).
// Samples high-resolution nadir aerial photography (`great_blue_hole.webp`) and
// overlays physical surface refraction ripples, sunlit underwater caustics
// masked strictly to the shallow turquoise coral shelf, ultra-slow abyssal
// current drift around the circular drop-off, and touch water ripples.

uniform vec2 uSize;         // [0..1]
uniform vec4 uUvRect;       // [2..5] BoxFit.cover (ox, oy, sx, sy)
uniform float uTime;        // [6]
uniform float uReveal;      // [7] 0..1 progressive 0->4.5s draw-in
uniform vec2 uRipplePos;    // [8..9] normalized 0..1
uniform float uRippleAge;   // [10]   0..1 expanding wave progress
uniform float uRipplePower; // [11]   0..1 intensity

uniform sampler2D uHoleTex; // sampler 0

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

// Delicate solar caustics web over shallow coral ledges.
float shallowCaustics(vec2 uv, float t) {
  float n1 = noise(uv * 13.0 + vec2(t * 0.24, t * 0.16));
  float n2 = noise(uv * 19.0 - vec2(t * 0.18, -t * 0.21) + vec2(n1 * 1.25));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.4);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  // Staged progressive reveal (0..1):
  // Stage 1: abyssal water settles -> Stage 2: turquoise coral shelf blooms -> Stage 3: caustics & motion
  float sAtmo = smoothstep(0.0, 0.38, uReveal);
  float sShelf = smoothstep(0.20, 0.72, uReveal);
  float sLife = smoothstep(0.50, 1.00, uReveal);

  // Center of the circular Blue Hole sinkhole in the 9:16 photo (~0.50, 0.37)
  vec2 holeCenter = vec2(0.50, 0.37);
  vec2 dHole = vec2((uv.x - holeCenter.x) * aspect, uv.y - holeCenter.y);
  float distHole = length(dHole);

  // Ultra-subtle rotational ocean current breathing around the circular rim
  float rimBand = exp(-pow((distHole - 0.22) * 5.2, 2.0));
  vec2 tangent = vec2(-dHole.y, dHole.x) / max(distHole, 0.04);
  vec2 currentDrift = tangent * rimBand * sin(uTime * 0.45 + distHole * 12.0) * 0.0022 * sLife;

  // Fine ocean surface wind ripple micro-refraction
  float breezeX = sin(uv.y * 22.0 + uTime * 0.68 + uv.x * 6.0) * 0.0014 * sLife;
  float breezeY = cos(uv.x * 19.0 - uTime * 0.52 + uv.y * 5.0) * 0.0012 * sLife;

  // Interactive concentric touch water ripple (real optical UV refraction + silver glint)
  vec2 touchWarp = vec2(0.0);
  float touchGlint = 0.0;
  if (uRipplePower > 0.005 && uRippleAge < 1.0) {
    vec2 dR = vec2((uv.x - uRipplePos.x) * aspect, uv.y - uRipplePos.y);
    float distR = length(dR);
    float ringRadius = uRippleAge * 0.46;
    float delta = distR - ringRadius;
    float env = exp(-delta * delta * 260.0) * (1.0 - uRippleAge) * uRipplePower;
    float wave = sin(delta * 85.0 - uRippleAge * 10.0) * env;
    vec2 dirR = dR / max(distR, 0.004);
    touchWarp = dirR * wave * 0.011;
    touchGlint = max(0.0, wave) * 0.42;
  }

  vec2 sampleUv = uUvRect.xy + (uv + currentDrift + vec2(breezeX, breezeY) + touchWarp) * uUvRect.zw;
  vec3 photo = texture(uHoleTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  // Identify the shallow turquoise coral ring directly from the photo's natural teal brightness
  float photoLum = dot(photo, vec3(0.299, 0.587, 0.114));
  float tealRichness = clamp((photo.g + photo.b * 0.65 - photo.r * 0.35), 0.0, 1.0);
  float shallowMask = smoothstep(0.14, 0.42, tealRichness) * smoothstep(0.09, 0.32, photoLum);

  // Dark deep-ocean base for Stage 1 progressive arrival
  vec3 deepInk = mix(
    vec3(0.008, 0.028, 0.056),
    vec3(0.005, 0.016, 0.034),
    uv.y
  );

  // Blend in the real Great Blue Hole photography smoothly as reveal advances
  float photoReveal = mix(sAtmo * 0.55, 1.0, sShelf);
  vec3 col = mix(deepInk, photo, photoReveal);

  // Sunlit caustics dancing gently ONLY across the shallow turquoise coral shelf
  float caust = shallowCaustics(vec2(uv.x * aspect, uv.y), uTime);
  vec3 causticColor = vec3(0.45, 0.90, 0.94);
  col += causticColor * caust * shallowMask * 0.17 * sLife;

  // Subtle living dark pulse inside the central Blue Hole abyss (eerie depth breath)
  float abyssCoreMask = 1.0 - smoothstep(0.08, 0.21, distHole);
  float breath = 0.5 + 0.5 * sin(uTime * 0.42);
  col *= 1.0 - abyssCoreMask * (0.14 + 0.08 * breath) * sLife;

  // Crisp water-surface sunlight glint from finger ripple
  col += vec3(0.68, 0.94, 0.98) * touchGlint;

  // Gentle editorial legibility veil at the very top AppBar & lower song list zone
  // (keeps the Great Blue Hole circle 100% crisp and unobstructed!)
  float topVeil = (1.0 - smoothstep(0.0, 0.13, uv.y)) * 0.34;
  float bottomVeil = smoothstep(0.56, 0.95, uv.y) * 0.48;
  col = mix(col, vec3(0.006, 0.018, 0.036), clamp(topVeil + bottomVeil, 0.0, 0.65));

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
