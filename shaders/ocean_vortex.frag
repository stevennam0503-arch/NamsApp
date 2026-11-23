#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uImageSize;
uniform vec4 uCrop;
uniform float uTime;
uniform float uPhase;
uniform vec2 uCenter;
uniform vec2 uRadii;
uniform float uTilt;
uniform vec2 uSunPos;
uniform float uSunMaskRadius;
uniform vec4 uTintColor;
uniform float uDebugMask;
uniform sampler2D uImage;

out vec4 fragColor;

float vortexProfile(float radius) {
  float core = mix(0.34, 1.0, smoothstep(0.28, 0.48, radius));
  float edge = 1.0 - smoothstep(1.02, 1.52, radius);
  return core * edge;
}

float softLightChannel(float base, float blend) {
  if (blend < 0.5) {
    return base - (1.0 - 2.0 * blend) * base * (1.0 - base);
  }
  return base + (2.0 * blend - 1.0) * (sqrt(max(base, 0.0)) - base);
}

void main() {
  vec2 screenUv = FlutterFragCoord().xy / uSize;
  vec2 imageUv = uCrop.xy + screenUv * uCrop.zw;
  float ripple = sin(imageUv.y * 48.0 + uTime * 0.34) *
      cos(imageUv.x * 32.0 - uTime * 0.22) * 0.0015;
  vec2 waterUv = imageUv + vec2(ripple, ripple * 0.65);

  vec2 relative = waterUv - uCenter;
  float cosine = cos(-uTilt);
  float sine = sin(-uTilt);
  vec2 local = vec2(
    relative.x * cosine - relative.y * sine,
    relative.x * sine + relative.y * cosine
  );
  vec2 ellipsePoint = local / uRadii;
  float radius = length(ellipsePoint);
  float angle = atan(ellipsePoint.y, ellipsePoint.x);
  float profile = vortexProfile(radius);
  float ellipseMask = smoothstep(0.20, 0.46, radius) *
      (1.0 - smoothstep(1.12, 1.48, radius));

  vec2 sunDelta = (imageUv - uSunPos) * vec2(uImageSize.x / uImageSize.y, 1.0);
  float sunMask = 1.0 - smoothstep(
    uSunMaskRadius * 0.43,
    uSunMaskRadius,
    length(sunDelta)
  );
  float swirlMask = ellipseMask * (1.0 - sunMask);
  float turn = -uPhase * profile * swirlMask;
  vec2 rotatedEllipse = vec2(cos(angle + turn), sin(angle + turn)) * radius;
  vec2 rotatedLocal = rotatedEllipse * uRadii;
  vec2 rotatedUv = uCenter + vec2(
    rotatedLocal.x * cosine + rotatedLocal.y * sine,
    -rotatedLocal.x * sine + rotatedLocal.y * cosine
  );
  vec2 sampleUv = mix(waterUv, rotatedUv, swirlMask);
  vec4 color = texture(uImage, sampleUv);

  float caustic = sin(imageUv.x * 44.0 + uTime * 0.19) *
      sin(imageUv.y * 61.0 - uTime * 0.15);
  float upperMask = 1.0 - smoothstep(0.32, 0.78, imageUv.y);
  color.rgb += vec3(0.11, 0.42, 0.49) *
      max(caustic, 0.0) * upperMask * 0.075;

  float sunDistance = length(sunDelta);
  float sunAngle = atan(sunDelta.y, sunDelta.x);
  float rays = pow(max(0.0, cos(sunAngle * 10.0 + 0.35)), 18.0);
  float raysFade = exp(-sunDistance * 1.6) *
      (1.0 - smoothstep(0.25, 0.78, sunDistance));
  float shimmer = 0.88 + 0.12 * sin(uTime * 0.52);
  color.rgb += vec3(1.0, 0.86, 0.57) * rays * raysFade * shimmer * 0.16;

  vec3 tinted = vec3(
    softLightChannel(color.r, uTintColor.r),
    softLightChannel(color.g, uTintColor.g),
    softLightChannel(color.b, uTintColor.b)
  );
  color.rgb = mix(color.rgb, tinted, uTintColor.a);

  if (uDebugMask > 0.5) {
    color.rgb = mix(color.rgb, vec3(1.0, 0.12, 0.08), swirlMask * 0.48);
  }
  fragColor = color;
}
