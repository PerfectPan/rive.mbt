#version 300 es
precision highp float;
in vec3 vColor;
out vec4 outColor;
void main() {
  vec2 d = gl_PointCoord - 0.5;
  float r = length(d) * 2.0;
  float halo = exp(-r * r * 4.5);
  float core = 1.0 - smoothstep(0.0, 0.42, r);
  float a = (halo * 0.8 + core * 1.6) * (1.0 - smoothstep(0.82, 1.0, r));
  outColor = vec4(vColor * a, 1.0);
}
