#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;

uniform vec3 uCamPos, uCamF, uCamS, uCamU;
uniform float uTanH, uTanV, uTime;
uniform vec3 uSkyTop, uSkyMid, uSkyHorizon, uHorizonGlow;
uniform vec3 uSunDir, uSunColor, uSunHalo;
uniform float uSunAngular, uSunIntensity, uSunCore;
uniform vec3 uStarColor;
uniform float uStarIntensity;
uniform vec3 uCloudColor, uCloudShade, uFogColor;
uniform float uCloudOpacity, uCloudTime;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}
float noise2(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
             mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
  float s = 0.0, a = 0.5;
  for (int i = 0; i < 4; i++) {
    s += a * noise2(p);
    p = mat2(1.6, 1.2, -1.2, 1.6) * p;
    a *= 0.5;
  }
  return s;
}
void main() {
  vec2 ndc = vUv * 2.0 - 1.0;
  vec3 dir = normalize(uCamF + uCamS * ndc.x * uTanH + uCamU * ndc.y * uTanV);
  float h = dir.y;
  float up = clamp(h, 0.0, 1.0);
  vec3 col = mix(uSkyHorizon, uSkyMid, smoothstep(0.0, 0.34, up));
  col = mix(col, uSkyTop, smoothstep(0.16, 0.82, up));

  float sunDot = clamp(dot(dir, uSunDir), -1.0, 1.0);
  float ang = acos(sunDot);
  float radius = asin(clamp(uSunAngular, 0.0015, 0.85));
  vec3 flatDir = normalize(vec3(dir.x, 0.0001, dir.z));
  vec3 flatSun = normalize(vec3(uSunDir.x, 0.0001, uSunDir.z));
  float az = pow(max(dot(flatDir, flatSun), 0.0), 5.0);
  float horizonBand = exp(-max(h, 0.0) * 9.0) * (0.25 + 0.75 * az);
  col = mix(col, uHorizonGlow, clamp(horizonBand * 0.42, 0.0, 0.55));
  col += uHorizonGlow * az * exp(-max(h, 0.0) * 3.5) * 0.22;

  // Soft sun/moon halo and optional core (the reflection pass uses the core).
  float tight = exp(-pow(ang / max(radius * 2.8, 0.04), 2.0));
  float wide = exp(-ang * 5.0) * 0.24;
  col += uSunHalo * uSunIntensity * (tight * 0.26 + wide * 0.24);
  float disc = 1.0 - smoothstep(radius * 0.86, radius * 1.06, ang);
  col += uSunColor * uSunIntensity * disc * uSunCore * 1.35;

  // High thin paper clouds over the lake.
  if (h > 0.015) {
    vec2 cuv = dir.xz / max(h + 0.2, 0.09);
    cuv = cuv * 0.3 + vec2(uCloudTime * 0.006, 0.0);
    float n = fbm(cuv * vec2(2.1, 4.6) + vec2(0.0, 11.0));
    n += 0.35 * fbm(cuv * vec2(5.0, 9.0) - vec2(uCloudTime * 0.004, 3.0));
    float band = smoothstep(0.62, 0.9, n);
    float fade = smoothstep(0.02, 0.16, h) * (1.0 - smoothstep(0.55, 0.92, h));
    float cover = band * fade * uCloudOpacity * 0.62;
    vec3 lit = mix(uCloudShade, uCloudColor, clamp(0.35 + 0.65 * tight + 0.25 * horizonBand, 0.0, 1.0));
    col = mix(col, lit + uSunHalo * tight * 0.10, clamp(cover, 0.0, 0.62));
  }

  // Low mist sheet on the far water line.
  float mist = exp(-max(h, 0.0) * 22.0) * (0.45 + 0.55 * fbm(vec2(dir.x * 4.0 + uCloudTime * 0.012, 2.0)));
  col = mix(col, uFogColor * 1.12, clamp(mist * 0.14, 0.0, 0.24));

  // Stars: sparse twinkling field, a soft Milky Way band, shaded away from the moon.
  if (uStarIntensity > 0.01 && h > 0.03) {
    float sunAng = acos(clamp(sunDot, -1.0, 1.0));
    float sunFade = smoothstep(0.16, 0.55, sunAng);
    float horizonFade = smoothstep(0.03, 0.26, h);
    float bandCoord = dir.y * 1.25 - dir.x * 0.42 + dir.z * 0.12;
    float band = exp(-pow((bandCoord - 0.12) / 0.28, 2.0));
    float dust = fbm(dir.xz * 4.2 + dir.y * 6.0);
    col += uStarColor * band * (0.022 + 0.07 * dust) * uStarIntensity * sunFade * horizonFade;
    vec2 sp = dir.xz / (h + 0.32) * 26.0;
    vec2 cell = floor(sp);
    float seed = hash21(cell);
    vec2 off = vec2(hash21(cell + 17.3), hash21(cell + 41.7)) - 0.5;
    float d = length(fract(sp) - 0.5 - off * 0.55);
    float star = (1.0 - smoothstep(0.0, 0.14, d)) * step(0.936, seed);
    vec2 sp2 = sp * 1.85 + 19.3;
    vec2 cell2 = floor(sp2);
    float seed2 = hash21(cell2 + 5.1);
    vec2 off2 = vec2(hash21(cell2 + 9.3), hash21(cell2 + 27.7)) - 0.5;
    float d2 = length(fract(sp2) - 0.5 - off2 * 0.5);
    float star2 = (1.0 - smoothstep(0.0, 0.18, d2)) * step(0.965, seed2);
    float twinkle = 0.72 + 0.28 * sin(uTime * 1.8 + seed * 61.0);
    float brightness = (star * 1.15 + star2 * 0.7) * (0.75 + 0.85 * band);
    col += uStarColor * brightness * twinkle * uStarIntensity * sunFade * horizonFade * 1.25;
  }

  // Below the horizon is never seen on the water surface; keep a quiet ink tone.
  col = mix(col, uFogColor * 0.55, 1.0 - smoothstep(-0.12, 0.0, h));
  outColor = vec4(max(col, 0.0), 1.0);
}
