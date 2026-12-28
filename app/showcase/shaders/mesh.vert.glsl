#version 300 es
precision highp float;
precision highp int;

layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec4 aInst0;
layout(location = 3) in vec4 aInst1;
layout(location = 4) in vec4 aInst2;
layout(location = 5) in vec4 aInst3;
layout(location = 6) in vec4 aInstParams;

uniform mat4 uModel;
uniform mat4 uViewProj;
uniform int uKind;
uniform float uTime;
uniform float uSailScale;
uniform float uFlagWave;
uniform float uFlap;

out vec3 vWorld;
out vec3 vNormal;
out vec3 vLocal;
out float vShade;

void main() {
  vec3 p = aPosition;
  p.z *= uSailScale;
  if (uFlagWave > 0.5) {
    p.z += 0.055 * sin(uTime * 5.5 + p.x * 7.0);
  }
  if (uKind == 1) {
    float lift = clamp((p.y - 0.2) / 0.8, 0.0, 1.0);
    float h = length(aInst1.xyz);
    p.x += sin(uTime * 0.8 + aInstParams.y + p.y * 1.2) * 0.025 * h * lift;
  } else if (uKind == 6) {
    p.y += abs(p.x) * sin(uFlap) * 0.55;
  }
  mat4 inst = mat4(aInst0, aInst1, aInst2, aInst3);
  mat4 model = uModel * inst;
  vec4 wp = model * vec4(p, 1.0);
  vWorld = wp.xyz;
  vec3 c0 = model[0].xyz, c1 = model[1].xyz, c2 = model[2].xyz;
  vNormal = cross(c1, c2) * aNormal.x + cross(c2, c0) * aNormal.y + cross(c0, c1) * aNormal.z;
  vLocal = aPosition;
  vShade = aInstParams.x;
  gl_Position = uViewProj * wp;
}
