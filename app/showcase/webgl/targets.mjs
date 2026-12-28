// Owns the offscreen scene, reflection, bloom and shadow render targets.
import { createTarget, deleteTarget, createShadowTarget } from "./glutil.mjs";

export function createTargets(gl, allowFloat) {
  let scene = null, reflection = null, bloomA = null, bloomB = null, shadow = null;

  function resize(width, height, quality, shadowEnabled) {
    const w = Math.max(1, Math.floor(width));
    const h = Math.max(1, Math.floor(height));
    const q = Math.max(0.35, Math.min(1, quality));
    const opt = { float: allowFloat, allowFloat };
    if (!scene || scene.width !== w || scene.height !== h) {
      deleteTarget(gl, scene);
      scene = createTarget(gl, w, h, opt);
    }
    const rScale = q >= 0.8 ? 0.55 : q >= 0.65 ? 0.45 : 0.36;
    const rw = Math.max(1, Math.round(w * rScale));
    const rh = Math.max(1, Math.round(h * rScale));
    if (!reflection || reflection.width !== rw || reflection.height !== rh) {
      deleteTarget(gl, reflection);
      reflection = createTarget(gl, rw, rh, opt);
    }
    const bScale = q >= 0.8 ? 0.5 : 0.4;
    const bw = Math.max(1, Math.round(w * bScale));
    const bh = Math.max(1, Math.round(h * bScale));
    if (!bloomA || bloomA.width !== bw || bloomA.height !== bh) {
      deleteTarget(gl, bloomA);
      deleteTarget(gl, bloomB);
      bloomA = createTarget(gl, bw, bh, { ...opt, depth: false });
      bloomB = createTarget(gl, bw, bh, { ...opt, depth: false });
    }
    const sSize = shadowEnabled ? (q >= 0.8 ? 1024 : q >= 0.65 ? 768 : 512) : 0;
    if (sSize === 0) {
      if (shadow) { gl.deleteFramebuffer(shadow.fbo); gl.deleteTexture(shadow.texture); shadow = null; }
    } else if (!shadow || shadow.width !== sSize) {
      if (shadow) { gl.deleteFramebuffer(shadow.fbo); gl.deleteTexture(shadow.texture); }
      shadow = createShadowTarget(gl, sSize);
    }
    return { shadowOk: !!shadow };
  }

  function dispose() {
    deleteTarget(gl, scene); deleteTarget(gl, reflection);
    deleteTarget(gl, bloomA); deleteTarget(gl, bloomB);
    if (shadow) { gl.deleteFramebuffer(shadow.fbo); gl.deleteTexture(shadow.texture); }
    scene = reflection = bloomA = bloomB = shadow = null;
  }

  return {
    resize, dispose,
    get scene() { return scene; },
    get reflection() { return reflection; },
    get bloomA() { return bloomA; },
    get bloomB() { return bloomB; },
    get shadow() { return shadow; },
  };
}
