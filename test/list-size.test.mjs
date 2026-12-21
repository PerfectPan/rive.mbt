import test from "node:test";
import assert from "node:assert/strict";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { addLayoutBox, assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";

function cards(rules, mapped = false) {
  const host = new Board("Host", 300, 180, { 583: 1 });
  host.records[1][1][494] = host.add(420, { 5: 0, 598: 0 });
  host.paint(0, "e8faef");
  const group = addLayoutBox(host, 0, "Group", {
    width: 300, height: 180, style: { 598: 0, 499: 6, 626: 1 },
  });
  const list = host.add(559, { 5: group.id });
  host.add(447, { 586: 800, 588: [1, 0], 660: 0 });
  if (mapped) host.add(648, { 5: list, 934: 2, 935: 0 });
  for (const rule of rules) host.add(606, { 5: list, ...rule });
  function card(name, width, height, fill) {
    const b = new Board(name, width, height, { 583: 0 });
    b.records[1][1][494] = b.add(420, { 5: 0 });
    b.paint(0, fill);
    addLayoutBox(b, 0, "Cell", { width: 26, height: 18, fill: "3d4d51" });
    return b;
  }
  const boards = [host, card("Card", 96, 56, "ff9900"), card("Second", 105, 65, "cc123c")];
  for (const b of boards) {
    b.add(53, { 55: "Main" });
    b.add(57);
    b.add(63);
  }
  return packBoards(boards, [
    [568, { 662: "Rows", 816: 0 }],
    [435, { 557: "Card" }], [437, { 4: "Default", 566: 0 }],
    [435, { 557: "Parent" }], [431, { 557: "count" }], [437, { 4: "Default", 566: 1 }],
    [442, { 554: 0, 575: 2 }],
  ]);
}

test("size rules use the mapped board, the first exact match and the last wildcard", async () => {
  const rules = [{ 859: 112, 860: 68 }, { 858: 2, 859: 120, 860: 42 },
    { 858: 2, 859: 115, 860: 73 }, { 859: 75, 860: 34 }];
  for (const [specs, mapped, width, height] of [
    [rules, false, 75, 34],
    [rules, true, 120, 42],
    [[{ 859: 40, 860: 25, 856: 2, 861: 2 }], false, 120, 45],
    [[{ 862: 1, 863: 1 }], false, 300, 87],
    [[{ 862: 2, 863: 2 }], false, 26, 18],
    [[{ 859: 54, 863: 2 }], false, 54, 56],
    [[{ 862: 1, 863: 2 }], true, 300, 65],
  ]) {
    const bytes = cards(specs, mapped);
    const m = new Movie(bytes);
    const label = JSON.stringify({ specs, mapped });
    try {
      m.select(0, -1, 0);
      const color = mapped ? 0xffcc123c : 0xffff9900;
      const rows = m.picture(0.064).draws.filter(d => d.paints[0]?.stops[0]?.argb === color);
      assert.deepEqual(rows.map(d => [d.transform.y, ...d.paths[0].segments[2]]),
        [[0, width, height], [height + 6, width, height]], label);
      assertStrictPixels(label, await compare(bytes, { machine: 0, bind: true, steps: [{ dt: 0.064 }] }));
    } finally {
      m.dispose();
    }
  }
});

test("an override that points outside the file does not replace a valid rule", () => {
  const m = new Movie(cards([{ 859: 80, 860: 46 }, { 858: 999, 859: 140, 860: 82 }]));
  try {
    m.select(0, -1, 0);
    assert.ok(m.board.warnings.includes("ArtboardComponentListOverride"));
    const rows = m.picture(0).draws.filter(d => d.paints[0]?.stops[0]?.argb === 0xffff9900);
    assert.deepEqual(rows.map(d => d.paths[0].segments[2]), [[80, 46], [80, 46]]);
  } finally {
    m.dispose();
  }
});
