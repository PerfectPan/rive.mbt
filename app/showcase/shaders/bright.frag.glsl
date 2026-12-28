#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uScene;
uniform vec2 uTexel;
uniform float uThreshold;
void main() {
  vec3 c = texture(uScene, vUv + uTexel * vec2(-0.5, -0.5)).rgb;
  c += texture(uScene, vUv + uTexel * vec2(0.5, -0.5)).rgb;
  c += texture(uScene, vUv + uTexel * vec2(-0.5, 0.5)).rgb;
  c += texture(uScene, vUv + uTexel * vec2(0.5, 0.5)).rgb;
  c *= 0.25;
  float br = max(max(c.r, c.g), c.b);
  float soft = clamp((br - uThreshold + 0.18) / 0.36, 0.0, 1.0);
  float k = max(br - uThreshold, 0.0) * soft / max(br, 0.0001);
  outColor = vec4(c * k, 1.0);
}
