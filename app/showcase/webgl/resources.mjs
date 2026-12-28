// Compiles the showcase GLSL programs and uploads manifest geometry once.
import { makeProgram, makeBuffer } from "./glutil.mjs";
import { buildFirInstances } from "./manifest.mjs";

import fullscreenVert from "../shaders/fullscreen.vert.glsl";
import skyFrag from "../shaders/sky.frag.glsl";
import meshVert from "../shaders/mesh.vert.glsl";
import meshFrag from "../shaders/mesh.frag.glsl";
import depthFrag from "../shaders/depth.frag.glsl";
import waterVert from "../shaders/water.vert.glsl";
import waterFrag from "../shaders/water.frag.glsl";
import brightFrag from "../shaders/bright.frag.glsl";
import blurFrag from "../shaders/blur.frag.glsl";
import compositeFrag from "../shaders/composite.frag.glsl";
import fireflyVert from "../shaders/firefly.vert.glsl";
import fireflyFrag from "../shaders/firefly.frag.glsl";

export function createResources(gl, manifest) {
  const programs = {
    sky: makeProgram(gl, fullscreenVert, skyFrag, "sky"),
    mesh: makeProgram(gl, meshVert, meshFrag, "mesh"),
    depth: makeProgram(gl, meshVert, depthFrag, "depth"),
    water: makeProgram(gl, waterVert, waterFrag, "water"),
    bright: makeProgram(gl, fullscreenVert, brightFrag, "bright"),
    blur: makeProgram(gl, fullscreenVert, blurFrag, "blur"),
    composite: makeProgram(gl, fullscreenVert, compositeFrag, "composite"),
    firefly: makeProgram(gl, fireflyVert, fireflyFrag, "firefly"),
  };
  const fullscreenVao = gl.createVertexArray();
  const identity = new Float32Array(20);
  identity[0] = identity[5] = identity[10] = identity[15] = 1;
  identity[19] = 1;
  const identityBuf = makeBuffer(gl, identity);
  const buffers = [identityBuf];
  const vaos = [fullscreenVao];

  function buildMesh(mesh, instanceBuffer = identityBuf, instanceCount = 1) {
    const vao = gl.createVertexArray();
    gl.bindVertexArray(vao);
    const posBuf = makeBuffer(gl, mesh.positions);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 0, 0);
    const nrmBuf = makeBuffer(gl, mesh.normals);
    gl.enableVertexAttribArray(1);
    gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 0, 0);
    buffers.push(posBuf, nrmBuf);
    gl.bindBuffer(gl.ARRAY_BUFFER, instanceBuffer);
    for (let c = 0; c < 4; c++) {
      gl.enableVertexAttribArray(2 + c);
      gl.vertexAttribPointer(2 + c, 4, gl.FLOAT, false, 80, c * 16);
      gl.vertexAttribDivisor(2 + c, 1);
    }
    gl.enableVertexAttribArray(6);
    gl.vertexAttribPointer(6, 4, gl.FLOAT, false, 80, 64);
    gl.vertexAttribDivisor(6, 1);
    let indexed = false;
    if (mesh.indices) {
      const ib = makeBuffer(gl, mesh.indices, gl.ELEMENT_ARRAY_BUFFER);
      buffers.push(ib);
      indexed = true;
    }
    gl.bindVertexArray(null);
    vaos.push(vao);
    return { mesh, vao, drawCount: indexed ? mesh.indices.length : mesh.positions.length / 3, indexed, instanceCount };
  }

  function buildWater(mesh) {
    const vao = gl.createVertexArray();
    gl.bindVertexArray(vao);
    const posBuf = makeBuffer(gl, mesh.positions);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 0, 0);
    buffers.push(posBuf);
    let indexed = false;
    if (mesh.indices) {
      const ib = makeBuffer(gl, mesh.indices, gl.ELEMENT_ARRAY_BUFFER);
      buffers.push(ib);
      indexed = true;
    }
    gl.bindVertexArray(null);
    vaos.push(vao);
    return { mesh, vao, drawCount: indexed ? mesh.indices.length : mesh.positions.length / 3, indexed };
  }

  const firData = buildFirInstances(manifest.firs);
  const firBuf = makeBuffer(gl, firData);
  buffers.push(firBuf);
  const bucket = {
    paper: [], boat: [], mist: [], water: [], cloud: [null, null], cloudDefault: null,
    fir: null, bird: null, sun: null,
  };
  for (const mesh of manifest.meshes) {
    if (mesh.kind === -1) {
      bucket.water.push(buildWater(mesh));
      continue;
    }
    let res;
    if (mesh.kind === 1) {
      res = buildMesh(mesh, firBuf, Math.max(0, manifest.firs.length));
      bucket.fir = res;
      continue;
    }
    res = buildMesh(mesh);
    if (mesh.id.startsWith("boat_")) bucket.boat.push({ res, part: mesh.id.slice(5) });
    else if (mesh.kind === 2) {
      if (!bucket.cloudDefault) bucket.cloudDefault = res;
      const variant = /(^|_)b$/.test(mesh.id) ? 1 : 0;
      bucket.cloud[variant] = res;
    } else if (mesh.kind === 6) bucket.bird = res;
    else if (mesh.kind === 4) bucket.sun = res;
    else if (mesh.kind === 5) bucket.mist.push(res);
    else bucket.paper.push(res);
  }

  const firefly = {
    vao: gl.createVertexArray(), vbo: gl.createBuffer(), capacity: 0,
  };
  gl.bindVertexArray(firefly.vao);
  gl.bindBuffer(gl.ARRAY_BUFFER, firefly.vbo);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 24, 0);
  gl.enableVertexAttribArray(1);
  gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 24, 12);
  gl.bindVertexArray(null);
  vaos.push(firefly.vao);
  buffers.push(firefly.vbo);

  function dispose() {
    for (const p of Object.values(programs)) gl.deleteProgram(p.program);
    for (const v of vaos) gl.deleteVertexArray(v);
    for (const b of buffers) gl.deleteBuffer(b);
  }
  return {
    programs, fullscreenVao, buckets: bucket, firefly, dispose,
  };
}
