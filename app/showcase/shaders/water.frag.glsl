#version 300 es
precision highp float;
in vec3 vWorld;
in vec4 vReflClip;
out vec4 outColor;

uniform vec3 uCamPos, uLightDir, uKeyColor, uAmbient, uFogColor;
uniform vec3 uDeep, uShallow, uGlitter, uSunColor, uSunPos;
uniform float uSunIntensity, uKeyIntensity, uFogDensity, uTime, uWaveSpeed;
uniform float uWaveAmp, uChoppiness, uReflection;
uniform vec2 uWindDir;
uniform sampler2D uReflectionTex;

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
vec3 waveNormal(vec2 p, float t) {
  vec2 w = normalize(uWindDir + vec2(1e-4));
  vec2 q = vec2(-w.y, w.x);
  vec2 d = normalize(w + q);
  float a = uWaveAmp * (0.85 + 0.25 * uChoppiness);
  float p1 = dot(p, w) * 0.32 + t * 1.15;
  float p2 = dot(p, q) * 0.71 + t * 1.65 + 1.7;
  float p3 = dot(p, d) * 1.43 + t * 2.25 + 0.4;
  float dx = a * w.x * 0.32 * cos(p1)
    + a * 0.52 * q.x * 0.71 * cos(p2)
    + a * 0.26 * d.x * 1.43 * cos(p3);
  float dz = a * w.y * 0.32 * cos(p1)
    + a * 0.52 * q.y * 0.71 * cos(p2)
    + a * 0.26 * d.y * 1.43 * cos(p3);
  // Fine wind ripples keep the water from reading as glass.
  vec2 rp = p * 2.4 + vec2(t * 0.35, -t * 0.22);
  float rip = noise2(rp) - 0.5;
  float rip2 = noise2(rp * 2.1 + 7.0) - 0.5;
  dx += rip * 0.15 + rip2 * 0.075;
  dz += rip2 * 0.15 - rip * 0.075;
  return normalize(vec3(-dx, 1.0, -dz));
}
void main() {
  float t = uTime * uWaveSpeed;
  vec3 N = waveNormal(vWorld.xz, t);
  vec3 V = normalize(uCamPos - vWorld);
  float ndv = clamp(dot(N, V), 0.0, 1.0);
  float fres = 0.025 + 0.975 * pow(1.0 - ndv, 5.0);
  float mirror = clamp(fres * uReflection + 0.08 * uReflection, 0.0, 0.96);

  vec2 uv = vReflClip.xy / max(vReflClip.w, 0.0001) * 0.5 + 0.5;
  uv += N.xz * (0.022 + 0.016 * (1.0 - ndv));
  uv = clamp(uv, vec2(0.002), vec2(0.998));
  vec3 refl = texture(uReflectionTex, uv).rgb;

  float crest = clamp(N.y * 0.5 + 0.5, 0.0, 1.0);
  vec3 body = mix(uDeep, uShallow, clamp(0.22 + 0.5 * (1.0 - ndv) + 0.16 * crest, 0.0, 1.0));
  body *= uAmbient * 1.35 + uKeyColor * uKeyIntensity * 0.28;
  vec3 col = mix(body, refl, mirror);

  vec3 Ls = normalize(uSunPos - vWorld);
  vec3 Hs = normalize(V + Ls);
  float nh = max(dot(N, Hs), 0.0);
  float spec = pow(nh, 420.0) * 7.0 + pow(nh, 80.0) * 0.65;
  float sparkle = smoothstep(0.82, 1.0, noise2(vWorld.xz * 5.5 + t * 0.8));
  col += uGlitter * (spec * uSunIntensity + sparkle * pow(nh, 48.0) * 0.45 * uSunIntensity);
  col += uSunColor * pow(nh, 16.0) * 0.10 * uSunIntensity;

  float dist = length(vWorld - uCamPos);
  float fog = 1.0 - exp(-pow(dist * uFogDensity * 1.15, 2.0));
  col = mix(col, uFogColor, clamp(fog, 0.0, 1.0));
  outColor = vec4(max(col, 0.0), 1.0);
}
