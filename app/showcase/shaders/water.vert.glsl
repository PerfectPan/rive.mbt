#version 300 es
precision highp float;

layout(location = 0) in vec3 aPosition;
uniform mat4 uViewProj;
uniform mat4 uReflVP;
uniform float uTime, uLevel, uWaveAmp, uWaveSpeed, uChoppiness;
uniform vec2 uWindDir;

out vec3 vWorld;
out vec4 vReflClip;

float waveHeight(vec2 p, float t) {
  vec2 w = normalize(uWindDir + vec2(1e-4));
  vec2 q = vec2(-w.y, w.x);
  float a = uWaveAmp * (0.85 + 0.25 * uChoppiness);
  float h = a * sin(dot(p, w) * 0.32 + t * 1.15);
  h += a * 0.52 * sin(dot(p, q) * 0.71 + t * 1.65 + 1.7);
  h += a * 0.26 * sin(dot(p, normalize(w + q)) * 1.43 + t * 2.25 + 0.4);
  return h;
}

void main() {
  vec3 p = aPosition;
  float t = uTime * uWaveSpeed;
  p.y = uLevel + waveHeight(p.xz, t);
  vWorld = p;
  vReflClip = uReflVP * vec4(p, 1.0);
  gl_Position = uViewProj * vec4(p, 1.0);
}
