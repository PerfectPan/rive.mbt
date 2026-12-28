#version 300 es
precision highp float;
precision highp int;

in vec3 vWorld;
in vec3 vNormal;
in vec3 vLocal;
in float vShade;
out vec4 outColor;

uniform vec3 uCamPos, uLightDir, uKeyColor, uAmbient, uFogColor;
uniform float uKeyIntensity, uFogDensity, uFogScale;
uniform vec3 uBaseColor, uShadeColor, uFirNear, uFirMid, uFirFar;
uniform vec3 uEmissiveColor;
uniform float uOpacity;
uniform int uKind;
uniform int uClip;
uniform float uClipY;
uniform int uShadowEnabled;
uniform sampler2D uShadowMap;
uniform mat4 uLightVP;
uniform vec2 uShadowTexel;
uniform float uTime;
uniform float uMistDensity;
uniform vec2 uYRange;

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
float shadowFactor(vec3 world, vec3 n) {
  if (uShadowEnabled == 0) return 1.0;
  vec4 p = uLightVP * vec4(world, 1.0);
  if (p.w <= 0.0) return 1.0;
  vec3 ndc = p.xyz / p.w;
  vec3 tc = ndc * 0.5 + 0.5;
  if (tc.x < 0.0 || tc.x > 1.0 || tc.y < 0.0 || tc.y > 1.0 || tc.z > 1.0) return 1.0;
  float bias = 0.0006 + 0.0012 * (1.0 - clamp(dot(n, uLightDir), 0.0, 1.0));
  float lit = 0.0;
  for (int x = -1; x <= 1; x++) {
    for (int y = -1; y <= 1; y++) {
      float d = texture(uShadowMap, tc.xy + vec2(float(x), float(y)) * uShadowTexel).r;
      lit += (tc.z - bias <= d) ? 1.0 : 0.0;
    }
  }
  return lit / 9.0;
}
void main() {
  if (uClip == 1 && vWorld.y < uClipY) discard;
  vec3 N = normalize(vNormal);
  if (!gl_FrontFacing) N = -N;
  vec3 V = normalize(uCamPos - vWorld);
  vec3 L = normalize(uLightDir);

  if (uKind == 3 || uKind == 4) {
    vec3 e = uEmissiveColor;
    if (uKind == 4) {
      float r = length(vLocal.xy);
      e *= mix(1.0, 0.9, smoothstep(0.72, 1.05, r));
    }
    float fog = 1.0 - exp(-pow(length(vWorld - uCamPos) * uFogDensity * uFogScale, 2.0));
    e = mix(e, uFogColor, clamp(fog * 0.12, 0.0, 0.2));
    outColor = vec4(e, 1.0);
    return;
  }
  if (uKind == 5) {
    float h = clamp((vWorld.y - uYRange.x) / max(uYRange.y - uYRange.x, 0.01), 0.0, 1.0);
    float fade = smoothstep(0.0, 0.22, h) * (1.0 - smoothstep(0.62, 1.0, h));
    vec2 q = vec2(vWorld.x * 0.32 + uTime * 0.03, vWorld.y * 0.75 - uTime * 0.012);
    float f = 0.45 + 0.55 * noise2(q) * (0.65 + 0.35 * noise2(q * 2.7 + 4.0));
    float a = clamp(uOpacity * uMistDensity * fade * f * 0.22, 0.0, 0.35);
    vec3 c = mix(uBaseColor, uFogColor, 0.18) * (uAmbient * 1.4 + uKeyColor * 0.35);
    outColor = vec4(c, a);
    return;
  }

  vec3 base = uBaseColor;
  if (uKind == 1) {
    float s = clamp(vShade, 0.0, 1.0);
    base = mix(mix(uFirNear, uFirMid, clamp(s * 2.0, 0.0, 1.0)),
               uFirFar, clamp(s * 2.0 - 1.0, 0.0, 1.0));
  } else if (uKind == 2) {
    float grad = clamp(vLocal.y * 1.25 + 0.42, 0.0, 1.0);
    float lightSide = clamp(dot(N, L) * 0.5 + 0.5, 0.0, 1.0);
    float lit = clamp(grad * 0.72 + lightSide * 0.28, 0.0, 1.0);
    base = mix(uShadeColor, uBaseColor, lit);
  }
  float ndl = dot(N, L);
  float wrap = clamp((ndl + 0.38) / 1.38, 0.0, 1.0);
  float sh = (uKind == 2) ? 1.0 : shadowFactor(vWorld, N);
  vec3 hemi = uAmbient * (0.58 + 0.42 * clamp(N.y, -0.25, 1.0));
  vec3 col = base * (hemi + uKeyColor * uKeyIntensity * wrap * sh);
  float rim = pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 3.0);
  col += uKeyColor * rim * (0.16 + 0.14 * base) * (0.35 + 0.65 * sh);
  float fiber = noise2(vWorld.xz * 34.0 + vWorld.y * 41.0);
  col *= 0.98 + 0.04 * fiber;
  float fog = 1.0 - exp(-pow(length(vWorld - uCamPos) * uFogDensity * uFogScale, 2.0));
  col = mix(col, uFogColor, clamp(fog, 0.0, 1.0));
  float alpha = (uKind == 2) ? uOpacity : 1.0;
  outColor = vec4(max(col, 0.0), alpha);
}
