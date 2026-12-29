import { byId as $, tag } from "./elements.mjs";

export function highlight(left, right, output) {
  if (left.length !== right.length || left.length !== output.length) throw Error("两幅画面的尺寸不同");
  let changed = 0, max = 0;
  for (let i = 0; i < left.length; i += 4) {
    let delta = 0;
    for (let j = i; j < i + 4; j++) delta = Math.max(delta, Math.abs(left[j] - right[j]));
    max = Math.max(delta, max);
    if (delta > 8) {
      output[i] = 255; output[i + 1] = 82; output[i + 2] = 29;
      changed++;
    } else {
      const gray = Math.round(235 - left[i + 3] * (765 - left[i] - left[i + 1] - left[i + 2]) / 2400);
      output[i] = output[i + 1] = output[i + 2] = gray;
    }
    output[i + 3] = 255;
  }
  return { changed, max };
}

export function showPixels(views) {
  const [a, b] = views.map(v => v.figure.querySelector("canvas"));
  const { width, height } = a;
  const layer = tag("canvas", undefined, "mt-3 h-auto cursor-default");
  layer.width = width;
  layer.height = height;
  layer.setAttribute("aria-label", "当前帧像素差异");
  const ctx = layer.getContext("2d");
  const image = ctx.createImageData(width, height);
  const pixels = c => c.getContext("2d").getImageData(0, 0, width, height).data;
  const { changed, max } = highlight(pixels(a), pixels(b), image.data);
  ctx.putImageData(image, 0, 0);
  const text = width + " × " + height + "，最大通道差 " + max + "。橙色标出通道差超过 8 的 " +
    changed.toLocaleString("zh-CN") + " 个像素。";
  $("pixelMap").replaceChildren(tag("p", text), layer);
  $("pixelDialog").showModal();
}
