import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare, official } from "../reference.mjs";

function assertFinitePicture(pic, nclips, label) {
  for (const c of pic.contributions) {
    assert.ok(Number.isFinite(c.weight), `${label}: non-finite weight`);
    assert.ok(Number.isFinite(c.frame), `${label}: non-finite frame`);
    assert.ok(c.clip >= 0 && c.clip < nclips, `${label}: invalid contribution clip ${c.clip}`);
  }
  for (const clip of pic.clips) {
    assert.ok(clip === -1 || (clip >= 0 && clip < nclips), `${label}: invalid active clip ${clip}`);
  }
  for (const d of pic.draws) {
    assert.ok(Number.isFinite(d.opacity), `${label}: non-finite opacity`);
    const t = d.transform;
    for (const v of [t.a, t.b, t.c, t.d, t.x, t.y]) {
      assert.ok(Number.isFinite(v), `${label}: non-finite transform`);
    }
  }
}

// Upstream compatibility assertions:
// 1. joel_v3.riv & rewards_demo.riv: BlendAnimation1D (75) with omitted 165 (empty animation)
export async function verify(load) {
  const R = await official();

  // 1) joel_v3.riv (7 boards, Character has 16 timelines)
  {
    const bytes = load("joel_v3.riv");
    const m = new Movie(bytes);
    await m.ready();
    assert.equal(m.info.boards.length, 7);
    const charIdx = m.info.boards.findIndex((b) => b.name === "Character");
    assert.ok(charIdx >= 0, "Character board missing");
    assert.equal(m.info.boards[charIdx].timelines.length, 16);

    const source = await R.load(bytes, undefined, false);
    try {
      assert.equal(m.info.boards.length, source.artboardCount());
      for (let i = 0; i < m.info.boards.length; i++) {
        const ref = source.artboardByIndex(i);
        assert.equal(m.info.boards[i].name, ref.name);
        assert.equal(m.info.boards[i].timelines.length, ref.animationCount());
        ref.delete();
      }
    } finally {
      source.delete();
    }

    // Drive Character's 7-layer state machine across aim values and steps without invalid clips or NaN.
    const charBoard = m.info.boards[charIdx];
    const smIdx = charBoard.machines.findIndex((sm) => !sm.unsupported);
    assert.ok(smIdx >= 0, "Character state machine should be playable");
    m.select(charIdx, -1, smIdx);
    for (const aim of [0, 50, 100]) {
      m.input(0, aim);
      const pic = m.picture(0.16);
      assertFinitePicture(pic, charBoard.timelines.length, `joel_v3.riv aim=${aim}`);
      assert.ok(pic.draws.length > 0);
    }
    m.dispose();

    // Clean warning-free sub-artboards match official pixels directly.
    for (const boardIdx of [4, 6]) {
      const res = await compare(bytes, { board: boardIdx, machine: 0, steps: [{}, { dt: 0.16 }] });
      for (const s of res) {
        assert.ok(s.mean < 0.12 && s.fraction < 0.003, JSON.stringify({ file: "joel_v3.riv", boardIdx, ...s }));
      }
    }
  }

  // 2) rewards_demo.riv (9 boards, Main has 1 timeline)
  {
    const bytes = load("rewards_demo.riv");
    const m = new Movie(bytes);
    await m.ready();
    assert.equal(m.info.boards.length, 9);
    const mainIdx = m.info.boards.findIndex((b) => b.name === "Main");
    assert.equal(mainIdx, 0);
    assert.equal(m.info.boards[mainIdx].timelines.length, 1);

    const source = await R.load(bytes, undefined, false);
    try {
      assert.equal(m.info.boards.length, source.artboardCount());
      for (let i = 0; i < m.info.boards.length; i++) {
        const ref = source.artboardByIndex(i);
        assert.equal(m.info.boards[i].name, ref.name);
        assert.equal(m.info.boards[i].timelines.length, ref.animationCount());
        ref.delete();
      }
    } finally {
      source.delete();
    }

    for (let i = 0; i < m.info.boards.length; i++) {
      const b = m.info.boards[i];
      const smIdx = b.machines.findIndex((sm) => !sm.unsupported);
      m.select(i, smIdx >= 0 ? -1 : 0, smIdx >= 0 ? smIdx : -1);
      const pic = m.picture(0.16);
      assertFinitePicture(pic, b.timelines.length, `rewards_demo.riv[${b.name}]`);
    }
    m.dispose();
  }
}
