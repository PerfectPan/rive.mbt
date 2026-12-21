// Why: Rive normalizes alpha in float32, then rounds it to a byte before
// gradient interpolation and blending. Canvas globalAlpha is applied later.
export function rgba(argb, opacity) {
  const alpha = Math.fround((argb >>> 24) / 255);
  const scaled = Math.fround(alpha * Math.fround(opacity));
  const byte = Math.round(Math.fround(255 * Math.max(0, Math.min(1, scaled))));
  return "#" + (((argb << 8) | byte) >>> 0).toString(16).padStart(8, "0");
}
