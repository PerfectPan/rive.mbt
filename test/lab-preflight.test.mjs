import assert from "node:assert/strict";
import test from "node:test";
import { checkedBytes, layoutFields } from "../packages/lab/guard.mjs";
import { Board } from "../tools/artboards/format.mjs";
import { load } from "./upstream/snapshot.mjs";

test("the SDK receives a private, preflighted copy of every byte", () => {
  const bytes = Buffer.from(load("semantic/tabtest.riv"));
  const copy = checkedBytes(bytes);
  bytes.fill(0);
  assert.deepEqual(copy, new Uint8Array(load("semantic/tabtest.riv")));

  const scene = new Board("Safe", 400, 300);
  const good = scene.bytes();
  assert.throws(() => checkedBytes(good.subarray(0, -1)), /EOF/);
  assert.throws(() => checkedBytes(new Uint8Array(16 * 1024 * 1024 + 1)), /16 MiB/);
  for (const type of [529, 603, 970, 1071, 30000]) {
    scene.add(type, {});
    assert.throws(() => checkedBytes(scene.bytes()), /Script|Shader|Unknown Rive type/);
    scene.records.pop();
  }
});

test("diagnostic coordinates come from the correct record and point at its raw value", () => {
  const scene = new Board("Position", 80, 60);
  scene.add(2, { 13: 25 });
  scene.add(409, { 4: "First", 13: 25, 14: 0 });
  scene.add(409, { 4: "Second", 14: -12.5 });
  const bytes = scene.bytes();
  const expected = [["First", "x", 25], ["Second", "y", -12.5]];
  const fields = layoutFields(bytes);
  assert.deepEqual(fields.map(f => [f.name, f.property, f.value]), expected);
  const buffer = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  assert.deepEqual(fields.map(f => buffer.getFloat32(f.offset, true)), [25, -12.5]);
  assert.throws(() => layoutFields(bytes.subarray(0, -1)), /EOF/);
});

test("duplicate layout coordinates keep the offset of the effective value", () => {
  const board = new Board("Duplicate", 80, 60);
  board.add(409, { 13: 25 });
  const bytes = board.bytes();
  const last = Uint8Array.of(...bytes.subarray(0, -1), 13, 0, 0, 0, 64, 0);
  const [field] = layoutFields(last);
  assert.equal(field.value, 2);
  assert.equal(field.offset, bytes.length);
});
