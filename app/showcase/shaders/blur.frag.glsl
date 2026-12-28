#version 300 es
precision highp float;
in vec2 vUv;
out vec4 outColor;
uniform sampler2D uTex;
uniform vec2 uStep;
void main() {
  vec3 c = texture(uTex, vUv).rgb * 0.2270270;
  c += texture(uTex, vUv + uStep * 1.3846154).rgb * 0.3162162;
  c += texture(uTex, vUv - uStep * 1.3846154).rgb * 0.3162162;
  c += texture(uTex, vUv + uStep * 3.2307692).rgb * 0.0702703;
  c += texture(uTex, vUv - uStep * 3.2307692).rgb * 0.0702703;
  outColor = vec4(c, 1.0);
}
