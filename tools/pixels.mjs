// Compare RGBA bytes without reordering channels or assuming aligned views.
// Each differing pixel counts once across all four channels.
export function pixelDifference(left, right, width, height) {
  if (!Number.isInteger(width) || !Number.isInteger(height) || width <= 0 || height <= 0) {
    throw RangeError("Expected positive integer pixel dimensions");
  }
  const length = width * height * 4;
  if (left.length !== length || right.length !== length) {
    throw RangeError("RGBA buffers do not match the reported dimensions");
  }
  let changedPixels = 0, maxChannelDelta = 0;
  let minX = width, minY = height, maxX = -1, maxY = -1;
  for (let y = 0, offset = 0; y < height; y++) {
    for (let x = 0; x < width; x++, offset += 4) {
      const r = Math.abs(left[offset] - right[offset]);
      const g = Math.abs(left[offset + 1] - right[offset + 1]);
      const b = Math.abs(left[offset + 2] - right[offset + 2]);
      const a = Math.abs(left[offset + 3] - right[offset + 3]);
      const delta = Math.max(r, g, b, a);
      if (delta === 0) continue;
      changedPixels++;
      if (delta > maxChannelDelta) maxChannelDelta = delta;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  const bounds = changedPixels
    ? { x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1 }
    : null;
  return { changedPixels, maxChannelDelta, bounds };
}
