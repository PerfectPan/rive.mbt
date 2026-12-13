// - advance_blend_mode.riv (direct data binding driven by VM blend-value)
// - db_health_tracker.riv (BlendState1DViewModel driven by VM properties)
// - joel_signed.riv (Character direct data binding driven by aim/walk/full)
// - virtualize_blendmode.riv (child direct data binding driven by blending)
import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare } from "../reference.mjs";

function boardIndex(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return idx;
}

export async function verify(load) {
  // 3. advance_blend_mode.riv: direct data binding in child-vm & main-vms + pixel parity with bind: true
  {
    const bytes = load("advance_blend_mode.riv");
    const m = new Movie(bytes);
    const mainVms = boardIndex(m, "main-vms");
    const childVm = boardIndex(m, "child-vm");
    assert.equal(m.info.boards[mainVms].machines[0].unsupported, "");
    assert.equal(m.info.boards[childVm].machines[0].unsupported, "");
    assert.deepEqual(m.info.boards[mainVms].warnings, []);
    assert.deepEqual(m.info.boards[childVm].warnings, []);

    m.select(mainVms, -1, 0);
    m.vmSetNumber("blend-value", 0);
    const p0 = m.picture(0.1);
    m.vmSetNumber("blend-value", 100);
    const p100 = m.picture(0.1);
    assert.notDeepEqual(p100.draws, p0.draws, "blend-value 0 -> 100 must visually drive nested direct blend");

    const metrics = await compare(bytes, {
      board: mainVms,
      machine: 0,
      bind: true,
      steps: [
        { dt: 0.05, update(vm, movie) { vm.number("blend-value").value = 0; movie.vmSetNumber("blend-value", 0); } },
        { dt: 0.1, update(vm, movie) { vm.number("blend-value").value = 50; movie.vmSetNumber("blend-value", 50); } },
        { dt: 0.1, update(vm, movie) { vm.number("blend-value").value = 100; movie.vmSetNumber("blend-value", 100); } },
      ],
    });
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ file: "advance_blend_mode", i, ...r }));
    }
  }

  // 4. db_health_tracker.riv: BlendState1DViewModel (528) boards load, blend & respond to VM numbers
  {
    const bytes = load("db_health_tracker.riv");
    const m = new Movie(bytes);
    for (const name of ["Module  Heart", "Module  Heart Stats", "Artboard Measure", "Module  Heart Bars"]) {
      const idx = boardIndex(m, name);
      assert.equal(m.info.boards[idx].machines[0].unsupported, "", `${name} should support BlendState1DViewModel`);
    }
    const measureIdx = boardIndex(m, "Artboard Measure");
    m.select(measureIdx, -1, 0);
    m.vmSetNumber("Weight Anim", 0);
    const pLow = m.picture(0.05);
    m.vmSetNumber("Weight Anim", 100);
    const pHigh = m.picture(0.05);
    assert.ok(pLow.contributions.length > 0 && pHigh.contributions.length > 0, "expected 1D VM blend contributions");
    assert.notDeepEqual(pHigh.contributions, pLow.contributions, "VM number must change BlendState1DViewModel weights");
  }

  // 5. joel_signed.riv: Character direct data binding (aim/walk/full) changes blend contributions & pose
  {
    const bytes = load("joel_signed.riv");
    const m = new Movie(bytes);
    const charIdx = boardIndex(m, "Character");
    assert.equal(m.info.boards[charIdx].machines[0].unsupported, "");
    m.select(charIdx, -1, 0);
    m.vmSetNumber("aim", 0);
    m.vmSetNumber("walk", 0);
    const p0 = m.picture(0.05);
    m.vmSetNumber("aim", 100);
    m.vmSetNumber("walk", 80);
    const p1 = m.picture(0.05);
    assert.ok(p1.contributions.length > 0, "expected direct VM blend contributions on Character");
    assert.notDeepEqual(p1.contributions, p0.contributions, "aim/walk VM updates must drive direct blend weights");
  }

  // 6. virtualize_blendmode.riv: child direct data binding driven by VM blending property + pixel parity
  {
    const bytes = load("virtualize_blendmode.riv");
    const m = new Movie(bytes);
    const childIdx = boardIndex(m, "child");
    assert.equal(m.info.boards[childIdx].machines[0].unsupported, "");
    m.select(childIdx, -1, 0);
    m.vmSetNumber("blending", 0);
    const p0 = m.picture(0.05);
    m.vmSetNumber("blending", 100);
    const p100 = m.picture(0.05);
    assert.notDeepEqual(p100.draws, p0.draws, "blending 0 -> 100 must visually drive direct blend");

    const metrics = await compare(bytes, {
      board: childIdx,
      machine: 0,
      bind: true,
      steps: [
        { dt: 0.05, update(vm, movie) { vm.number("blending").value = 0; movie.vmSetNumber("blending", 0); } },
        { dt: 0.05, update(vm, movie) { vm.number("blending").value = 50; movie.vmSetNumber("blending", 50); } },
        { dt: 0.05, update(vm, movie) { vm.number("blending").value = 100; movie.vmSetNumber("blending", 100); } },
      ],
    });
    for (const [i, r] of metrics.entries()) {
      assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ file: "virtualize_blendmode", i, ...r }));
    }
  }
}
