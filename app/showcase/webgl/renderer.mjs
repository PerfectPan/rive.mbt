// Render orchestration: shadow, planar reflection, main lit pass, water, glows, post.
import { mat4, cameraFrame, normalize } from "./math.mjs";
import { createResources } from "./resources.mjs";
import { createTargets } from "./targets.mjs";
import { drawPost } from "./post.mjs";

const u1 = (gl, p, n, v) => { const l = p.loc(n); if (l) gl.uniform1f(l, v); };
const ui = (gl, p, n, v) => { const l = p.loc(n); if (l) gl.uniform1i(l, v); };
const u2 = (gl, p, n, x, y) => { const l = p.loc(n); if (l) gl.uniform2f(l, x, y); };
const u3 = (gl, p, n, v) => { const l = p.loc(n); if (l) gl.uniform3f(l, v[0], v[1], v[2]); };
const uM4 = (gl, p, n, m) => { const l = p.loc(n); if (l) gl.uniformMatrix4fv(l, false, m); };
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const mul3 = (a, s) => [a[0] * s, a[1] * s, a[2] * s];

export function createRenderer(gl, manifest) {
  const allowFloat = !!gl.getExtension("EXT_color_buffer_float") ||
    !!gl.getExtension("EXT_color_buffer_half_float");
  const resources = createResources(gl, manifest);
  const targets = createTargets(gl, allowFloat);
  let width = 1, height = 1, quality = 1;

  function setSize(w, h, q) {
    width = Math.max(1, Math.floor(w)); height = Math.max(1, Math.floor(h));
    quality = Math.max(0.35, Math.min(1, q));
    return targets.resize(width, height, quality, quality >= 0.6);
  }

  function bindMesh(gl, prog, res, model, opts) {
    const m = res.mesh;
    gl.bindVertexArray(res.vao);
    uM4(gl, prog, "uModel", model);
    u1(gl, prog, "uSailScale", opts.sailScale ?? 1);
    u1(gl, prog, "uFlagWave", opts.flagWave ?? 0);
    u1(gl, prog, "uFlap", opts.flap ?? 0);
    u3(gl, prog, "uBaseColor", opts.baseColor);
    u3(gl, prog, "uEmissiveColor", opts.emissive || [1, 1, 1]);
    u1(gl, prog, "uOpacity", opts.opacity ?? m.opacity);
    u2(gl, prog, "uYRange", m.yRange[0], m.yRange[1]);
    ui(gl, prog, "uKind", opts.kind ?? m.kind);
    if (res.instanceCount > 1) {
      if (res.indexed) gl.drawElementsInstanced(gl.TRIANGLES, res.drawCount, gl.UNSIGNED_INT, 0, res.instanceCount);
      else gl.drawArraysInstanced(gl.TRIANGLES, 0, res.drawCount, res.instanceCount);
    } else if (res.indexed) gl.drawElements(gl.TRIANGLES, res.drawCount, gl.UNSIGNED_INT, 0);
    else gl.drawArrays(gl.TRIANGLES, 0, res.drawCount);
  }

  function setMeshCommon(gl, prog, vp, eye, frame, fogScale, clip, clipY, shadow, lightVP) {
    const p = frame.palette, li = frame.light;
    gl.useProgram(prog.program);
    uM4(gl, prog, "uViewProj", vp);
    u3(gl, prog, "uCamPos", eye);
    u3(gl, prog, "uLightDir", li.keyDir);
    u3(gl, prog, "uKeyColor", li.keyColor);
    u1(gl, prog, "uKeyIntensity", li.keyIntensity);
    u3(gl, prog, "uAmbient", li.ambient);
    u3(gl, prog, "uFogColor", li.fogColor);
    u1(gl, prog, "uFogDensity", li.fogDensity);
    u1(gl, prog, "uFogScale", fogScale);
    ui(gl, prog, "uClip", clip ? 1 : 0);
    u1(gl, prog, "uClipY", clipY);
    u3(gl, prog, "uFirNear", p.treeNear);
    u3(gl, prog, "uFirMid", p.treeMid);
    u3(gl, prog, "uFirFar", p.treeFar);
    u3(gl, prog, "uShadeColor", p.cloudShade);
    u1(gl, prog, "uTime", frame.water.time);
    u1(gl, prog, "uMistDensity", frame.mist.density);
    ui(gl, prog, "uShadowEnabled", shadow ? 1 : 0);
    uM4(gl, prog, "uLightVP", lightVP);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, shadow ? shadow.texture : null);
    ui(gl, prog, "uShadowMap", 0);
    u2(gl, prog, "uShadowTexel", shadow ? 1 / shadow.width : 0, shadow ? 1 / shadow.height : 0);
  }

  function emitMesh(gl, prog, frame, res, model, opts = {}) {
    const m = res.mesh, p = frame.palette;
    const kind = opts.kind ?? m.kind;
    const base = opts.baseColor || p[m.slot];
    if (!base) throw new Error(`showcase frame is missing palette color '${m.slot}'`);
    const o = { ...opts, kind, baseColor: base };
    if (kind === 3) o.emissive = mul3(base, m.emissive);
    bindMesh(gl, prog, res, model, o);
  }

  function drawSky(gl, prog, frame, cam, sunCore, cloudOpacity) {
    const p = frame.palette, s = frame.sun;
    gl.useProgram(prog.program);
    gl.disable(gl.DEPTH_TEST); gl.depthMask(false); gl.disable(gl.BLEND);
    gl.bindVertexArray(resources.fullscreenVao);
    const sunDist = Math.hypot(s.x - cam.eye[0], s.y - cam.eye[1], s.z - cam.eye[2]) || 30;
    const sunDir = normalize([s.x - cam.eye[0], s.y - cam.eye[1], s.z - cam.eye[2]]);
    u3(gl, prog, "uCamPos", cam.eye);
    u3(gl, prog, "uCamF", cam.f); u3(gl, prog, "uCamS", cam.s); u3(gl, prog, "uCamU", cam.u);
    u1(gl, prog, "uTanH", cam.tanH); u1(gl, prog, "uTanV", cam.tanV);
    u1(gl, prog, "uTime", frame.water.time);
    u3(gl, prog, "uSkyTop", p.skyTop); u3(gl, prog, "uSkyMid", p.skyMid);
    u3(gl, prog, "uSkyHorizon", p.skyHorizon); u3(gl, prog, "uHorizonGlow", p.horizonGlow);
    u3(gl, prog, "uSunDir", sunDir);
    u3(gl, prog, "uSunColor", s.color); u3(gl, prog, "uSunHalo", s.haloColor);
    u1(gl, prog, "uSunAngular", Math.min(0.85, s.radius / sunDist));
    u1(gl, prog, "uSunIntensity", s.intensity);
    u1(gl, prog, "uSunCore", sunCore ? 1 : 0);
    u3(gl, prog, "uStarColor", p.star);
    u1(gl, prog, "uStarIntensity", frame.stars.intensity);
    u3(gl, prog, "uCloudColor", p.cloud); u3(gl, prog, "uCloudShade", p.cloudShade);
    u3(gl, prog, "uFogColor", p.fog);
    u1(gl, prog, "uCloudOpacity", cloudOpacity);
    u1(gl, prog, "uCloudTime", frame.water.time);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.bindVertexArray(null);
  }

  function drawWater(gl, prog, frame, cam, reflVP) {
    const w = frame.water, li = frame.light, s = frame.sun;
    gl.useProgram(prog.program);
    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true);
    gl.disable(gl.BLEND); gl.disable(gl.CULL_FACE);
    uM4(gl, prog, "uViewProj", cam.viewProj);
    uM4(gl, prog, "uReflVP", reflVP);
    u1(gl, prog, "uTime", w.time); u1(gl, prog, "uLevel", w.level);
    u1(gl, prog, "uWaveAmp", w.waveAmp); u1(gl, prog, "uWaveSpeed", w.waveSpeed);
    u1(gl, prog, "uChoppiness", w.choppiness);
    u2(gl, prog, "uWindDir", w.windDir[0], w.windDir[1]);
    u3(gl, prog, "uCamPos", cam.eye);
    u3(gl, prog, "uLightDir", li.keyDir);
    u3(gl, prog, "uKeyColor", li.keyColor); u1(gl, prog, "uKeyIntensity", li.keyIntensity);
    u3(gl, prog, "uAmbient", li.ambient);
    u3(gl, prog, "uFogColor", li.fogColor); u1(gl, prog, "uFogDensity", li.fogDensity);
    u3(gl, prog, "uDeep", w.deep); u3(gl, prog, "uShallow", w.shallow);
    u3(gl, prog, "uGlitter", w.glitter);
    u3(gl, prog, "uSunColor", s.color); u1(gl, prog, "uSunIntensity", s.intensity);
    u3(gl, prog, "uSunPos", [s.x, s.y, s.z]);
    u1(gl, prog, "uReflection", w.reflection);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, targets.reflection.texture);
    ui(gl, prog, "uReflectionTex", 0);
    for (const res of resources.buckets.water) {
      gl.bindVertexArray(res.vao);
      if (res.indexed) gl.drawElements(gl.TRIANGLES, res.drawCount, gl.UNSIGNED_INT, 0);
      else gl.drawArrays(gl.TRIANGLES, 0, res.drawCount);
    }
    gl.bindVertexArray(null);
  }

  function drawShadowPass(gl, frame, lightVP) {
    const shadow = targets.shadow;
    if (!shadow || quality < 0.6) return false;
    const prog = resources.programs.depth;
    const b = resources.buckets;
    gl.useProgram(prog.program);
    gl.bindFramebuffer(gl.FRAMEBUFFER, shadow.fbo);
    gl.viewport(0, 0, shadow.width, shadow.height);
    gl.colorMask(false, false, false, false);
    gl.depthMask(true); gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL);
    gl.disable(gl.BLEND); gl.disable(gl.CULL_FACE);
    gl.clearDepth(1); gl.clear(gl.DEPTH_BUFFER_BIT);
    uM4(gl, prog, "uViewProj", lightVP);
    const id = mat4.identity();
    const boat = frame.boat;
    const boatM = mat4.compose(
      mat4.translate(boat.x, boat.y, boat.z), mat4.rotateY(boat.yaw),
      mat4.rotateZ(boat.pitch), mat4.rotateX(boat.roll),
    );
    const drawOne = (res, model, kind, sailScale = 1, flag = 0, flap = 0) => {
      uM4(gl, prog, "uModel", model);
      ui(gl, prog, "uKind", kind); u1(gl, prog, "uTime", frame.water.time);
      u1(gl, prog, "uSailScale", sailScale); u1(gl, prog, "uFlagWave", flag);
      u1(gl, prog, "uFlap", flap);
      gl.bindVertexArray(res.vao);
      if (res.instanceCount > 1) {
        if (res.indexed) gl.drawElementsInstanced(gl.TRIANGLES, res.drawCount, gl.UNSIGNED_INT, 0, res.instanceCount);
        else gl.drawArraysInstanced(gl.TRIANGLES, 0, res.drawCount, res.instanceCount);
      } else if (res.indexed) gl.drawElements(gl.TRIANGLES, res.drawCount, gl.UNSIGNED_INT, 0);
      else gl.drawArrays(gl.TRIANGLES, 0, res.drawCount);
    };
    for (const res of b.paper) drawOne(res, id, res.mesh.kind);
    for (const boatRes of b.boat) {
      if (boatRes.res.mesh.kind === 3 || boatRes.res.mesh.kind === 4) continue;
      const sail = (boatRes.part === "sail_main" || boatRes.part === "sail_small") ? boat.sail : 1;
      drawOne(boatRes.res, boatM, boatRes.res.mesh.kind, sail, boatRes.part === "flag" ? 1 : 0);
    }
    if (b.fir && b.fir.instanceCount > 0) drawOne(b.fir, id, 1);
    if (b.bird) {
      for (const bird of frame.birds) {
        const m = mat4.compose(mat4.translate(bird.x, bird.y, bird.z), mat4.rotateY(bird.yaw), mat4.scale(bird.scale));
        drawOne(b.bird, m, 6, 1, 0, bird.flap);
      }
    }
    gl.colorMask(true, true, true, true);
    gl.bindVertexArray(null);
    return true;
  }

  function viewCamera(frame, aspect) {
    const rc = frame.camera;
    const camera = {
      eye: rc.eye.slice(), target: rc.target.slice(), up: rc.up,
      fovDeg: rc.fovDeg, near: rc.near, far: rc.far,
    };
    if (aspect >= 1.15) return camera;
    const ex = camera.eye[0], ez = camera.eye[2];
    const dx = camera.target[0] - ex, dz = camera.target[2] - ez;
    const viewYaw = Math.atan2(dx, -dz);
    const boatYaw = Math.atan2(frame.boat.x - ex, -(frame.boat.z - ez));
    const sunYaw = Math.atan2(frame.sun.x - ex, -(frame.sun.z - ez));
    const shift = Math.max(-0.16, Math.min(0.16, ((boatYaw + sunYaw) * 0.5 - viewYaw) * 0.65));
    if (Math.abs(shift) > 1e-4) {
      const h = Math.hypot(dx, dz), yaw = viewYaw + shift;
      camera.target = [ex + Math.sin(yaw) * h, camera.target[1], ez - Math.cos(yaw) * h];
    }
    const dolly = 0.12;
    for (let i = 0; i < 3; i++) {
      camera.eye[i] += (camera.target[i] - camera.eye[i]) * dolly;
    }
    return camera;
  }

  function draw(parsed) {
    const frame = parsed;
    const scene = targets.scene, refl = targets.reflection;
    const aspect = width / height;
    const view = viewCamera(frame, aspect);
    const cam = cameraFrame(view, aspect);
    const L = frame.water.level;
    const reflCam = cameraFrame({
      ...view,
      eye: [view.eye[0], 2 * L - view.eye[1], view.eye[2]],
      target: [view.target[0], 2 * L - view.target[1], view.target[2]],
      up: [view.up[0], -view.up[1], view.up[2]],
    }, aspect);
    const li = frame.light, keyDir = li.keyDir;
    const r = manifest.radius * 1.3;
    const center = manifest.center;
    const dist = r * 2.4;
    const lightEye = add(center, mul3(keyDir, dist));
    const lightUp = Math.abs(keyDir[1]) > 0.92 ? [0, 0, 1] : [0, 1, 0];
    const lightVP = mat4.multiply(
      mat4.ortho(-r, r, -r, r, Math.max(0.1, dist - r * 1.6), dist + r * 2),
      mat4.lookAt(lightEye, center, lightUp),
    );
    const cloudOpacity = frame.clouds.length
      ? Math.min(0.85, frame.clouds.reduce((s, c) => s + c.opacity, 0) / frame.clouds.length * 0.9)
      : 0;
    const shadowOn = drawShadowPass(gl, frame, lightVP);
    const shadow = shadowOn ? targets.shadow : null;

    // --- Planar reflection pass ---
    gl.bindFramebuffer(gl.FRAMEBUFFER, refl.fbo);
    gl.viewport(0, 0, refl.width, refl.height);
    gl.clearColor(0, 0, 0, 1);
    gl.depthMask(true); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    drawSky(gl, resources.programs.sky, frame, reflCam, true, cloudOpacity);
    const meshProg = resources.programs.mesh;
    setMeshCommon(gl, meshProg, reflCam.viewProj, reflCam.eye, frame, 1.25, true, L - 0.02, shadow, lightVP);
    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true); gl.disable(gl.BLEND);
    const b = resources.buckets, id = mat4.identity();
    const boat = frame.boat;
    const boatM = mat4.compose(
      mat4.translate(boat.x, boat.y, boat.z), mat4.rotateY(boat.yaw),
      mat4.rotateZ(boat.pitch), mat4.rotateX(boat.roll),
    );
    for (const res of b.paper) emitMesh(gl, meshProg, frame, res, id);
    for (const br of b.boat) {
      if (br.res.mesh.kind === 4) continue;
      emitMesh(gl, meshProg, frame, br.res, boatM, {
        sailScale: (br.part === "sail_main" || br.part === "sail_small") ? boat.sail : 1,
        flagWave: br.part === "flag" ? 1 : 0,
      });
    }
    if (b.fir && b.fir.instanceCount > 0) emitMesh(gl, meshProg, frame, b.fir, id, { kind: 1 });
    if (b.bird) {
      for (const bird of frame.birds) {
        const m = mat4.compose(mat4.translate(bird.x, bird.y, bird.z), mat4.rotateY(bird.yaw), mat4.scale(bird.scale));
        emitMesh(gl, meshProg, frame, b.bird, m, { kind: 6, flap: bird.flap });
      }
    }

    // --- Main lit pass ---
    gl.bindFramebuffer(gl.FRAMEBUFFER, scene.fbo);
    gl.viewport(0, 0, scene.width, scene.height);
    gl.clearColor(0, 0, 0, 1);
    gl.depthMask(true); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    drawSky(gl, resources.programs.sky, frame, cam, false, cloudOpacity);
    setMeshCommon(gl, meshProg, cam.viewProj, cam.eye, frame, 1, false, 0, shadow, lightVP);
    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true); gl.disable(gl.BLEND);
    for (const res of b.paper) emitMesh(gl, meshProg, frame, res, id);
    for (const br of b.boat) {
      emitMesh(gl, meshProg, frame, br.res, boatM, {
        sailScale: (br.part === "sail_main" || br.part === "sail_small") ? boat.sail : 1,
        flagWave: br.part === "flag" ? 1 : 0,
      });
    }
    if (b.fir && b.fir.instanceCount > 0) emitMesh(gl, meshProg, frame, b.fir, id, { kind: 1 });
    if (b.bird) {
      for (const bird of frame.birds) {
        const m = mat4.compose(mat4.translate(bird.x, bird.y, bird.z), mat4.rotateY(bird.yaw), mat4.scale(bird.scale));
        emitMesh(gl, meshProg, frame, b.bird, m, { kind: 6, flap: bird.flap });
      }
    }
    if (b.sun) {
      const sm = mat4.compose(mat4.translate(frame.sun.x, frame.sun.y, frame.sun.z), mat4.scale(frame.sun.radius));
      emitMesh(gl, meshProg, frame, b.sun, sm, {
        kind: 4, emissive: mul3(frame.sun.color, frame.sun.intensity),
      });
    }

    drawWater(gl, resources.programs.water, frame, cam, reflCam.viewProj);

    // --- Translucent clouds and mist ---
    setMeshCommon(gl, meshProg, cam.viewProj, cam.eye, frame, 1, false, 0, shadow, lightVP);
    gl.useProgram(meshProg.program);
    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(false);
    gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    for (const c of frame.clouds) {
      const res = b.cloud[c.variant] || b.cloud[1 - c.variant] || b.cloudDefault;
      if (!res) continue;
      const m = mat4.compose(
        mat4.translate(c.x, c.y, c.z), mat4.rotateY(c.rot),
        mat4.scale(c.scaleX, c.scaleY, c.scaleX),
      );
      emitMesh(gl, meshProg, frame, res, m, {
        kind: 2, opacity: c.opacity * res.mesh.opacity, baseColor: frame.palette.cloud,
      });
    }
    for (const res of b.mist) {
      emitMesh(gl, meshProg, frame, res, id, { kind: 5, baseColor: frame.mist.color });
    }
    gl.depthMask(true); gl.disable(gl.BLEND);

    // --- Fireflies ---
    drawFireflies(gl, frame, cam);
    drawPost(gl, resources, targets, {
      width, height, effects: frame.effects, time: frame.water.time, bloomThreshold: 0.72,
    });
  }

  function drawFireflies(gl, frame, cam) {
    const list = frame.fireflies, boat = frame.boat;
    const hasLantern = Array.isArray(boat.lantern) && boat.lanternIntensity > 0.01;
    if (!list.length && !hasLantern) return;
    const ff = resources.firefly, prog = resources.programs.firefly;
    gl.useProgram(prog.program);
    uM4(gl, prog, "uViewProj", cam.viewProj);
    u3(gl, prog, "uCamPos", cam.eye);
    u1(gl, prog, "uTime", frame.water.time);
    u1(gl, prog, "uPixelScale", height * 0.5 / Math.max(cam.tanV, 0.05));
    gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(false);
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
    gl.bindBuffer(gl.ARRAY_BUFFER, ff.vbo);
    if (list.length) {
      const data = new Float32Array(list.length * 6);
      for (let i = 0; i < list.length; i++) {
        const f = list[i], o = i * 6;
        data[o] = f.x; data[o + 1] = f.y; data[o + 2] = f.z;
        data[o + 3] = f.size; data[o + 4] = f.intensity; data[o + 5] = f.phase;
      }
      gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW);
      u3(gl, prog, "uGlowColor", frame.palette.glow);
      gl.bindVertexArray(ff.vao);
      gl.drawArrays(gl.POINTS, 0, list.length);
    }
    if (hasLantern) {
      const data = new Float32Array([
        boat.lantern[0], boat.lantern[1], boat.lantern[2],
        1.7, boat.lanternIntensity * 0.55, 0.0,
      ]);
      gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW);
      u3(gl, prog, "uGlowColor", boat.lanternColor);
      gl.bindVertexArray(ff.vao);
      gl.drawArrays(gl.POINTS, 0, 1);
    }
    gl.bindVertexArray(null);
    gl.disable(gl.BLEND); gl.depthMask(true);
  }

  function dispose() {
    targets.dispose();
    resources.dispose();
  }
  return { setSize, draw, dispose };
}
