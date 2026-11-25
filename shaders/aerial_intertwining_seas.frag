#include <flutter/runtime_effect.glsl>

// Tầng 0 — Góc nhìn từ trên cao nhìn xuống 2 vùng biển đan xen vào nhau.
// Designed for cool mobile thermals (3-octave value noise + single light warp,
// zero heavy loops) while evoking Monet / Shinkai painterly depth & silk foam.

uniform vec2 uSize;
uniform float uTime;
uniform float uAtmo;      // Stage 1 (0 -> 1): luminous depth fields
uniform float uStruct;    // Stage 2 (0 -> 1): interlacing eddies & foam lace
uniform float uLife;      // Stage 3 (0 -> 1): sunlit sparkles & gentle glints
uniform vec2 uTouch;      // Normalized touch position (0..1)
uniform float uTouchAge;  // Seconds since touch (> 2.6 = inactive)

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Lightweight 3-octave FBM (ultra cool on mobile GPU at 18-20 fps).
float fbm3(vec2 p) {
  float sum = 0.0;
  float amp = 0.54;
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 3; i++) {
    sum += amp * vnoise(p);
    p = rot * p * 2.04 + vec2(7.3, 13.7);
    amp *= 0.48;
  }
  return sum;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);
  vec2 p = vec2((uv.x - 0.5) * aspect, uv.y - 0.5);

  float t = uTime * 0.16;

  // Interactive finger eddy: bends the two seas organically where touched.
  vec2 touchDelta = vec2((uv.x - uTouch.x) * aspect, uv.y - uTouch.y);
  float touchDist = length(touchDelta);
  float touchEnv = 0.0;
  float rippleRing = 0.0;
  if (uTouchAge >= 0.0 && uTouchAge < 2.6) {
    float k = uTouchAge / 2.6;
    touchEnv = sin(k * 3.14159) * exp(-touchDist * 3.8);
    float radius = 0.04 + k * 0.42;
    float ringDist = abs(touchDist - radius);
    rippleRing = exp(-ringDist * 34.0) * (1.0 - k) * exp(-touchDist * 1.4);
    float swirlAngle = touchEnv * 1.35;
    float cs = cos(swirlAngle);
    float sn = sin(swirlAngle);
    p += (mat2(cs, -sn, sn, cs) * touchDelta - touchDelta) * 0.48;
  }

  // Single soft domain warp producing silk-like intertwining ocean currents.
  vec2 q = vec2(
    fbm3(p * 2.1 + vec2(t * 0.55, -t * 0.42)),
    fbm3(p * 2.1 + vec2(-t * 0.38, t * 0.62) + vec2(4.1, 2.7))
  );
  float flow = fbm3(p * 2.6 + (q - 0.5) * (1.45 * uStruct) + vec2(0.0, -t * 0.55));
  float detail = fbm3(p * 5.2 - q * 1.1 + vec2(t * 0.32, -t * 0.85));

  // Sinuous diagonal convergence spine separating the two seas:
  // Upper-left sunlit turquoise sea vs lower-right deep midnight indigo sea.
  float diagonal = p.x * 1.08 + p.y * 0.42;
  float meander =
      sin(p.y * 4.4 - t * 1.7) * 0.14 +
      cos(p.y * 2.1 + t * 0.9) * 0.08 +
      (flow - 0.5) * (0.42 * uStruct);
  float seam = diagonal + meander;

  // Smooth artistic mixing across the convergence front (0 = turquoise, 1 = midnight indigo).
  float seaMix = smoothstep(-0.32, 0.34, seam);

  // Palette 1: Sunlit pelagic turquoise-teal (left/top current)
  vec3 tealDeep = vec3(0.028, 0.145, 0.245);
  vec3 tealMid = vec3(0.055, 0.285, 0.385);
  vec3 tealLight = vec3(0.165, 0.565, 0.610);
  vec3 turquoiseSea = mix(tealDeep, tealMid, smoothstep(0.20, 0.78, flow));
  turquoiseSea = mix(
    turquoiseSea,
    tealLight,
    smoothstep(0.54, 0.92, flow * 0.75 + detail * 0.35) * (0.65 + 0.35 * uAtmo)
  );

  // Palette 2: Abyssal midnight cobalt-indigo (right/bottom current)
  vec3 indigoAbyss = vec3(0.012, 0.042, 0.105);
  vec3 indigoDeep = vec3(0.032, 0.105, 0.235);
  vec3 indigoCrest = vec3(0.090, 0.235, 0.440);
  vec3 indigoSea = mix(indigoAbyss, indigoDeep, smoothstep(0.22, 0.78, flow));
  indigoSea = mix(
    indigoSea,
    indigoCrest,
    smoothstep(0.56, 0.90, detail) * 0.55 * uAtmo
  );

  // Base frame-0 calm oceanic gradient -> blends seamlessly into Stage 1+ live currents.
  vec3 frame0Base = mix(
    vec3(0.039, 0.200, 0.310),
    vec3(0.014, 0.055, 0.125),
    smoothstep(-0.45, 0.55, uv.x * 0.55 + uv.y * 0.75 - 0.15)
  );
  vec3 seas = mix(turquoiseSea, indigoSea, seaMix);
  vec3 col = mix(frame0Base, seas, clamp(uAtmo * 0.95 + 0.05, 0.0, 1.0));

  // Stage 2: Intertwining silk seafoam lace along the meeting edge of both seas.
  float bandPrimary = exp(-pow(seam * 6.8, 2.0));
  float bandSecondary = exp(-pow((seam - 0.11 * sin(p.y * 6.0 - t * 1.4)) * 9.5, 2.0));
  float bandTertiary = exp(-pow((seam + 0.09 * cos(p.y * 5.2 + t * 1.1)) * 10.5, 2.0));
  float foamMask = (bandPrimary * 0.72 + bandSecondary * 0.36 + bandTertiary * 0.28);
  float lace = smoothstep(0.36, 0.78, detail * 0.78 + flow * 0.32);
  float foamStrength = foamMask * (0.28 + 0.72 * lace) * uStruct;

  vec3 foamAqua = vec3(0.46, 0.92, 0.93);
  vec3 foamSilver = vec3(0.86, 0.96, 1.00);
  col = mix(col, mix(foamAqua, foamSilver, lace * 0.65), clamp(foamStrength * 0.58, 0.0, 0.68));

  // Soft swirling current ribbons weaving outward from the seam.
  float ribbonWave = sin((seam * 18.0) + flow * 5.5 - t * 1.6);
  float ribbon = smoothstep(0.82, 0.99, ribbonWave) * exp(-abs(seam) * 3.1) * uStruct;
  col += vec3(0.24, 0.76, 0.84) * ribbon * 0.18;

  // Stage 3: Sunlit upper water shimmer & subtle bioluminescent foam glints.
  float sunMist = exp(-pow((uv.x - 0.28) * 1.9, 2.0) - pow((uv.y - 0.12) * 2.4, 2.0));
  col += vec3(0.18, 0.68, 0.74) * sunMist * 0.16 * uAtmo;

  float glint = pow(clamp(detail * flow * 1.55, 0.0, 1.0), 5.0) * (0.35 + 0.65 * bandPrimary);
  col += vec3(0.70, 0.97, 0.98) * glint * 0.42 * uLife;

  // Interactive bioluminescent ripple & eddy bloom on finger touch.
  col += vec3(0.30, 0.92, 0.90) * (rippleRing * 0.42 + touchEnv * 0.14);

  // Subtle top/bottom vignette keeping header wordmark & song list effortlessly legible.
  float topSoftScrim = smoothstep(0.0, 0.18, uv.y);
  float bottomDeepening = smoothstep(0.45, 1.0, uv.y);
  col *= mix(0.82, 1.0, topSoftScrim);
  col = mix(col, vec3(0.010, 0.036, 0.082), bottomDeepening * 0.48);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
