#include <flutter/runtime_effect.glsl>

// Tầng 0 — Hố Xanh Đại Dương (The Great Blue Hole v2 — Luminous Avatar Lagoon).
// Samples seamlessly framed `great_blue_hole.webp` with sunlit caustics dancing
// strictly across the glowing aquamarine coral ring, calm velvet sapphire depth
// inside the circular abyss, and optical water-surface refraction ripples on tap.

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

float shallowCaustics(vec2 uv, float t) {
  float n1 = noise(uv * 13.5 + vec2(t * 0.24, t * 0.16));
  float n2 = noise(uv * 19.5 - vec2(t * 0.18, -t * 0.21) + vec2(n1 * 1.25));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.3);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  float sAtmo = smoothstep(0.0, 0.36, uReveal);
  float sShelf = smoothstep(0.18, 0.70, uReveal);
  float sLife = smoothstep(0.48, 1.00, uReveal);

  // Center of the Great Blue Hole in repositioned v2 plate (~0.50, 0.395)
  vec2 holeCenter = vec2(0.50, 0.395);
  vec2 dHole = vec2((uv.x - holeCenter.x) * aspect, uv.y - holeCenter.y);
  float distHole = length(dHole);

  // Slow organic circular current breathing along the luminous reef drop-off
  float rimBand = exp(-pow((distHole - 0.23) * 5.0, 2.0));
  vec2 tangent = vec2(-dHole.y, dHole.x) / max(distHole, 0.04);
  vec2 currentDrift = tangent * rimBand * sin(uTime * 0.44 + distHole * 11.5) * 0.0020 * sLife;

  // Fine sunlit liquid surface shimmer
  float breezeX = sin(uv.y * 22.0 + uTime * 0.66 + uv.x * 5.5) * 0.0014 * sLife;
  float breezeY = cos(uv.x * 19.0 - uTime * 0.50 + uv.y * 5.0) * 0.0012 * sLife;

  // Interactive optical concentric water ripple
  vec2 touchWarp = vec2(0.0);
  float touchGlint = 0.0;
  if (uRipplePower > 0.005 && uRippleAge < 1.0) {
    vec2 dR = vec2((uv.x - uRipplePos.x) * aspect, uv.y - uRipplePos.y);
    float distR = length(dR);
    float ringRadius = uRippleAge * 0.48;
    float delta = distR - ringRadius;
    float env = exp(-delta * delta * 250.0) * (1.0 - uRippleAge) * uRipplePower;
    float wave = sin(delta * 84.0 - uRippleAge * 10.0) * env;
    vec2 dirR = dR / max(distR, 0.004);
    touchWarp = dirR * wave * 0.011;
    touchGlint = max(0.0, wave) * 0.45;
  }

  vec2 sampleUv = uUvRect.xy + (uv + currentDrift + vec2(breezeX, breezeY) + touchWarp) * uUvRect.zw;
  vec3 photo = texture(uHoleTex, clamp(sampleUv, 0.001, 0.999)).rgb;

  // Detect the glowing aquamarine reef shelf from the image's natural luminance & cyan richness
  float photoLum = dot(photo, vec3(0.299, 0.587, 0.114));
  float aquaRichness = clamp(photo.g * 0.72 + photo.b * 0.52 - photo.r * 0.25, 0.0, 1.0);
  float shallowMask = smoothstep(0.18, 0.52, aquaRichness) * smoothstep(0.14, 0.42, photoLum);

  vec3 deepInk = mix(
    vec3(0.008, 0.032, 0.068),
    vec3(0.005, 0.018, 0.042),
    uv.y
  );

  vec3 col = mix(deepInk, photo, mix(sAtmo * 0.58, 1.0, sShelf));

  // Jewel-like solar caustics shimmering strictly over the shallow turquoise reef ring
  float caust = shallowCaustics(vec2(uv.x * aspect, uv.y), uTime);
  col += vec3(0.46, 0.94, 0.98) * caust * shallowMask * 0.18 * sLife;

  // Subtle living abyssal breath inside the bottomless central sapphire circle
  float abyssCoreMask = 1.0 - smoothstep(0.08, 0.20, distHole);
  float breath = 0.5 + 0.5 * sin(uTime * 0.40);
  col *= 1.0 - abyssCoreMask * (0.12 + 0.07 * breath) * sLife;

  col += vec3(0.72, 0.96, 1.0) * touchGlint;

  // Subtle protective vignette ONLY at extreme AppBar & lower library zone
  float topVeil = (1.0 - smoothstep(0.0, 0.12, uv.y)) * 0.30;
  float bottomVeil = smoothstep(0.60, 0.96, uv.y) * 0.40;
  col = mix(col, vec3(0.006, 0.020, 0.044), clamp(topVeil + bottomVeil, 0.0, 0.58));

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
