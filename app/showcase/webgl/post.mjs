// Bloom extraction, separable blur and final composite pass.
export function drawPost(gl, resources, targets, values) {
  const { programs, fullscreenVao } = resources;
  const scene = targets.scene, a = targets.bloomA, b = targets.bloomB;
  gl.bindVertexArray(fullscreenVao);
  gl.disable(gl.DEPTH_TEST);
  gl.disable(gl.BLEND);
  gl.depthMask(false);
  gl.disable(gl.CULL_FACE);

  // Bright-pass downsample into bloomA.
  gl.bindFramebuffer(gl.FRAMEBUFFER, a.fbo);
  gl.viewport(0, 0, a.width, a.height);
  const pBright = programs.bright, bLoc = pBright.loc.bind(pBright);
  gl.useProgram(pBright.program);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, scene.texture);
  gl.uniform1i(bLoc("uScene"), 0);
  gl.uniform2f(bLoc("uTexel"), 1 / scene.width, 1 / scene.height);
  gl.uniform1f(bLoc("uThreshold"), values.bloomThreshold);
  gl.drawArrays(gl.TRIANGLES, 0, 3);

  // Horizontal blur.
  const pBlur = programs.blur, lLoc = pBlur.loc.bind(pBlur);
  gl.useProgram(pBlur.program);
  gl.bindFramebuffer(gl.FRAMEBUFFER, b.fbo);
  gl.viewport(0, 0, b.width, b.height);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, a.texture);
  gl.uniform1i(lLoc("uTex"), 0);
  gl.uniform2f(lLoc("uStep"), 1 / a.width, 0);
  gl.drawArrays(gl.TRIANGLES, 0, 3);

  // Vertical blur back into bloomA.
  gl.bindFramebuffer(gl.FRAMEBUFFER, a.fbo);
  gl.viewport(0, 0, a.width, a.height);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, b.texture);
  gl.uniform1i(lLoc("uTex"), 0);
  gl.uniform2f(lLoc("uStep"), 0, 1 / b.height);
  gl.drawArrays(gl.TRIANGLES, 0, 3);

  // Final look to the canvas.
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  gl.viewport(0, 0, values.width, values.height);
  const pComp = programs.composite, cLoc = pComp.loc.bind(pComp);
  gl.useProgram(pComp.program);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, scene.texture);
  gl.uniform1i(cLoc("uScene"), 0);
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_2D, a.texture);
  gl.uniform1i(cLoc("uBloom"), 1);
  gl.uniform1f(cLoc("uExposure"), values.effects.exposure);
  gl.uniform1f(cLoc("uBloomStrength"), values.effects.bloom);
  gl.uniform1f(cLoc("uSaturation"), values.effects.saturation);
  gl.uniform1f(cLoc("uVignette"), values.effects.vignette);
  gl.uniform1f(cLoc("uGrain"), values.effects.grain);
  gl.uniform1f(cLoc("uTime"), values.time);
  gl.uniform2f(cLoc("uResolution"), values.width, values.height);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_2D, null);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, null);
  gl.bindVertexArray(null);
}
