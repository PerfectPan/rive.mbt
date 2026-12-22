import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { contourWindings, validPixels } from "../rig-helpers.mjs";
import { findByName, parseArtboard0, patchProps } from "./components.mjs";

function onlyMaskOf(pic, id, label) {
  const draw = pic.draws.find((d) => d.id === id);
  assert.ok(draw, `${label}: missing draw ${id}`);
  assert.equal(draw.masks.length, 1, `${label}: expected 1 mask`);
  return draw.masks[0];
}

export async function verify(load) {
  // 1. clip_test.cpp — clip_clockwise_holes.riv
  {
    const bytes = load("clip_clockwise_holes.riv");
    const { components } = parseArtboard0(bytes);
    const clippedCw = findByName(components, "clipped_cw");
    const clippedEvenOdd = findByName(components, "clipped_evenodd");
    const clippedMirrored = findByName(components, "clipped_mirrored");
    const cwHole = findByName(components, "cw_hole");

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "clip_clockwise_holes warnings");
    m.select();
    const pic = m.picture(0, true);

    const cwMask = onlyMaskOf(pic, clippedCw.id, "clipped_cw");
    assert.equal(cwMask.evenodd, false, "clipped_cw not evenodd");
    assert.deepEqual(contourWindings(cwMask.paths), [1, 1, -1, -1], "clipped_cw windings");

    const eoMask = onlyMaskOf(pic, clippedEvenOdd.id, "clipped_evenodd");
    assert.equal(eoMask.evenodd, true, "clipped_evenodd is evenodd");
    assert.deepEqual(contourWindings(eoMask.paths), [1, -1, 1, -1], "clipped_evenodd windings");

    const mirrorMask = onlyMaskOf(pic, clippedMirrored.id, "clipped_mirrored");
    assert.equal(mirrorMask.evenodd, false, "clipped_mirrored not evenodd");
    assert.deepEqual(contourWindings(mirrorMask.paths), [1, -1], "clipped_mirrored windings");
    validPixels(await compare(bytes, { steps: [{}] }));

    // Stop marking cw_hole as a hole (isHole = false): third contour flips from -1 to +1.
    const unholed = patchProps(bytes, [{ obj: cwHole, key: 770, value: false }], (flag) => [flag ? 1 : 0]);
    const m2 = new Movie(unholed);
    assert.deepEqual(m2.info.boards[0].warnings, [], "clip_clockwise_holes unholed warnings");
    m2.select();
    const pic2 = m2.picture(0, true);
    const cwMask2 = onlyMaskOf(pic2, clippedCw.id, "clipped_cw after isHole=false");
    assert.deepEqual(contourWindings(cwMask2.paths), [1, 1, 1, -1], "clipped_cw unholed windings");
    validPixels(await compare(unholed, { steps: [{}] }));
  }

  // 2. follow_path_constraint.riv (declares fillRule == 2 clockwise)
  {
    const bytes = load("follow_path_constraint.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_constraint warnings");
    const steps = [0, 0.047, 0.106, 0.16, 0.314, 0.12, 0.16, 0.273].map((dt) => ({ dt }));
    validPixels(await compare(bytes, { machine: 0, steps }));
  }
}
