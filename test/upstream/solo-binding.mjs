// Mirrors verifiable assertions for VM + Solo + Layout interoperability:
// - solo_test.cpp: "Solo lays out a nested artboard it activates after load"
//   (solo_nested_layout_switch.riv)
// - solo_test.cpp: "Data bound solos with enums work in both directions"
//   (databind_solo_to_enum.riv)
// - solo_test.cpp: "Data bind by index skipping non hierarchical children"
//   (solo_index_test.riv)
// - data_bind_solo.riv: string/number <-> Solo in both directions
import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";

const approx = (a, b, eps = 1e-2) =>
  assert.ok(Math.abs(a - b) <= eps, `expected ${a} ≈ ${b} (±${eps})`);

function boardIndex(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return idx;
}

function findLayout(pic, name) {
  return pic.layouts.filter((b) => b.name === name);
}

export async function verify(load) {
  // 1. solo_nested_layout_switch.riv:
  // Main has 400x300 Host -> Solo -> NestedArtboardLayout A (200x100) & B (200x100).
  // Switching Pages.index 0 -> 1 -> 0 must render only the active page (1 draw, no overlap),
  // and the active page's Pane must fill 400x300 (never stay at 200x100).
  {
    const bytes = load("solo_nested_layout_switch.riv");
    const m = new Movie(bytes);
    const mainIdx = boardIndex(m, "Main");
    assert.deepEqual(m.info.boards[mainIdx].warnings, []);
    m.select(mainIdx, -1, 0);

    const checkPage = (pic, label) => {
      assert.equal(
        pic.draws.length,
        1,
        `${label}: expected exactly 1 visible draw, got ${pic.draws.length}`,
      );
      const hosts = findLayout(pic, "Host");
      assert.equal(hosts.length, 1, `${label}: expected Host layout`);
      approx(hosts[0].width, 400);
      approx(hosts[0].height, 300);
      const panes = findLayout(pic, "Pane");
      assert.equal(panes.length, 1, `${label}: expected exactly 1 active Pane layout`);
      approx(panes[0].width, 400);
      approx(panes[0].height, 300);
      return pic.draws[0].paints[0]?.stops[0]?.argb >>> 0;
    };

    const pA0 = m.picture(0);
    const colorA = checkPage(pA0, "A initial (index=0)");

    // Switch to B (index = 1)
    m.vmSetNumber("index", 1);
    const pB = m.picture(0.016);
    const colorB = checkPage(pB, "B after switch (index=1)");
    assert.notEqual(colorB, colorA, "switching Solo index 0 -> 1 must display distinct page B");

    // Out-of-range indices are safe no-ops (keep B visible, never collapse all)
    m.vmSetNumber("index", 99);
    const pOobHigh = m.picture(0.016);
    assert.equal(checkPage(pOobHigh, "OOB high (index=99)"), colorB);
    m.vmSetNumber("index", -3);
    const pOobNeg = m.picture(0.016);
    assert.equal(checkPage(pOobNeg, "OOB negative (index=-3)"), colorB);

    // Switch back to A (index = 0)
    m.vmSetNumber("index", 0);
    const pA1 = m.picture(0.016);
    assert.equal(checkPage(pA1, "A after switch back (index=0)"), colorA);

    const switchPage = (index) => ({
      dt: 0.016,
      update(vm, movie) {
        vm.number("index").value = index;
        movie.vmSetNumber("index", index);
      },
    });
    const pages = await compare(bytes, {
      board: mainIdx, machine: 0, bind: true, steps: [{}, switchPage(1), switchPage(0)],
    });
    for (const sample of pages) {
      assert.ok(sample.mean < 0.12 && sample.fraction < 0.003, JSON.stringify(sample));
    }
  }

  // 2. databind_solo_to_enum.riv:
  // Enum <-> Solo in both directions:
  // - Solo -> enum (ToSource) syncs active child "ff" (index 5) into enuToSource
  //   (never raw component ID 20).
  // - Clicking (425, 70) updates enu from 0 ("aa") -> 2 ("cc"), switching the
  //   enum-bound Solo visually.
  {
    const bytes = load("databind_solo_to_enum.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    m.picture(0);
    assert.equal(m.vmGet("enuToSource").enum_index, 5);
    assert.equal(m.vmGet("enuToSource").enum_value, "ff");
    assert.equal(m.vmGet("enu").enum_index, 0);
    assert.equal(m.vmGet("enu").enum_value, "aa");

    const beforeDraws = m.picture().draws;
    assert.ok(beforeDraws.length > 0);

    m.pointerDown(425, 70);
    m.pointerUp(425, 70);
    const afterClick = m.picture(0.016);
    assert.equal(m.vmGet("enuToSource").enum_index, 5);
    assert.equal(m.vmGet("enu").enum_index, 2);
    assert.equal(m.vmGet("enu").enum_value, "cc");
    assert.notDeepEqual(afterClick.draws, beforeDraws);

    // Direct Enum -> Solo update switches visible child back
    m.vmSetEnum("enu", 0);
    const backDraws = m.picture(0.016).draws;
    assert.deepEqual(backDraws, beforeDraws);
  }

  // 3. solo_index_test.riv:
  // Indices 0..2 select 3 distinct Solo options while skipping FocusData (653),
  // SemanticData (668), and Constraint children; indices 3 and -1 are safe no-ops.
  {
    const bytes = load("solo_index_test.riv");
    const m = new Movie(bytes);
    m.select(0, -1, 0);
    const sig = (p) =>
      JSON.stringify(p.draws.map((d) => [d.id, d.transform.x, d.transform.y, d.paints[0]?.stops[0]?.argb]));
    const seen = [];
    for (const idx of [0, 1, 2]) {
      m.vmSetNumber("index", idx);
      const p = m.picture(0.1);
      assert.equal(p.draws.length, 2, `solo_index_test index=${idx} must draw background + 1 active option`);
      seen.push(sig(p));
    }
    assert.equal(new Set(seen).size, 3, "indices 0..2 must select 3 distinct Solo options skipping property children");

    // Out-of-range positive and negative indices keep last valid selection intact
    for (const bad of [3, 10, -1]) {
      m.vmSetNumber("index", bad);
      assert.equal(sig(m.picture(0.016)), seen[2]);
    }
  }

  // 4. data_bind_solo.riv:
  // values-to-solos (CustomProperty -> VM str/num -> two Solos, including OOB name/index)
  // and solos-to-values (animated Solos -> VM str/num).
  {
    const bytes = load("data_bind_solo.riv");
    const m = new Movie(bytes);

    const v2s = boardIndex(m, "values-to-solos");
    assert.deepEqual(m.info.boards[v2s].warnings, []);
    m.select(v2s, -1, 0);
    const p0 = m.picture(0);
    assert.deepEqual(p0.draws.map((d) => d.id), [0, 16, 5]);
    assert.equal(m.vmGet("str").text, "rect-1");

    m.picture(0.25);
    const p05 = m.picture(0.25);
    assert.equal(m.vmGet("str").text, "rect-2");
    assert.deepEqual(p05.draws.map((d) => d.id), [0, 19, 8]);

    const p075 = m.picture(0.25);
    assert.equal(m.vmGet("str").text, "rect-3");
    assert.deepEqual(p075.draws.map((d) => d.id), [0, 22, 11]);

    // At t=1.0: str="rect-4" (no matching child) and num=3 (out-of-range) are no-ops
    const p1 = m.picture(0.25);
    assert.equal(m.vmGet("str").text, "rect-4");
    assert.equal(m.vmGet("num").number, 3);
    assert.deepEqual(p1.draws.map((d) => d.id), [0, 22, 11]);

    const s2v = boardIndex(m, "solos-to-values");
    assert.deepEqual(m.info.boards[s2v].warnings, []);
    m.select(s2v, -1, 0);
    for (const [dt, name, index] of [[0, "rect-1", 0], [0.5, "rect-2", 1], [0.5, "rect-3", 2]]) {
      const page = m.picture(dt);
      assert.equal(m.vmGet("str").text, name);
      assert.equal(m.vmGet("num").number, index);
      const labels = page.draws.filter((d) => d.text).map((d) =>
        d.text.paragraphs.flatMap((p) => p.lines.flatMap((l) => l.segments.map((s) => s.text))).join("")
      );
      assert.deepEqual(labels, [index.toFixed(6), name]);
    }
  }
}
