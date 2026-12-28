#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uScene;
uniform sampler2D uBloom;
uniform float uExposure, uBloomStrength, uSaturation, uVignette, uGrain, uTime;
uniform vec2 uResolution;

vec3 aces(vec3 x) {
  return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}
float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}
void main() {
  vec3 col = texture(uScene, vUv).rgb;
  vec3 bloom = texture(uBloom, vUv).rgb;
  col += bloom * uBloomStrength;
  col *= uExposure;
  col = aces(col);
  float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
  col = mix(vec3(luma), col, uSaturation);
  vec2 q = vUv * 2.0 - 1.0;
  float vig = 1.0 - smoothstep(0.38, 1.42, length(q * vec2(0.92, 1.0)));
  col *= mix(1.0, vig, uVignette);
  col = pow(max(col, 0.0), vec3(1.0 / 2.2));
  float g = hash21(gl_FragCoord.xy + fract(uTime * 1.37) * 91.0) - 0.5;
  float fiber = hash21(floor(gl_FragCoord.xy * 0.5)) - 0.5;
  col += (g * 0.65 + fiber * 0.35) * uGrain;
  col += (hash21(gl_FragCoord.xy + 3.7) - 0.5) / 255.0;
  outColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
