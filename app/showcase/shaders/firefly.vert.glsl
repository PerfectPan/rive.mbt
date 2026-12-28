#version 300 es
precision highp float;
layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec3 aParams;
uniform mat4 uViewProj;
uniform vec3 uCamPos, uGlowColor;
uniform float uTime, uPixelScale;
out vec3 vColor;
void main() {
  vec4 wp = vec4(aPosition, 1.0);
  float dist = max(length(aPosition - uCamPos), 0.5);
  float flicker = 0.62 + 0.38 * sin(uTime * 1.9 + aParams.z * 6.2831);
  vColor = uGlowColor * aParams.y * flicker;
  gl_PointSize = clamp(aParams.x * 0.09 * uPixelScale / dist, 2.0, 22.0);
  gl_Position = uViewProj * wp;
}
