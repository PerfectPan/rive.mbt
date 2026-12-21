import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";

test("list length feeds converters and conditions while an unrelated binding stays unsupported", () => {
  const host = new Board("Main", 100, 100, { 583: 1 });
  host.add(127, { 4: "Count", 5: 0, 243: -1 });
  host.add(447, { 586: 243, 587: 0, 660: 0, 588: [1, 0] });
  host.add(127, { 4: "NonList", 5: 0, 243: -1 });
  host.add(447, { 586: 243, 587: 0, 660: 0, 588: [1, 1] });
  host.add(130, { 4: "CountText", 5: 0, 246: "init" });
  host.add(447, { 586: 246, 587: 0, 660: 2, 588: [1, 0] });
  host.add(31, { 55: "Low", 56: 60, 57: 60 });
  host.add(31, { 55: "High", 56: 60, 57: 60 });
  host.add(53, { 55: "SM" });
  host.add(57);
  host.add(61, { 149: 0 });
  host.add(65, { 151: 1 });
  host.add(482, { 650: 3 }); // >= 2
  host.add(473);
  host.add(447, { 586: 636, 588: [1, 0], 660: 0 });
  host.add(479);
  host.add(484, { 652: 2 });
  host.add(61, { 149: 1 });
  host.add(62);
  host.add(63);
  host.add(65, { 151: 0 });
  host.add(64);
  const validBytes = packBoards([host], [
    [591, { 662: "Len" }],
    [490, { 662: "Str", 764: 3 }],
    [499, { 662: "LenStr" }],
    [498, { 679: 0 }],
    [498, { 679: 1 }],
    [435, { 557: "Item" }],
    [435, { 557: "Host" }],
    [434, { 557: "items" }],
    [431, { 557: "n" }],
    [437, { 4: "Default", 566: 1 }],
    [441, { 554: 0 }],
    [442, { 554: 1, 575: 9 }],
  ]);

  const m = new Movie(validBytes);
  try {
    assert.deepEqual(m.info.boards[0].warnings, []);
    assert.equal(m.info.boards[0].machines[0].unsupported, "");
    m.select(0, -1, 0);
    assert.deepEqual(m.picture(0).clips, [0]);
    assert.equal(m.componentProp("Count", 243), 0);
    assert.equal(m.componentProp("NonList", 243), 0);
    assert.equal(m.componentProp("CountText", 246), "0");

    assert.equal(m.vmListInsert("items", 0, "Item"), true);
    assert.deepEqual(m.picture(0).clips, [0]);
    assert.equal(m.componentProp("Count", 243), 1);
    assert.equal(m.componentProp("CountText", 246), "1");

    assert.equal(m.vmListInsert("items", 1, "Item"), true);
    assert.deepEqual(m.picture(0).clips, [1]);
    assert.equal(m.componentProp("Count", 243), 2);
    assert.equal(m.componentProp("CountText", 246), "2");
  } finally {
    m.dispose();
  }

  // BindablePropertyList (590) with wrong target property (!= 835) stays rejected,
  // and unsupported DataConverterNumberToList (568) keeps DataConverter warning.
  const invalid = new Board("Bad", 100, 100, { 583: 0 });
  invalid.add(127, { 4: "Out", 5: 0 });
  invalid.add(447, { 586: 243, 587: 0, 660: 0, 588: [0, 0] });
  invalid.add(31, { 55: "A", 56: 60, 57: 60 });
  invalid.add(53, { 55: "BadSM" });
  invalid.add(57);
  invalid.add(61, { 149: 0 });
  invalid.add(65, { 151: 0 });
  invalid.add(482, { 650: 1 });
  invalid.add(590);
  invalid.add(447, { 586: 636, 588: [0, 0] }); // wrong property key (636 != 835)
  invalid.add(479);
  invalid.add(593);
  invalid.add(62);
  invalid.add(63);
  invalid.add(65, { 151: 0 });
  invalid.add(64);
  const bad590 = packBoards([invalid], [
    [568, { 662: "NumToList", 816: 0 }],
    [435, { 557: "Host" }],
    [434, { 557: "items" }],
    [437, { 4: "Default", 566: 0 }],
    [441, { 554: 0 }],
  ]);
  const bad = new Movie(bad590);
  try {
    assert.ok(bad.info.boards[0].warnings.includes("DataConverter"));
    assert.equal(bad.info.boards[0].machines[0].unsupported, "BindablePropertyList");
  } finally {
    bad.dispose();
  }
});

test("list edits reject invalid names, paths and indices without changing the first row", () => {
  const b = new Board("Names", 100, 100, { 583: 1 });
  const m = new Movie(packBoards([b], [
    [435, { 557: "child" }],
    [435, { 557: "root" }],
    [434, { 557: "lis" }],
    [431, { 557: "num" }],
    [437, { 566: 1 }],
    [441, { 554: 0 }],
  ]));
  try {
    m.select(0);
    assert.ok(m.vmListInsert("lis", 0, "child"));
    assert.equal(m.vmListLength("num"), null);
    assert.equal(m.vmListLength("missing"), null);
    assert.throws(() => m.vmListInsert("num", 0, "child"), /not a list/);
    assert.throws(() => m.vmListRemove("num", 0), /not a list/);
    assert.throws(() => m.vmListSwap("num", 0, 0), /not a list/);
    assert.throws(() => m.vmListInsert("missing", 0, "child"), /unknown view model property/);
    assert.throws(() => m.vmListInsert("lis", 0, "missing"), /unknown view model/);
    assert.throws(() => m.vmListInsert("lis", 0, "child", "missing"), /unknown view model instance/);
    for (const i of [NaN, Infinity, -Infinity, 0.5, "0", null, undefined, {}, 2147483648, -2147483649]) {
      assert.throws(() => m.vmListInsert("lis", i, "child"), RangeError);
      assert.throws(() => m.vmListRemove("lis", i), RangeError);
      assert.throws(() => m.vmListSwap("lis", i, 0), RangeError);
      assert.throws(() => m.vmListSwap("lis", 0, i), RangeError);
    }
    assert.equal(m.vmListLength("lis"), 1);
  } finally {
    m.dispose();
  }
});
