import { createCanvas } from "@napi-rs/canvas";
import { checkedBytes } from "../../packages/lab/guard.mjs";
import { inspectImageBytes } from "../../packages/host/images.mjs";
import { flushOfficialImages } from "../lab/node-canvas.mjs";

function checkSize(width, height) {
  if (!(width > 0 && height > 0 && width <= 4096 && height <= 4096 && width * height <= 4_194_304)) {
    throw RangeError("Canvas must fit 4096 per side and 4,194,304 pixels");
  }
}

// Why: disabling the CDN alone would let a missing resource look like a
// successful comparison of two partial frames.
function assetLoader(R) {
  let imagePixels = 0;
  return new R.CustomFileAssetLoader({
    loadContents(asset, data) {
      if ((asset.isImage || asset.isFont || asset.isAudio) && !data?.byteLength) {
        throw Error("Missing embedded resource: " + asset.name);
      }
      if (asset.isImage) {
        const image = inspectImageBytes(data);
        if (!image || image.error) throw Error("Invalid or unsupported image: " + asset.name);
        checkSize(image.width, image.height);
        imagePixels += image.width * image.height;
        if (imagePixels > 16_777_216) throw RangeError("Embedded image pixel budget exceeded");
      }
      return false;
    },
  });
}

// Why: SDKs predating view models can silently discard binding records.
// Inspect only metadata. A file without models still has comparable pixels.
async function checkLegacyModels(bytes) {
  let movie;
  try {
    const { Movie } = await import("../../packages/host/runtime.mjs");
    movie = new Movie(bytes, { images: async () => null });
    if (movie.info.view_models.length) return "File contains view models but this SDK cannot bind them";
  } catch (error) {
    return "Could not check for view models on this SDK: " + error.message;
  } finally {
    movie?.dispose();
  }
}

export async function render(R, bytes, { board, machine, steps }) {
  const input = checkedBytes(bytes);
  const loader = assetLoader(R);
  let file, art, state, vm, renderer;
  try {
    file = await R.load(input, loader, false);
    if (!file) throw Error("SDK rejected this file");
    await flushOfficialImages();
    if (board >= file.artboardCount()) throw RangeError("Unknown artboard " + board);
    art = file.artboardByIndex(board);
    const { minX, minY, maxX, maxY } = art.bounds;
    const width = Math.round(maxX - minX), height = Math.round(maxY - minY);
    checkSize(width, height);
    const index = machine === "auto" ? (art.stateMachineCount() ? 0 : null) : machine;
    let selected = null;
    if (index !== null) {
      if (index >= art.stateMachineCount()) throw RangeError("Unknown state machine " + index);
      const definition = art.stateMachineByIndex(index);
      selected = { index, name: definition.name };
      state = new R.StateMachineInstance(definition, art);
    }
    if (!file.defaultArtboardViewModel) {
      const unsupported = await checkLegacyModels(input);
      if (unsupported) return { unsupported };
    } else if (file.viewModelCount?.() !== 0) {
      const model = file.defaultArtboardViewModel(art);
      if (model && (!model.defaultInstance || !(state ?? art).bindViewModelInstance)) {
        return { unsupported: "This SDK cannot bind the default view model" };
      }
      vm = model?.defaultInstance();
      if (vm) (state ?? art).bindViewModelInstance(vm);
    }
    for (const dt of steps) {
      if (state) state.advanceAndApply(dt);
      else art.advance(dt);
    }
    const canvas = createCanvas(width, height);
    renderer = R.makeRenderer(canvas);
    renderer.clear();
    renderer.save();
    renderer.align(R.Fit.contain, R.Alignment.center, {
      minX: 0, minY: 0, maxX: width, maxY: height,
    }, art.bounds);
    art.draw(renderer);
    renderer.restore();
    renderer.flush();
    R.resolveAnimationFrame();
    const data = canvas.getContext("2d").getImageData(0, 0, width, height).data;
    return {
      scene: {
        board: { index: board, name: art.name },
        machine: selected,
        defaultModelBound: Boolean(vm), width, height, steps,
      },
      pixels: new Uint32Array(data.buffer, data.byteOffset, width * height),
    };
  } finally {
    state?.delete();
    vm?.delete();
    renderer?.delete();
    art?.delete();
    file?.delete();
    loader.delete();
  }
}
