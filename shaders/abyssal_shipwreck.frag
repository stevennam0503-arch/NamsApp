#include <flutter/runtime_effect.glsl>

// Tầng 4 — Đáy đại dương đen ngòm, chạm/vuốt phát sáng lân tinh + sóng sonar
// soi lộ con tàu đắm cổ đại ẩn sâu dưới bóng tối vực thẳm.
// Runs per-pixel dynamic bioluminescent lighting + animated underwater caustics
// on GPU with zero CPU blur lag.

uniform vec2 uSize;
uniform float uTime;

// Active touch / drag bioluminescent lantern (0ms instant response)
uniform vec2 uTouchPos;       // normalized 0..1
uniform float uTouchPower;    // 0..1 smooth fade

// Trailing linger lantern from previous touch
uniform vec2 uTrailPos;       // normalized 0..1
uniform float uTrailPower;    // 0..1 smooth fade

// Expanding deep-sea sonar wave illuminating entire shipwreck silhouette
uniform vec2 uSonarOrigin;    // normalized 0..1
uniform float uSonarProgress; // 0..1 (>= 1.0 inactive)

// Autonomous abyssal creature light (jellyfish / anglerfish / rising bubbles)
uniform vec2 uCreaturePos;    // normalized 0..1
uniform float uCreaturePower; // 0..1

// Pre-baked sunken galleon & abyssal trench relief artwork
uniform sampler2D uShipTex;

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

// Fast underwater caustic web (only 2 noise taps -> super cool on mobile GPU).
float caustics(vec2 uv, float t) {
  float n1 = noise(uv * 9.5 + vec2(t * 0.55, -t * 0.35));
  float n2 = noise(uv * 14.0 - vec2(t * 0.42, t * 0.48) + vec2(n1 * 1.4));
  float ridge = 1.0 - abs(n2 * 2.0 - 1.0);
  return pow(clamp(ridge, 0.0, 1.0), 3.2);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);

  // Sample pre-baked sunken galleon relief artwork:
  // R = fine structural highlights (ribs, mast, rigging, anchor, carvings)
  // G = hull wood volume & deck relief
  // B = abyssal seabed & coral silhouette
  vec4 ship = texture(uShipTex, uv);
  float detail = ship.r;
  float hull = ship.g;
  float trench = ship.b;
  float mask = ship.a;

  // Pitch-black abyssal obsidian base with ultra-subtle depth breath (~1.5% lum)
  vec3 abyssBase = mix(
    vec3(0.004, 0.012, 0.026),
    vec3(0.002, 0.006, 0.014),
    uv.y
  );

  // Compute aspect-corrected distances to light sources
  vec2 dTouch = vec2((uv.x - uTouchPos.x) * aspect, uv.y - uTouchPos.y);
  float distTouch = length(dTouch);

  vec2 dTrail = vec2((uv.x - uTrailPos.x) * aspect, uv.y - uTrailPos.y);
  float distTrail = length(dTrail);

  vec2 dCreature = vec2((uv.x - uCreaturePos.x) * aspect, uv.y - uCreaturePos.y);
  float distCreature = length(dCreature);

  // 1. Bioluminescent Finger Lantern (organic dual-radius falloff + soft shimmer)
  float lanternCore = exp(-distTouch * distTouch * 26.0) * uTouchPower;
  float lanternHalo = exp(-distTouch * 3.8) * uTouchPower;
  float trailHalo = exp(-distTrail * 4.4) * uTrailPower * 0.72;

  // 2. Self-lit Abyssal Creature Aura (casts real colored light onto ship planks!)
  float creatureCore = exp(-distCreature * distCreature * 55.0) * uCreaturePower;
  float creatureHalo = exp(-distCreature * 5.2) * uCreaturePower * 0.85;

  // 3. Expanding Bioluminescent Sonar Sweep illuminating entire galleon silhouette
  float sonarRing = 0.0;
  float sonarWake = 0.0;
  if (uSonarProgress > 0.0 && uSonarProgress < 1.0) {
    vec2 dSonar = vec2((uv.x - uSonarOrigin.x) * aspect, uv.y - uSonarOrigin.y);
    float distSonar = length(dSonar);
    float radius = uSonarProgress * 1.38;
    float edgeDist = distSonar - radius;
    float fade = (1.0 - uSonarProgress) * smoothstep(0.0, 0.08, uSonarProgress);
    sonarRing = exp(-edgeDist * edgeDist * 680.0) * fade;
    // Soft trailing wake right behind the sonar wave front
    sonarWake = exp(-max(0.0, -edgeDist) * 10.5) * step(edgeDist, 0.02) * fade * 0.65;
  }

  // Animated underwater caustic web visible only inside illuminated pools
  float totalIllum = clamp(
    lanternHalo * 1.15 + trailHalo + creatureHalo + sonarWake * 1.1 + sonarRing * 1.4,
    0.0,
    1.6
  );
  float c = totalIllum > 0.01 ? caustics(uv, uTime) : 0.0;

  // Haunting barely-visible phantom presence in pitch black (1.5% ambient)
  float phantom = 0.018 * mask;

  // Material coloration of the ancient sunken galleon under bioluminescent light:
  // Aged timber teal-sepia + emerald-cyan corroded brass + electric aqua highlights
  vec3 woodColor = mix(
    vec3(0.055, 0.210, 0.275),   // submerged dark oak
    vec3(0.240, 0.640, 0.680),   // illuminated timber ribs & carvings
    clamp(hull * 0.7 + detail * 0.5, 0.0, 1.0)
  );
  vec3 highlightColor = vec3(0.56, 0.97, 0.95);
  vec3 warmLanternTint = vec3(0.95, 0.80, 0.45); // subtle ancient gold glint on ship details
  vec3 trenchColor = vec3(0.025, 0.105, 0.165);

  vec3 shipAlbedo = trenchColor * trench + woodColor * hull + mix(highlightColor, warmLanternTint, 0.22) * detail * 0.95;

  // Combine illumination + caustic refraction dancing across the sunken hull
  float shipLight = phantom + totalIllum * (0.85 + 0.55 * c);
  vec3 litShip = shipAlbedo * shipLight;

  // Crisp glowing edge flash when the sonar ring sweeps across ship ribs & rigging
  vec3 sonarEdgeFlash = vec3(0.42, 0.96, 0.94) * sonarRing * (0.22 + (detail + hull * 0.6) * 1.45);

  // Volumetric scattering in dark water around touch lantern & creature
  vec3 waterScatter =
      vec3(0.14, 0.78, 0.82) * (lanternCore * 0.48 + lanternHalo * 0.14 + trailHalo * 0.10) +
      vec3(0.32, 0.88, 0.96) * (creatureCore * 0.52 + creatureHalo * 0.14);

  // Subtle amber glow inside the broken stern cabin windows when illuminated
  vec2 cabinDelta = vec2((uv.x - 0.74) * aspect, uv.y - 0.59);
  float cabinGlow = exp(-dot(cabinDelta, cabinDelta) * 180.0) * totalIllum * hull;
  vec3 ghostCabin = vec3(1.0, 0.76, 0.36) * cabinGlow * 0.55;

  vec3 col = abyssBase + litShip + sonarEdgeFlash + waterScatter + ghostCabin;

  // Keep extreme edges deep obsidian so glass cards float cleanly in the abyss
  float edgeVignette = smoothstep(0.0, 0.14, uv.y) * smoothstep(1.0, 0.88, uv.y);
  col *= mix(0.75, 1.0, edgeVignette);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
