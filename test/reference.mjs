import assert from "node:assert/strict";
import { createCanvas, GlobalFonts } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawFrame } from "../packages/host/canvas.mjs";
import { prepareFonts } from "../packages/host/text.mjs";
import { official, flushOfficialImages } from "./official-runtime.mjs";

export { official };

export function prepareTestFonts(movie, fontKeys) {
  return prepareFonts(movie, {
    registerFont(family, raw) {
      const key = GlobalFonts.register(Buffer.from(raw), family);
      if (!key) return false;
      fontKeys.push(key);
      return true;
    },
  });
}

export async function compare(bytes, {
  board = 0, clip = -1, machine = -1, bind = false, embeddedFonts = false, steps = [{ dt: 0 }],
} = {}) {
  const R = await official();
  const source = await R.load(bytes, undefined, false);
  assert.ok(source);
  const actual = new Movie(bytes);
  await actual.ready();
  await flushOfficialImages();
  assert.equal(actual.info.boards.length, source.artboardCount());
  actual.select(board, clip, machine);
  const art = source.artboardByIndex(board);
  const w = Math.round(art.bounds.maxX - art.bounds.minX),
    h = Math.round(art.bounds.maxY - art.bounds.minY);
  assert.equal(Math.round(actual.board.width), w);
  assert.equal(Math.round(actual.board.height), h);
  assert.equal(art.animationCount(), actual.board.timelines.length);
  // Rive instantiates a synthetic state machine for a completely static artboard.
  const generated = !art.animationCount() && !actual.board.machines.length;
  assert.equal(art.stateMachineCount(), generated ? 1 : actual.board.machines.length);
  const goal = createCanvas(w, h), canvas = createCanvas(w, h);
  const renderer = R.makeRenderer(goal);
  const state = machine >= 0 ? new R.StateMachineInstance(art.stateMachineByIndex(machine), art) : null;
  const anim = clip >= 0 ? new R.LinearAnimationInstance(art.animationByIndex(clip), art) : null;
  const metrics = [];
  const fontKeys = [];
  let vm, fonts;
  try {
    if (embeddedFonts) {
      fonts = prepareTestFonts(actual, fontKeys);
      await fonts.ready;
      assert.ok(fonts.families.size, "Missing embedded fonts");
      assert.equal(fonts.failed.size, 0, fonts.warnings.join(", "));
    }
    if (bind) {
      vm = source.defaultArtboardViewModel(art)?.defaultInstance();
      assert.ok(vm, "Missing default view model");
      (state ?? art).bindViewModelInstance(vm);
    }
    if (state) state.advanceAndApply(0);
    else art.advance(0);
    for (const { dt = 0, input, update, inspect } of steps) {
      if (update) update(vm, actual, state);
      if (input) {
        const [idx, v] = input;
        const action = state.input(idx);
        if (action.type === R.SMIInput.trigger) action.asTrigger().fire();
        else if (action.type === R.SMIInput.bool) action.asBool().value = Boolean(v);
        else action.asNumber().value = v;
        state.advanceAndApply(0);
        actual.input(idx, v);
      }
      if (state) state.advanceAndApply(dt);
      else {
        if (anim) {
          anim.advance(dt);
          anim.apply(1);
        }
        art.advance(dt);
      }
      renderer.clear();
      renderer.save();
      renderer.align(
        R.Fit.contain,
        R.Alignment.center,
        { minX: 0, minY: 0, maxX: w, maxY: h },
        art.bounds,
      );
      art.draw(renderer);
      renderer.restore();
      renderer.flush();
      R.resolveAnimationFrame();
      const picture = actual.picture(dt);
      drawFrame(canvas.getContext("2d"), actual.board, picture, fonts);
      const A = goal.getContext("2d").getImageData(0, 0, w, h).data;
      const B = canvas.getContext("2d").getImageData(0, 0, w, h).data;
      let sum = 0, far = 0, nonempty = 0;
      for (let j = 0; j < A.length; j += 4) {
        let max = 0;
        for (let c = j; c < j + 4; c++) {
          const d = Math.abs(A[c] - B[c]);
          sum += d;
          max = Math.max(max, d);
        }
        if (max > 8) far++;
        if (A[j + 3] !== 0) nonempty++;
      }
      assert.ok(nonempty > 0, "Empty reference frame");
      metrics.push({ mean: sum / A.length, fraction: far / (w * h) });
      inspect?.({ movie: actual, picture, canvas, fonts, pixels: B, referencePixels: A, art });
    }
    return metrics;
  } finally {
    fonts?.dispose();
    if (fontKeys.length) GlobalFonts.removeBatch(fontKeys);
    actual.dispose();
    state?.delete();
    vm?.delete();
    anim?.delete();
    renderer.delete();
    art.delete();
    source.delete();
  }
}
