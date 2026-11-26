#include <flutter/runtime_effect.glsl>

// Real-time GPU Swimming Undulation + Live Sunlit Caustics Shader for the 3D Dolphin!
// Eliminates the "stiff cardboard" look completely by driving a traveling
// cetacean spine wave (head calm -> flexible midsection -> graceful tail fluke
// beats), live animated sunlight caustics shimmering along its curved dorsal
// back, and subtle Pandora turquoise-gold-magenta iridescent highlights!
// Outputs premultiplied RGBA for clean BlendMode.srcOver compositing.

uniform vec2 uCenter;    // [0..1] dolphin center in canvas logical px
uniform vec2 uHalfSize;  // [2..3] dolphin rendered half-width & half-height in px
uniform float uAngle;    // [4]    glide pitch/rotation in radians
uniform float uTime;     // [5]    elapsed seconds
uniform float uOpacity;  // [6]    0..1 reveal opacity
uniform float uSunCatch; // [7]    0..1 intensity when gliding through sunbeams

uniform sampler2D uDolphinTex; // sampler 0 (solitary_dolphin.webp RGBA)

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

float dorsalCaustics(vec2 uv, float t) {
  float n1 = noise(uv * 11.0 + vec2(-t * 1.15, t * 0.55));
  float n2 = noise(uv * 17.0 - vec2(t * 0.85, -t * 0.70) + vec2(n1 * 1.35));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.0);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;

  // Transform fragment into dolphin's unrotated local frame cleanly (Impeller+Skia safe!)
  vec2 rel = frag - uCenter;
  float ca = cos(-uAngle);
  float sa = sin(-uAngle);
  vec2 local = vec2(rel.x * ca - rel.y * sa, rel.x * sa + rel.y * ca);
  vec2 uv = local / max(2.0 * uHalfSize, vec2(1.0)) + vec2(0.5);

  // Normalized spine coordinate: head on right (uv.x ~ 0.9 -> spine 0.0),
  // flexible peduncle & tail fluke on left (uv.x ~ 0.08 -> spine 1.0).
  float spine = clamp((0.88 - uv.x) / 0.82, 0.0, 1.0);

  // Authentic biological cetacean swimming wave traveling head -> tail!
  float swimWave = sin(spine * 6.4 - uTime * 4.5) * pow(spine, 1.60) * 0.105;
  float gentleBob = sin(-uTime * 4.5 + 0.8) * 0.014;
  // Subtle length conservation flex along x as tail beats
  float xFlex = cos(spine * 6.4 - uTime * 4.5) * pow(spine, 2.0) * 0.016;

  vec2 sampleUv = vec2(uv.x + xFlex, uv.y - swimWave - gentleBob);

  if (sampleUv.x <= 0.002 || sampleUv.x >= 0.998 ||
      sampleUv.y <= 0.002 || sampleUv.y >= 0.998) {
    fragColor = vec4(0.0);
    return;
  }

  vec4 tex = texture(uDolphinTex, sampleUv);
  float alpha = tex.a * uOpacity;
  if (alpha <= 0.004) {
    fragColor = vec4(0.0);
    return;
  }

  // Un-premultiply safely in case engine pre-multiplied the uploaded RGBA texture
  vec3 rgb = tex.rgb / max(tex.a, 0.001);

  // 1. Animated sunlit water caustics sliding organically across the curved sunlit back
  float dorsalMask = smoothstep(0.64, 0.20, sampleUv.y);
  float caust = dorsalCaustics(sampleUv, uTime);
  vec3 sunShimmer = mix(vec3(0.32, 0.92, 1.0), vec3(1.0, 0.95, 0.76), uSunCatch);
  rgb += sunShimmer * caust * dorsalMask * (0.20 + 0.22 * uSunCatch);

  // 2. Subtle luminous iridescent Pandora cyan-orchid-gold sheen shifting along the flex!
  float flexSlope = cos(spine * 6.4 - uTime * 4.5);
  vec3 irid = mix(vec3(0.18, 0.86, 0.98), vec3(0.66, 0.56, 1.00), 0.5 + 0.5 * sin(uTime * 1.1 + spine * 4.0));
  rgb += irid * dorsalMask * max(0.0, flexSlope) * 0.14;

  rgb = clamp(rgb, 0.0, 1.0);
  // Premultiplied RGBA output required by Flutter RuntimeEffect
  fragColor = vec4(rgb * alpha, alpha);
}
