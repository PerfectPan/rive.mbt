// Mirrors verifiable assertions for transition interpolation, early-exit reversal
// continuity, BlendState1DViewModel (528), and BlendAnimationDirect data binding:
// - state_machine_test.cpp:
//   - "Early exit reversal out of a blend state with reset" (early_exit_reversal_blend.riv)
//   - "Early exit reversal with an elastic curve" (early_exit_reversal_blend_elastic.riv)
// - advance_blend_mode.riv (direct data binding driven by VM blend-value)
// - db_health_tracker.riv (BlendState1DViewModel driven by VM properties)
// - joel_signed.riv (Character direct data binding driven by aim/walk/full)
// - virtualize_blendmode.riv (child direct data binding driven by blending)
import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";
import { compare } from "../reference.mjs";

const approx = (a, b, eps = 1e-2) =>
  assert.ok(Math.abs(a - b) <= eps, `expected ${a} ≈ ${b} (±${eps})`);

function boardIndex(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return idx;
}

function expectSmoothBlendReversal(bytes, checkedFrames, label) {
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, [], `${label}: unexpected warnings`);
  assert.equal(m.info.boards[0].machines[0].unsupported, "", `${label}: machine must be supported`);
  m.select(0, -1, 0);

  const boxX = () => {
    const x = m.componentProp("box", 13);
    assert.equal(typeof x, "number", `${label}: missing box.x property`);
    return x;
  };

  const frame = 1 / 60;
  m.picture(frame);
  approx(boxX(), 20.0, 0.25);

  m.input(0, 1);
  for (let i = 0; i < 15; i++) {
    m.picture(frame);
  }
  const halfway = boxX();
  assert.ok(halfway > 60 && halfway < 160, `${label}: expected halfway in (60, 160), got ${halfway}`);

  m.input(0, 0);
  let previous = halfway;
  let largestStep = 0;
  for (let i = 0; i < 45; i++) {
    m.picture(frame);
    const cur = boxX();
    if (i < checkedFrames) {
      largestStep = Math.max(largestStep, Math.abs(cur - previous));
    }
    previous = cur;
  }
  assert.ok(
    largestStep < 180 / 30 + 0.5,
    `${label}: discontinuous reversal jump! largestStep=${largestStep} (limit ${180 / 30 + 0.5})`,
  );
  approx(boxX(), 20.0, 0.25);
}

export async function verify(load) {
  // 1. early_exit_reversal_blend.riv: smooth reversal out of a blend state with reset
  {
    const bytes = load("early_exit_reversal_blend.riv");
    expectSmoothBlendReversal(bytes, 45, "early_exit_reversal_blend");
  }

  // 2. early_exit_reversal_blend_elastic.riv: elastic transition curve + smooth early-exit reversal
  {
    const bytes = load("early_exit_reversal_blend_elastic.riv");
    expectSmoothBlendReversal(bytes, 5, "early_exit_reversal_blend_elastic");
  }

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
