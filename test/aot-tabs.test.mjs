import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile, CompileError } from "../packages/aot/compile.mjs";
import { Board, rgb } from "../tools/artboards/format.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";
import { load } from "./upstream/snapshot.mjs";
import { beginMachine } from "./record-board.mjs";

async function standalone(bytes) {
  const { code, info } = await compile(bytes);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

// Why: the labels, enum values, state indices and animation order are
// independent. The second option is initially selected and has a moving dot.
function transport({ movingTab, movingMask, keyedText } = {}) {
  const board = new Board("Transport", 320, 122, { 583: 0 });
  const modes = ["rail", "cycle"];
  // One option authors distinct text with exact whitespace; the other keeps defaults.
  const text = [{ 984: "  两轮 🚲  100 %  ", 985: "拖动\n调整  ", 986: 2 }, {}];
  const targets = ["Bicycle", "Train"].map((label, i) => {
    const button = board.rect(0, 80 + i * 160, 46, 120, 52, 18, "007BC0");
    const semantic = board.add(668, { 5: button.id, 982: 12, 983: label, ...text[i], 987: 34 });
    return { button, semantic, option: 1 - i };
  });
  const mask = board.rect(0, 160, 100, 280, 24, 6, "00000000");
  const group = board.group("Moving dot");
  board.add(42, { 5: group, 92: mask.id, 94: 1 });
  const dot = board.oval(group, 0, 100, 22, 22, "66C858");
  board.rect(0, 160, 61, 320, 122, 0, "132943");
  for (const option of [1, 0]) {
    const tracks = [];
    for (const tab of targets) {
      const selected = tab.option === option;
      tracks.push([tab.semantic, 997, [[0, selected]]]);
      tracks.push([tab.button.color, 37, [[0, rgb(selected ? "D68222" : "007BC0")]]]);
      if (keyedText) tracks.push([tab.semantic, 984, [[0, "animated"]]]);
    }
    const target = movingTab ? targets[1].button : movingMask ? mask : dot;
    tracks.push([target.id, 13, [[0, 16], [60, option ? 304 : 92]]]);
    board.clip(option ? "Dash" : "Roll", 60, tracks, 0);
  }
  beginMachine(board, "Schedule");
  board.add(62);
  for (const option of [1, 0]) {
    board.add(65, { 151: 2 + option });
    board.add(482);
    board.add(474);
    board.add(447, { 586: 637, 588: [0, 0] });
    board.add(479);
    board.add(485, { 653: option });
  }
  board.add(61, { 149: 1 });
  board.add(61, { 149: 0 });
  board.add(64);
  for (const { button, option } of targets) {
    board.add(654, { 224: button.id });
    board.add(658, { 965: 6 });
    board.add(669, { 965: 16 });
    board.add(670);
    board.add(474, { 637: option });
    board.add(447, { 586: 637, 587: 1, 588: [0, 0] });
    board.add(487);
  }
  board.records.splice(1, 0,
    [438, { 572: "Route" }], ...modes.map(name => [445, { 578: name }]),
    [435, { 557: "Filter" }], [439, { 557: "vehicle", 574: 0 }],
    [437, { 4: "Current", 566: 0 }], [432, { 554: 0, 560: 1 }]);
  return board;
}

function checkSemantics(player, movie, official) {
  const rows = player.semanticNodes();
  const actual = movie.semanticNodes();
  const reference = [...official.values()];
  assert.equal(rows.length, actual.length);
  assert.equal(rows.length, reference.length);
  for (const [i, row] of rows.entries()) {
    const m = actual[i], r = reference[i];
    const { role, label, value, hint, headingLevel, x, y, width, height, stateFlags, traitFlags } = row;
    const expected = [role, label, value, hint, headingLevel, x, y, width, height, stateFlags, traitFlags];
    assert.deepEqual([m.role, m.label, m.value, m.hint, m.heading_level, m.x, m.y, m.width, m.height, m.state_flags, m.trait_flags], expected);
    assert.deepEqual([r.role, r.label, r.value, r.hint, r.headingLevel, r.minX, r.minY, r.maxX - r.minX, r.maxY - r.minY, r.stateFlags, r.traitFlags], expected);
    const parent = rows.findIndex(t => t.key === row.parentKey);
    assert.equal(parent, actual.findIndex(t => t.key === m.parent_key));
    assert.equal(parent, reference.findIndex(t => t.id === r.parentId));
    if (parent === -1) assert.equal(row.parentKey, null);
    assert.deepEqual(row.actions, role === 12 ? ["tap"] : []);
  }
}

for (const [label, source, path, options] of [
  ["Sky", skyBytes, "mode", { Dawn: "Dawn", Day: "Day", Night: "Night" }],
  ["tabtest", () => load("semantic/tabtest.riv"), "enumProperty", { All: "All", Parent: "Parent", Child: "Child" }],
  ["Transport", () => transport().bytes(), "vehicle", { cycle: "Bicycle", rail: "Train" }],
]) {
  test(`AOT ${label} resolves semantic taps, pointer clicks and host enum writes like both runtimes`, async () => {
    const bytes = source();
    const { info, createPlayer } = await standalone(bytes);
    const p = createPlayer();
    const [first, second, third] = Object.keys(options);
    assert.equal(info.enum.path, path);
    assert.equal(info.enum.initial, first);
    assert.deepEqual(info.enum.values.slice().sort(), Object.keys(options).sort());
    const ctx = createCanvas(info.width, info.height).getContext("2d");
    const official = new Map();
    const originalKeys = p.semanticNodes().map(n => n.key);
    let property, state;
    function inspect(frame, expected, dt) {
      p.advance(dt);
      const diff = state.drainSemanticsDiff();
      if (diff) {
        assert.deepEqual(diff.removed, []);
        for (const row of [...diff.added, ...diff.updatedSemantic, ...diff.updatedGeometry]) {
          official.set(row.id, { ...official.get(row.id), ...row });
        }
      }
      assert.equal(property.value, expected);
      assert.equal(p.vmGet(path), expected);
      assert.equal(frame.movie.vmGet(path).enum_value, expected);
      assert.deepEqual(p.semanticNodes().map(n => n.key), originalKeys);
      assert.deepEqual(p.semanticNodes().filter(n => n.stateFlags & 2).map(n => n.label), [options[expected]]);
      checkSemantics(p, frame.movie, official);
      const { clips, frames, rates, inputs, contributions } = frame.picture;
      assert.deepEqual(p.current(), { clips, frames, rates, inputs, contributions });
      p.draw(ctx);
      const pixels = ctx.getImageData(0, 0, info.width, info.height).data;
      assert.ok(Buffer.from(pixels).equals(Buffer.from(frame.pixels)), `${label} ${expected} frames ${frames}`);
    }
    const steps = [{
      update(vm, _, machine) {
        state = machine;
        state.enableSemantics();
        property = vm.enum(path);
      },
      inspect: frame => inspect(frame, first, 0),
    }];
    const route = third
      ? [first, second, second, third, third, second, first, third, first]
      : [first, second, second, first];
    for (const method of ["semantic", "pointer", "write"]) {
      for (const value of route) {
        const find = t => t.label === options[value];
        steps.push({
          update(_, movie) {
            const tab = p.semanticNodes().find(find);
            const target = movie.semanticNodes().find(find);
            if (method === "write") {
              const before = p.semanticNodes();
              property.value = value;
              movie.vmSetEnum(path, value);
              p.vmSetEnum(path, value);
              assert.equal(p.vmGet(path), value);
              assert.deepEqual(p.semanticNodes(), before);
            } else if (method === "semantic") {
              state.fireSemanticAction([...official.values()].find(find).id, 0);
              assert.equal(movie.semanticAction(target.key, "tap"), true);
              assert.equal(p.semanticAction(tab.key, "tap"), true);
            } else {
              const x = tab.x + tab.width / 2, y = tab.y + tab.height / 2;
              for (const event of ["pointerDown", "pointerUp"]) {
                state[event](x, y, 0);
                assert.equal(movie[event](x, y), event === "pointerUp");
                assert.equal(p[event](x, y), event === "pointerUp");
              }
            }
          },
          inspect: frame => inspect(frame, value, 0),
        });
      }
      const dt = method === "write" ? 7.875 : .125;
      steps.push({ dt, inspect: frame => inspect(frame, first, dt) });
    }
    assertStrictPixels(label, await compare(bytes, { machine: 0, bind: true, steps }));
    p.dispose();
  });
}

test("AOT enum keys, snapshots and pending writes stay local to each player", async () => {
  const { createPlayer, info } = await standalone(skyBytes());
  const a = createPlayer(), b = createPlayer();
  const [dawn, day, night] = a.semanticNodes();
  assert.equal(b.semanticAction(day.key, "tap"), false);
  assert.equal(a.semanticAction(day.key, "increase"), false);
  assert.equal(a.semanticAction("missing", "tap"), false);
  assert.equal(a.pointerDown(day.x, day.y), false);
  assert.equal(a.pointerUp(day.x, day.y), false);
  assert.equal(a.vmGet("missing"), null);
  assert.throws(() => a.vmSetEnum("mode", "not an option"), RangeError);
  assert.throws(() => a.vmSetEnum("another", "Day"), RangeError);
  assert.throws(() => { info.enum.values[0] = "renamed"; }, TypeError);
  day.actions.length = 0;
  assert.deepEqual(a.semanticNodes()[1].actions, ["tap"]);
  a.vmSetEnum("mode", "Day");
  assert.equal(a.vmGet("mode"), "Day");
  assert.equal(a.semanticNodes().find(n => n.stateFlags & 2).key, dawn.key);
  assert.equal(a.semanticAction(night.key, "tap"), true);
  assert.equal(a.vmGet("mode"), "Night");
  assert.equal(a.semanticNodes().find(n => n.stateFlags & 2).key, night.key);
  assert.equal(b.vmGet("mode"), "Dawn");
  a.dispose();
  assert.throws(() => a.vmGet("mode"), /disposed/);
  assert.throws(() => a.semanticNodes(), /disposed/);
  assert.throws(() => a.semanticAction(day.key, "tap"), /disposed/);
  b.dispose();
  const plain = await standalone(load("light_switch.riv"));
  const p = plain.createPlayer();
  assert.equal(plain.info.enum, undefined);
  for (const method of ["semanticAction", "semanticNodes", "vmGet", "vmSetEnum"]) {
    assert.equal(method in p, false);
  }
  p.dispose();
});

test("AOT refuses malformed models, mismatched selection keys and dynamic tab or clip geometry", async () => {
  await assert.rejects(compile(transport().bytes(), { clip: 0 }), /require their state machine/);
  await assert.rejects(compile(transport({ movingTab: true }).bytes()), /animated tab geometry/);
  await assert.rejects(compile(transport({ movingMask: true }).bytes()), /animated clipping source/);
  await assert.rejects(compile(transport({ keyedText: true }).bytes()), /unsupported record 142 KeyFrameString/);
  for (const [edit, pattern] of [
    [b => { b.records.find(r => r[0] === 445)[1][578] = "cycle"; }, /duplicate enum/],
    [b => { b.records.find(r => r[0] === 447)[1][588] = [0, 1]; }, /binding path/],
    [b => { b.records.findLast(r => r[0] === 447)[1][586] = 984; }, /binding path/],
    [b => { b.records.find(r => r[0] === 447)[1][587] = 1; }, /comparison must read/],
    [b => { b.records.findLast(r => r[0] === 447)[1][587] = 0; }, /listener must write/],
    [b => { b.records.find(r => r[0] === 669)[1][965] = 6; }, /listener|semantic/i],
    [b => { b.records.find(r => r[0] === 485)[1][653] = 0; }, /enum transition/],
    [b => { b.records.findLast(r => r[0] === 84)[1][181] = 0; }, /selection keys/],
    [b => { b.records.find(r => r[0] === 65)[1][158] = 100; }, /immediate equality/],
    [b => { b.add(529); }, /ScriptAsset/],
  ]) {
    const b = transport();
    edit(b);
    await assert.rejects(compile(b.bytes()), e => e instanceof CompileError && pattern.test(e.message));
  }
});

test("AOT invisible tab mask does not clip the moving dot", async () => {
  const board = transport();
  board.records.find(record => record[0] === 42)[1][94] = 0;
  const bytes = board.bytes();
  const { createPlayer, info } = await standalone(bytes);
  const p = createPlayer();
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  p.advance(0);
  p.draw(ctx);
  const [r, g, b, a] = ctx.getImageData(10, 100, 1, 1).data;
  assert.ok(a > 0 && g > 150 && r < 180 && b < 150,
    `expected unclipped dot at (10,100), got ${r},${g},${b},${a}`);
  p.dispose();
  assertStrictPixels("invisible tab mask",
    await compare(bytes, { machine: 0, bind: true, steps: [{}, { dt: .1 }] }));
});

function oneShotButton({ exit = 100, loop = 0, mix = 0, keys = [[0, true]] } = {}) {
  const b = new Board("One shot", 80, 64);
  const button = b.oval(0, 40, 32, 48, 48, "2B8C76");
  const semantic = b.add(668, { 5: button.id, 982: 12, 983: "Start", 987: 34 });
  b.clip("Idle", 60, [[semantic, 997, [[0, false]]]]);
  b.clip("Flash", 60, [[semantic, 997, keys]], loop);
  b.add(53, { 55: "Blink" });
  b.add(58, { 138: "start" });
  b.add(57);
  b.add(61, { 149: 0 });
  b.add(61, { 149: 1 });
  b.add(65, { 151: 0, 152: 12, 160: exit });
  b.add(62);
  b.add(65, { 151: 1, 158: mix });
  b.add(68, { 155: 0 });
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  b.add(654, { 224: button.id });
  b.add(658, { 965: 6 });
  b.add(669, { 965: 16 });
  b.add(670);
  b.add(115, { 227: 0 });
  return b;
}

test("AOT input taps and clicks leave a one-shot at its end and carry excess time once", async t => {
  const { createPlayer } = await standalone(oneShotButton().bytes());
  const p = createPlayer(), other = createPlayer();
  t.after(() => { p.dispose(); other.dispose(); });
  const [button] = p.semanticNodes();
  assert.equal(p.vmGet, undefined);
  assert.equal(other.semanticAction(button.key, "tap"), false);
  assert.equal(p.semanticAction(button.key, "tap"), true);
  p.advance(0.75);
  assert.deepEqual(p.current().clips, [1]);
  assert.equal(p.semanticNodes()[0].stateFlags & 2, 2);
  p.advance(0.25);
  assert.deepEqual(p.current().clips, [0]);
  assert.equal(p.semanticNodes()[0].stateFlags & 2, 0);
  assert.equal(p.pointerDown(40, 32), false);
  assert.equal(p.pointerUp(40, 32), true);
  p.advance(1.25);
  assert.deepEqual(p.current().clips, [0]);
  assert.deepEqual(p.current().frames, [15]);
  p.advance(0);
  assert.deepEqual(p.current().frames, [15]);
});

test("AOT rejects unmodeled input tap actions, selection changes and exit conditions", async () => {
  for (const [options, pattern] of [
    [{ exit: 50 }, /exit time/], [{ loop: 1 }, /exit time/],
    [{ mix: 10 }, /blended tap selection/], [{ keys: [[0, true], [30, false]] }, /selection keys/],
  ]) await assert.rejects(compile(oneShotButton(options).bytes()), pattern);
  const extra = oneShotButton();
  extra.add(115, { 227: 0 });
  await assert.rejects(compile(extra.bytes()), /misplaced tap listener/);
  const wrongMode = oneShotButton();
  await assert.rejects(compile(wrongMode.bytes(), { clip: 1 }), /require their state machine/);
});
