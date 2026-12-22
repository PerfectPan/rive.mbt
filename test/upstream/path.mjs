import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";
import { compare } from "../reference.mjs";
import { validPixels } from "../rig-helpers.mjs";
import { authoredWorld, findByName, near, parseArtboard0 } from "./components.mjs";

function drawIds(pic) {
  return new Set(pic.draws.map((d) => d.id));
}

export async function verify(load) {
  // 1-3. follow_path.riv, follow_path_with_0_opacity.riv, follow_path_path_0_opacity.riv
  for (const file of [
    "follow_path.riv",
    "follow_path_with_0_opacity.riv",
    "follow_path_path_0_opacity.riv",
  ]) {
    const bytes = load(file);
    const { components } = parseArtboard0(bytes);
    const target = findByName(components, "target");
    const rect = findByName(components, "rect");
    const targetW = authoredWorld(components, target.id);

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], `${file} warnings`);
    m.select(0, -1, -1);
    const pic = m.picture(0, true);
    const rectDraw = pic.draws.find((d) => d.id === rect.id);
    assert.ok(rectDraw, `${file}: missing rect draw`);
    near(rectDraw.transform.x, targetW[4], 0.05, `${file} rect x`);
    near(rectDraw.transform.y, targetW[5], 0.05, `${file} rect y`);
    validPixels(await compare(bytes, { machine: 0, steps: [{ dt: 0 }] }));
  }

  // 4. follow_path_constraint.riv (exact timeline/state-machine cadence from spec)
  {
    const bytes = load("follow_path_constraint.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_constraint warnings");
    const steps = [0, 0.047, 0.106, 0.16, 0.314, 0.12, 0.16, 0.273].map((dt) => ({ dt }));
    validPixels(await compare(bytes, { machine: 0, steps }));
  }

  // 5. follow_path_shapes.riv
  {
    const bytes = load("follow_path_shapes.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_shapes warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0.1 }, { dt: 0.16 }, { dt: 0.24 }, { dt: 0.32 }, { dt: 0.32 }],
      }),
    );
  }

  // 6. follow_path_solos.riv (FollowPathConstraint + Solo)
  {
    const bytes = load("follow_path_solos.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "follow_path_solos warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0.1 }, { dt: 0.5 }, { dt: 0.8 }, { dt: 0.8 }, { dt: 0.8 }],
      }),
    );
  }

  // 7. solo_test.riv (solo_test.cpp — static active=Blue in file; machine switches Red -> Green -> Blue)
  {
    const bytes = load("solo_test.riv");
    const { components } = parseArtboard0(bytes);
    const solo = components.find((c) => c.kind === 147);
    const blue = findByName(components, "Blue");
    const green = findByName(components, "Green");
    const red = findByName(components, "Red");
    assert.ok(solo, "solo_test missing Solo");
    assert.equal(solo.props.get(296)?.value, blue.id, "solo_test authored active is Blue");

    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "solo_test warnings");

    // State machine: t=0 Red, t=0.5 Green, t=1.0 Blue.
    m.select(0, -1, 0);
    const ids0 = drawIds(m.picture(0));
    assert.ok(!ids0.has(blue.id) && !ids0.has(green.id) && ids0.has(red.id), "solo_test sm t=0 Red");
    const ids1 = drawIds(m.picture(0.5));
    assert.ok(!ids1.has(blue.id) && ids1.has(green.id) && !ids1.has(red.id), "solo_test sm t=0.5 Green");
    const ids2 = drawIds(m.picture(0.5));
    assert.ok(ids2.has(blue.id) && !ids2.has(green.id) && !ids2.has(red.id), "solo_test sm t=1.0 Blue");

    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 0.5 }, { dt: 0.5 }],
      }),
    );
  }

  // 8. nested_solo.riv
  {
    const bytes = load("nested_solo.riv");
    const m = new Movie(bytes);
    assert.deepEqual(m.info.boards[0].warnings, [], "nested_solo warnings");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 0.25 }, { dt: 0.5 }, { dt: 0.5 }],
      }),
    );
  }

  // 9. solos_with_nested_artboards.riv (nested artboard clock freeze while collapsed + switching)
  {
    const bytes = load("solos_with_nested_artboards.riv");
    const m = new Movie(bytes);
    for (const [bi, b] of m.info.boards.entries()) {
      assert.deepEqual(b.warnings, [], `solos_with_nested_artboards board ${bi} warnings`);
    }
    validPixels(
      await compare(bytes, {
        board: 2,
        machine: 0,
        steps: [
          { dt: 0 },
          { dt: 0.3 },
          { dt: 0.2, input: [0, 1] },
          { dt: 0.35 },
          { dt: 0.2, input: [0, 0] },
          { dt: 0.35 },
        ],
      }),
    );
    // Verify pointer up toggles isGreen and switches active nested artboard cleanly.
    m.select(2, -1, 0);
    const pBefore = m.picture(0);
    assert.deepEqual(pBefore.inputs, [0]);
    assert.equal(m.pointer(1, 3), true);
    const pAfter = m.picture(0.1);
    assert.deepEqual(pAfter.inputs, [1]);
  }

  // 10. solos_collapse_tests.riv (all 10 boards: solo in shape, solo in clips, nested solos, solo + constraints)
  {
    const bytes = load("solos_collapse_tests.riv");
    const m = new Movie(bytes);
    for (const [bi, b] of m.info.boards.entries()) {
      assert.deepEqual(b.warnings, [], `solos_collapse_tests board ${bi} warnings`);
    }
    const boardSteps = [
      [0, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [1, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [2, [{ dt: 3 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [3, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [4, [{ dt: 3 }, { dt: 1 }, { dt: 3 }, { dt: 1 }]],
      [5, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [6, [{ dt: 5 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
      [7, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 4 }]],
      [8, [{ dt: 3 }, { dt: 1 }, { dt: 3 }, { dt: 1 }]],
      [9, [{ dt: 0 }, { dt: 1 }, { dt: 1 }, { dt: 1 }]],
    ];
    for (const [bi, steps] of boardSteps) {
      validPixels(await compare(bytes, { board: bi, machine: 0, steps }));
    }
  }

  // 11. hit_test_solos.riv (active option switches cleanly and collapsed shapes do not render)
  {
    const bytes = load("hit_test_solos.riv");
    const m = new Movie(bytes);
    assert.ok(!m.info.boards[0].warnings.includes("Solo"), "hit_test_solos Solo warning");
    validPixels(
      await compare(bytes, {
        machine: 0,
        steps: [{ dt: 0 }, { dt: 1.5 }, { dt: 1.0 }],
      }),
    );
  }
}
