import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";
import { Movie } from "../../packages/host/runtime.mjs";

function scene(bytes, index, check) {
  const m = new Movie(bytes);
  try {
    m.select(index, -1, 0);
    m.picture(0);
    m.picture(0);
    check(m);
  } finally {
    m.dispose();
  }
}

function advance(m, n) {
  for (let i = 0; i < n; i++) m.picture(0.016);
  return m.picture();
}

const rows = (p, argb) => p.draws.filter(d => d.id < 0 && d.paints[0]?.stops[0]?.argb === argb);

function close(actual, expected, tolerance) {
  assert.ok(Math.abs(actual - expected) < tolerance, `expected ${expected}, got ${actual}`);
}

export function verifySizeOverrides(load) {
  const bytes = load("artboard_list_overrides.riv");
  for (const board of [0, 2]) scene(bytes, board, m => {
    const check = (frame, count, extent) => {
      const rects = rows(frame, 0xff9f0000);
      assert.equal(rects.length, count);
      const spacing = board === 0 ? 4 : 0;
      for (const [i, rect] of rects.entries()) {
        const [width, height] = rect.paths[0].segments[2];
        const [x, y] = [rect.transform.x, rect.transform.y];
        close(board === 0 ? width : height, 500, 0.01);
        close(board === 0 ? height : width, extent, 0.01);
        close(board === 0 ? y : x, i * (extent + spacing), 0.01);
      }
      const group = frame.layouts.find(b => b.id === (board === 0 ? 3 : 4));
      close(board === 0 ? group.height : group.width, count * (extent + spacing) - spacing, 0.01);
    };
    const peer = new Movie(bytes);
    try {
      peer.select(board, -1, 0);
      check(m.picture(0.1), 7, 110);
      check(advance(m, 20), 7, 142);
      advance(m, 10);
      m.vmSetNumber("num", 2);
      check(advance(m, 2), 2, 161.2);
      check(peer.picture(0.1), 7, 110);
      assert.deepEqual(m.picture().layouts, m.picture().layouts);
    } finally {
      peer.dispose();
    }
    assert.ok(!m.board.warnings.includes("ArtboardComponentListOverride"));
    assert.ok(!m.board.warnings.includes("ArtboardComponentList"));
  });
  scene(load("list_row_reuse.riv"), 2, m => {
    const values = () => [0, 1].map(i => m.vmGet(`items/${i}/n`).number);
    assert.deepEqual(m.board.warnings, []);
    assert.deepEqual(values(), [1, 2]);
    assert.ok(m.vmListSwap("items", 0, 1));
    assert.deepEqual(values(), [2, 1]);
    assert.ok(m.vmListRemove("items", 0));
    assert.ok(m.vmListInsert("items", 0, "Item", "Tag 1"));
    const frame = m.picture(0.016);
    assert.equal(frame.layouts.find(b => b.name === "List").width, 200);
    assert.deepEqual(values(), [3, 1]);
  });
}

function checkPoint(draw, x, y, cos, sin, ox = 0, oy = 0) {
  const t = draw.transform;
  close(t.x + t.a * ox + t.c * oy, x, 0.05);
  close(t.y + t.b * ox + t.d * oy, y, 0.05);
  close(t.a, cos, 0.005);
  close(t.b, sin, 0.005);
  close(t.c, -sin, 0.005);
  close(t.d, cos, 0.005);
}

export function verifyPathRows(load) {
  const data = load("component_list_follow_path.riv");
  scene(data, 0, m => {
    const first = rows(m.picture(0.1), 0xff747474);
    assert.equal(first.length, 6);
    checkPoint(first[0], 302.313, 291.497, 0.80902, 0.58779);
    checkPoint(first[2], 250.005, 452.506, -1, 0.00087);
    checkPoint(first[5], 302.313, 291.497, 0.80902, 0.58779);
    const later = rows(advance(m, 20), 0xff747474);
    checkPoint(later[0], 292.876, 441.491, -0.87631, 0.48175);
    assert.ok(!m.board.warnings.includes("ListFollowPathConstraint"));
    assert.ok(!m.board.warnings.includes("ArtboardComponentList"));
    advance(m, 10);
    m.vmSetNumber("ItemCount", 5);
    const reduced = advance(m, 2).draws.filter(d => d.text);
    assert.equal(reduced.length, 5);
    close(reduced[0].transform.b, 1, 0.005);
    close(reduced[1].transform.b, -0.69165, 0.005);
  });
  // Why: the reference applies the tangent when drawing. Its pointer lookup
  // uses the translated row before rotation. These two points distinguish them.
  for (const [x, y, hovered] of [[25, 172, 1], [43, 154, 0]]) scene(data, 0, m => {
    m.picture(0.1);
    m.pointerMove(x, y);
    assert.equal(rows(advance(m, 20), 0xff063700).length, hovered);
    m.pointerMove(495, 482);
    assert.equal(rows(advance(m, 20), 0xff12a100).length, 10);
  });
}

export async function verifyPathDistance(load) {
  const bytes = load("component_list_follow_path_distance.riv");
  scene(bytes, 0, m => {
    assert.ok(!m.board.warnings.includes("ListFollowPathConstraint"));
    const check = (d, ...pose) => checkPoint(d, ...pose, 10.5, 11);
    m.picture(0.1);
    const rects = rows(advance(m, 20), 0xffff0000);
    assert.equal(rects.length, 20);
    check(rects[0], 293.834, 108.829, 0.97334, 0.22938);
    check(rects[9], 290.247, 250.774, -0.95432, 0.2988);
    check(rects[19], 223.27, 423.812, 0.92161, 0.38811);
    advance(m, 10);
    m.vmSetNumber("ItemCount", 1);
    const single = rows(advance(m, 2), 0xffff0000);
    assert.equal(single.length, 1);
    check(single[0], 340.439, 231.51, -0.90284, 0.42999);
    m.vmSetNumber("ItemCount", 0);
    assert.equal(rows(advance(m, 2), 0xffff0000).length, 0);
  });
  assertStrictPixels("path distance", await compare(bytes, {
    machine: 0, bind: true,
    steps: [0, 0.1, 0.32, 0.16, 0.016, 0.016, 0.3].map(dt => ({ dt })),
  }));
}
