import test from "node:test";
import assert from "node:assert/strict";
import { Board } from "../tools/artboards/format.mjs";
import { Movie } from "../packages/host/runtime.mjs";

function boundSquare(manifest, path) {
  const b = new Board("Board", 140, 80, { 583: 0 });
  const id = b.add(3, { 4: "Square", 5: 0, 13: 9, 14: 7 });
  b.add(447, { 586: 13, 587: 16, 588: path });
  b.add(447, { 586: 14, 588: [0, 0] });
  b.add(7, { 5: id, 20: 8, 21: 8 });
  b.add(20, { 5: id });
  b.add(18, { 5: 3, 37: 0xff6699ee });
  b.records.splice(1, 0,
    [435, { 557: "VM" }], [431, { 557: "first" }], [431, { 557: "距离" }],
    [437, { 4: "Default", 566: 0 }],
    [442, { 5: 0, 554: 0, 575: 21 }], [442, { 5: 0, 554: 1, 575: 66 }]);
  if (manifest) b.records.unshift([642, {}], [106, { 212: manifest }]);
  return b.bytes();
}

const names = [0, 9, 1, 7, 6, ...new TextEncoder().encode("距离")];
const paths = [1, 4, 1, 0, 1, 7];

test("a named binding can follow a UTF-8 name after an unknown manifest section", () => {
  // Why: section 256 aliases section 0 if a reader truncates IDs to one byte.
  const m = new Movie(boundSquare([128, 2, 1, 255, ...names, ...paths], [0]));
  try {
    m.select(0);
    const point = () => {
      const { x, y } = m.picture(0).draws[0].transform;
      return [x, y];
    };
    assert.deepEqual(point(), [66, 21]);
    m.vmSetNumber("距离", 79);
    assert.deepEqual(point(), [79, 21]);
    m.resetViewModel();
    assert.deepEqual(point(), [66, 21]);
  } finally {
    m.dispose();
  }
});

test("a named context uses only a valid first ID and never retries its numeric suffix", () => {
  for (const [ids, expected] of [[[0, 0], 66], [[9, 0, 0], 9], [[0, 128], 9]]) {
    const m = new Movie(boundSquare([...names, ...paths], ids));
    try {
      m.select(0);
      assert.equal(m.picture(0).draws[0].transform.x, expected);
      assert.deepEqual(m.board.warnings, expected === 9 ? ["DataBind"] : []);
    } finally {
      m.dispose();
    }
  }
});

test("an invalid name path cannot become a numeric model and property pair", () => {
  for (const bytes of [null, [], [...names, ...paths.slice(0, -1)],
    [...names, 1, 4, 1, 0, 1, 6], [0, 1, 1, ...names.slice(3), ...paths],
    [0, 6, 255, 255, 255, 255, 31, 0, ...paths]]) {
    const m = new Movie(boundSquare(bytes, [0, 0]));
    try {
      m.select(0);
      m.vmSetNumber("first", 32);
      const { x, y } = m.picture(0).draws[0].transform;
      assert.deepEqual([x, y], [9, 32]);
    } finally {
      m.dispose();
    }
  }
});

test("name resolution honors section boundaries, rejects malformed tails and supersedes duplicate IDs", () => {
  const duplicate = [1, 4, 1, 0, 1, 6];
  const badName = [0, 6, 1, 8, 3, 0xed, 0xa0, 0x80];
  const overdeep = [1, 21, 1, 0, 18, ...Array(18).fill(7)];
  for (const [manifest, expected] of [
    [[...paths, ...names], 66],
    [[...names, ...paths, 129, 2, 1, 255], 66],
    [[...names, ...paths, ...duplicate], 9],
    [[...names, ...paths, ...overdeep], 9],
    [[...names, ...paths, ...badName], 9],
    [[...names, ...paths, 1, 4, 1, 1, 1], 9],
    [[...names, ...paths, 0, 2, 0, 0], 9],
    [[...names, ...paths, ...Array(9).fill(128), 2, 0], 9],
  ]) {
    const m = new Movie(boundSquare(manifest, [0]));
    try {
      m.select(0);
      const t = m.picture(0).draws[0].transform;
      assert.deepEqual([t.x, t.y], [expected, 21]);
      assert.equal(m.board.warnings.includes("DataBind"), expected === 9);
    } finally {
      m.dispose();
    }
  }
});

function namedRows(byName) {
  const host = new Board("Host", 260, 100, { 583: 1 });
  host.records[1][1][494] = host.add(420, { 5: 0 });
  const group = host.add(409, { 5: 0, 7: 260, 8: 100, 494: 3 });
  host.add(420, { 5: group, 598: 2 });
  host.add(559, { 4: "Rows", 5: group });
  host.add(447, { 586: 800, 587: byName ? 16 : 0, 588: byName ? [0] : [1, 0], 660: 0 });
  const row = new Board("Row", 40, 40, { 583: 0 });
  row.records[1][1][494] = row.add(420, { 5: 0 });
  row.paint(0, "304ecc");
  for (const b of [host, row]) {
    b.add(53, { 55: "SM" });
    b.add(57);
    b.add(63);
  }
  const names = [0, 8, 1, 7, 5, ...new TextEncoder().encode("count")];
  host.records.push(...row.records.slice(1));
  host.records.splice(1, 0,
    [568, { 816: 0 }], [435, { 557: "Item" }], [437, { 4: "Default", 566: 0 }],
    [435, { 557: "Model" }], [431, { 557: "count" }],
    [437, { 4: "Default", 566: 1 }], [442, { 554: 0, 575: 3 }]);
  host.records.unshift([642, {}], [106, { 212: [...names, 1, 4, 1, 0, 1, 7] }]);
  return host.bytes();
}

test("list sources resolve the same numeric and named field before converting it to rows", () => {
  for (const byName of [false, true]) {
    const m = new Movie(namedRows(byName));
    try {
      m.select(0, -1, 0);
      const count = () => m.picture(0.016).draws.filter(d => d.id < 0).length;
      assert.equal(count(), 3);
      m.vmSetNumber("count", 2);
      assert.equal(count(), 2);
      m.resetViewModel();
      assert.equal(count(), 3);
    } finally {
      m.dispose();
    }
  }
});
