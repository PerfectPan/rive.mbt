import assert from "node:assert/strict";
import test from "node:test";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function animatedBox(participant, style = {}) {
  const b = new Board("Motion", 240, 100, { 583: 0 });
  b.records[1][1][494] = b.add(420, { 5: 0 });
  b.paint(0, "f0cc99");
  const { id: parent } = addLayoutBox(b, 0, "Band", {
    width: 200, height: 80,
    style: { 589: 2, 590: 1, 592: 1, 607: 1, 608: 1, ...style },
  });
  let target;
  if (participant) {
    target = b.rect(parent, 0, 0, 40, 40, 0, "006699", { 4: "Target" }).id;
    b.add(1066, { 5: target, 655: 1, 656: 1 });
  } else {
    target = addLayoutBox(b, parent, "Target", {
      width: 200, height: 80, fill: "006699",
      style: { 589: 1, 607: 3, 608: 3, 655: 1, 656: 1 },
    }).id;
  }
  b.add(653, { 5: target, 1033: 7 });
  b.add(668, { 5: target, 982: 1, 983: "Action" });
  b.add(53, { 55: "Main" });
  b.add(59, { 138: "hit" });
  b.add(57);
  b.add(63);
  b.add(114, { 224: target, 225: 2 });
  b.add(117, { 227: 0, 228: 1 });
  // Why: a binding immediately follows its target but occupies no component slot.
  b.records.splice(parent + 2, 0, [447, { 586: 7, 588: [0, 0] }]);
  const bytes = packBoards([b], [
    [435, { 557: "Data" }], [431, { 557: "width" }],
    [437, { 4: "Default", 566: 0 }], [442, { 554: 0, 575: 200 }],
  ]);
  return { bytes, parent, target };
}

for (const participant of [false, true]) {
  const kind = participant ? "shape" : "layout";
  test("animated " + kind + " uses its displayed width for hit testing", () => {
    const { bytes, parent, target } = animatedBox(participant);
    const m = new Movie(bytes), peer = new Movie(bytes);
    try {
      for (const player of [m, peer]) player.select(0, -1, 0);
      if (!participant) assert.ok(m.focusNext());
      const check = (player, expected) => {
        const frame = player.picture();
        for (const id of [parent, target]) {
          const width = frame.layouts.find(l => l.id === id).width;
          assert.ok(Math.abs(width - expected) < 0.01, id + " width " + width);
        }
        if (!participant && player === m) {
          assert.ok(Math.abs(player.focusBounds()[2] - expected) < 0.01);
          assert.ok(Math.abs(player.semanticNodes()[0].width - expected) < 0.01);
        }
        assert.deepEqual(player.picture(), frame);
      };
      m.vmSetNumber("width", 100);
      m.picture(0);
      check(m, 200);
      for (const expected of [200, 190, 180]) {
        m.picture(0.1);
        check(m, expected);
      }
      check(peer, 200);
      m.pointerDown(165, 40);
      assert.deepEqual(m.picture().inputs, [1]);
      m.pointerUp(165, 40);
      m.input(0, 0);
      for (let i = 0; i < 10; i++) m.picture(0.1);
      check(m, 100);
      m.pointerDown(165, 40);
      assert.deepEqual(m.picture().inputs, [0]);
    } finally {
      m.dispose();
      peer.dispose();
    }
  });

  test("retargeting a moving " + kind + " matches the reference pixels", async () => {
    const { bytes } = animatedBox(participant);
    const resize = width => ({ dt: 0, update(vm, movie) {
      vm.number("width").value = width;
      movie.vmSetNumber("width", width);
    } });
    const steps = [
      resize(100), { dt: 0.1 }, { dt: 0.1 }, resize(60),
      ...[0.2, 0, 0.2, 0.4, 0.2, 0.2, 0.2].map(dt => ({ dt })),
    ];
    assertStrictPixels(kind, await compare(bytes, { machine: 0, bind: true, steps }));
  });
}

test("unsupported layout interpolation stays visible and reports a diagnostic", () => {
  // Why: 1e40 is finite in JS but becomes infinity in the encoded f32 field.
  for (const [style, warning, expected] of [
    [{ 592: -1 }, "LayoutAnimation", 100],
    [{ 592: 1e40 }, "LayoutAnimation", 100],
    [{ 590: 0xffffffff }, "LayoutAnimation", 100],
    [{ 590: 2, 591: 123456 }, "LayoutAnimation", 190],
    [{ 590: 4 }, "ScriptedInterpolator", 190],
  ]) {
    const { bytes, target } = animatedBox(false, style);
    const m = new Movie(bytes);
    try {
      m.select(0, -1, 0);
      assert.ok(m.board.warnings.includes(warning));
      m.vmSetNumber("width", 100);
      m.picture(0);
      m.picture(0.1);
      const box = m.picture(0.1).layouts.find(l => l.id === target);
      assert.ok(Math.abs(box.width - expected) < 0.01, JSON.stringify(style));
      m.picture(1);
      assert.equal(m.picture(0).layouts.find(l => l.id === target).width, 100);
    } finally {
      m.dispose();
    }
  }
});
