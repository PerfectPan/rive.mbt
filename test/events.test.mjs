import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { compare } from "./reference.mjs";

const STR_PROPS = new Set([4, 55, 138, 246, 248]);
const COLOR_PROPS = new Set([37, 38, 88]);
const UINT_PROPS = new Set([
  5, 23, 32, 40, 41, 48, 49, 51, 53, 56, 57, 59, 67, 68, 69, 92, 93, 94, 129, 141, 149,
  151, 152, 155, 156, 158, 160, 181, 196, 197, 198, 201, 224, 225, 227, 228,
  236, 237, 238, 245, 249, 389, 392, 393, 399, 400, 408, 468, 535, 962, 965,
  980,
]);

function encodeRiv(records) {
  const data = [82, 73, 86, 69, 7, 0, 0, 0];
  const f32 = Buffer.alloc(4);
  const uint = (n) => {
    let v = n >>> 0;
    do {
      const b = v & 127;
      v >>>= 7;
      data.push(v ? b | 128 : b);
    } while (v);
  };
  for (const [kind, props = {}] of records) {
    uint(kind);
    for (const [k, value] of Object.entries(props)) {
      if (value === undefined) continue;
      const id = Number(k);
      uint(id);
      if (STR_PROPS.has(id)) {
        const s = new TextEncoder().encode(value);
        uint(s.length);
        data.push(...s);
      } else if (UINT_PROPS.has(id)) {
        uint(value);
      } else if (COLOR_PROPS.has(id)) {
        f32.writeUInt32LE(value >>> 0);
        data.push(...f32);
      } else {
        f32.writeFloatLE(value);
        data.push(...f32);
      }
    }
    uint(0);
  }
  return Uint8Array.from(data);
}

class Builder {
  records = [];
  nextId = 0;
  constructor(name, w, h) {
    this.add(1, { 4: name, 7: w, 8: h, 236: 0 });
  }
  add(kind, props = {}) {
    this.records.push([kind, props]);
    return this.nextId++;
  }
  raw(kind, props = {}) {
    this.records.push([kind, props]);
  }
  rect(parent, x, y, w, h, argb) {
    const shape = this.add(3, { 5: parent, 13: x, 14: y });
    this.add(7, { 5: shape, 20: w, 21: h });
    const fill = this.add(20, { 5: shape });
    const color = this.add(18, { 5: fill, 37: argb });
    return { shape, color };
  }
}

function pack(boards) {
  const all = [[23, {}]];
  for (const b of boards) all.push(...b.records);
  return encodeRiv(all);
}

test("button pointer enter/exit/down/up/click and OpenURL/Audio events match official pixels", async () => {
  const b = new Builder("ButtonBoard", 200, 120);
  const bg = b.rect(0, 100, 60, 200, 120, 0xff0f172a);
  const btn = b.rect(0, 100, 60, 80, 44, 0xff2563eb);
  const evClick = b.add(128, { 4: "Pressed", 5: 0 });
  b.add(127, { 4: "Count", 5: evClick, 243: 3 });
  b.add(129, { 4: "Armed", 5: evClick, 245: 1 });
  b.add(130, { 4: "Label", 5: evClick, 246: "go" });
  const evUrl = b.add(131, { 4: "OpenDocs", 5: 0, 248: "https://example.invalid/docs", 249: 0 });
  const evAudio = b.add(407, { 4: "ClickSfx", 5: 0, 408: 12 });

  // Clip 0: Idle (blue button at x=100)
  b.raw(31, { 55: "Idle", 56: 60, 57: 60, 59: 0 });
  b.raw(25, { 51: btn.color });
  b.raw(26, { 53: 37 });
  b.raw(37, { 67: 0, 68: 0, 88: 0xff2563eb });
  // Clip 1: Hover (cyan button)
  b.raw(31, { 55: "Hover", 56: 60, 57: 60, 59: 0 });
  b.raw(25, { 51: btn.color });
  b.raw(26, { 53: 37 });
  b.raw(37, { 67: 0, 68: 0, 88: 0xff06b6d4 });
  // Clip 2: Active (emerald button shifted right)
  b.raw(31, { 55: "Active", 56: 60, 57: 60, 59: 0 });
  b.raw(25, { 51: btn.color });
  b.raw(26, { 53: 37 });
  b.raw(37, { 67: 0, 68: 0, 88: 0xff22c55e });
  b.raw(25, { 51: btn.shape });
  b.raw(26, { 53: 13 });
  b.raw(30, { 67: 0, 68: 1, 70: 100 });
  b.raw(30, { 67: 30, 68: 1, 70: 140 });

  // SM 0: inputs [0: hover(bool), 1: clicked(trigger)]
  b.raw(53, { 55: "SM" });
  b.raw(59, { 138: "hover", 141: 0 });
  b.raw(58, { 138: "clicked" });
  b.raw(57, {});
  // State 0: Idle -> Hover (hover==1) / Active (clicked)
  b.raw(61, { 149: 0 });
  b.raw(65, { 151: 1 });
  b.raw(71, { 155: 0, 156: 0 });
  b.raw(65, { 151: 2 });
  b.raw(68, { 155: 1 });
  // State 1: Hover -> Idle (hover==0) / Active (clicked)
  b.raw(61, { 149: 1 });
  b.raw(65, { 151: 0 });
  b.raw(71, { 155: 0, 156: 1 });
  b.raw(65, { 151: 2 });
  b.raw(68, { 155: 1 });
  b.raw(169, { 392: evAudio, 393: 0 }); // transition fires ClickSfx
  // State 2: Active (atStart fires OpenDocs)
  b.raw(61, { 149: 2 });
  b.raw(169, { 392: evUrl, 393: 0 });
  b.raw(62, {});
  b.raw(63, {});
  b.raw(65, { 151: 0 });
  b.raw(64, {});

  // Listeners on btn.shape: enter -> hover=1, exit -> hover=0, click -> fire Pressed + trigger clicked
  b.raw(114, { 224: btn.shape, 225: 0 });
  b.raw(117, { 227: 0, 228: 1 });
  b.raw(114, { 224: btn.shape, 225: 1 });
  b.raw(117, { 227: 0, 228: 0 });
  b.raw(114, { 224: btn.shape, 225: 6 });
  b.raw(168, { 389: evClick });
  b.raw(115, { 227: 1 });

  const bytes = pack([b]);
  assert.ok(bg.shape >= 1);
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, -1, 0);
  assert.deepEqual(m.picture().clips, [0]);

  // Hover enter/exit
  assert.equal(m.pointerMove(10, 10), false);
  assert.deepEqual(m.picture().clips, [0]);
  assert.equal(m.pointerMove(100, 60), true);
  assert.deepEqual(m.picture().clips, [1]);
  assert.equal(m.pointerMove(10, 10), true);
  assert.deepEqual(m.picture().clips, [0]);

  // Re-enter and click
  m.pointerMove(100, 60);
  m.pointerDown(100, 60);
  m.pointerUp(100, 60);
  assert.deepEqual(m.picture().clips, [2]);
  // Ordered queue: Pressed (listener), OpenDocs (state atStart), ClickSfx (transition atStart)
  const evs = m.events();
  assert.deepEqual(evs.map((e) => [e.name, e.kind]), [
    ["Pressed", "general"],
    ["OpenDocs", "open_url"],
    ["ClickSfx", "audio"],
  ]);
  assert.equal(evs[1].url, "https://example.invalid/docs");
  assert.equal(evs[2].asset_id, 12);
  // Repeated picture() does not re-trigger or clear
  m.picture();
  assert.equal(m.events().length, 3);
  // takeEvents() drains once
  assert.equal(m.takeEvents().length, 3);
  assert.equal(m.events().length, 0);

  // Pixel parity with official runtime across hover & click input states
  const results = await compare(bytes, {
    machine: 0,
    steps: [{}, { dt: 0.1, input: [0, 1] }, { dt: 0.1, input: [1, 1] }, { dt: 0.25 }, { dt: 0.3 }],
  });
  for (const [i, r] of results.entries()) {
    assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ i, ...r }));
  }
});

test("time-triggered NestedTrigger 122 drives child state machine and matches official pixels", async () => {
  // Child board: rect moves from x=30 to x=130 when trigger 0 fires, and reports event "ChildMoved".
  const child = new Builder("Child", 160, 100);
  child.rect(0, 80, 50, 160, 100, 0xff1e293b);
  const dot = child.rect(0, 30, 50, 32, 32, 0xff38bdf8);
  const childEv = child.add(128, { 4: "ChildMoved", 5: 0 });
  child.raw(31, { 55: "Rest", 56: 60, 57: 60, 59: 0 });
  child.raw(25, { 51: dot.shape });
  child.raw(26, { 53: 13 });
  child.raw(30, { 67: 0, 68: 0, 70: 30 });
  child.raw(31, { 55: "Slide", 56: 60, 57: 60, 59: 0 });
  child.raw(25, { 51: dot.shape });
  child.raw(26, { 53: 13 });
  child.raw(30, { 67: 0, 68: 1, 70: 30 });
  child.raw(30, { 67: 30, 68: 1, 70: 130 });
  child.raw(53, { 55: "ChildSM" });
  child.raw(58, { 138: "Go" });
  child.raw(57, {});
  child.raw(61, { 149: 0 });
  child.raw(65, { 151: 1 });
  child.raw(68, { 155: 0 });
  child.raw(61, { 149: 1 });
  child.raw(169, { 392: childEv, 393: 0 });
  child.raw(62, {});
  child.raw(63, {});
  child.raw(65, { 151: 0 });
  child.raw(64, {});

  // Parent board: nests Child ("Sub"), NestedTrigger 122 fired at frame 15 (0.25s),
  // plus event listener on Sub/ChildMoved setting parent bool input 0 = 1.
  const host = new Builder("Host", 200, 140);
  host.rect(0, 100, 70, 200, 140, 0xfff8fafc);
  const sub = host.add(92, { 4: "Sub", 5: 0, 13: 20, 14: 20, 197: 1 });
  const nsm = host.add(95, { 5: sub, 198: 0 });
  const ntrig = host.add(122, { 4: "FireChild", 5: nsm, 237: 0 });
  host.raw(31, { 55: "Drive", 56: 60, 57: 60, 59: 0 });
  host.raw(25, { 51: ntrig });
  host.raw(26, { 53: 401 });
  host.raw(171, { 67: 15 });
  host.raw(53, { 55: "HostSM" });
  host.raw(59, { 138: "ack", 141: 0 });
  host.raw(57, {});
  host.raw(61, { 149: 0 });
  host.raw(62, {});
  host.raw(63, {});
  host.raw(65, { 151: 0 });
  host.raw(64, {});
  host.raw(114, { 224: sub, 225: 5, 399: childEv });
  host.raw(117, { 227: 0, 228: 1 });

  const bytes = pack([host, child]);
  const m = new Movie(bytes);
  assert.deepEqual(m.info.boards[0].warnings, []);
  m.select(0, -1, 0);
  assert.deepEqual(m.picture().inputs, [0]);

  m.picture(0.2);
  assert.equal(m.events().length, 0);
  assert.deepEqual(m.picture().inputs, [0]);

  m.picture(0.1);
  const evs = m.events();
  assert.equal(evs.length, 1);
  assert.equal(evs[0].name, "ChildMoved");
  assert.equal(evs[0].artboard, "Child");
  assert.equal(evs[0].source_path, "Sub");
  assert.deepEqual(m.picture().inputs, [1]);

  // Seek across frame 15 does not replay ChildMoved.
  m.picture(0.5, true);
  assert.equal(m.events().length, 0);

  // Pixel comparison against pinned official runtime
  const results = await compare(bytes, {
    machine: 0,
    steps: [{}, { dt: 0.2 }, { dt: 0.1 }, { dt: 0.25 }, { dt: 0.3 }],
  });
  for (const [i, r] of results.entries()) {
    assert.ok(r.mean < 0.12 && r.fraction < 0.003, JSON.stringify({ i, ...r }));
  }
});

test("bad event references and invalid nested paths fail safely without crashing", () => {
  const b = new Builder("Safe", 100, 100);
  const btn = b.rect(0, 50, 50, 40, 40, 0xffef4444);
  b.raw(31, { 55: "Idle", 56: 60, 57: 60, 59: 0 });
  b.raw(53, { 55: "SM" });
  b.raw(57, {});
  b.raw(61, { 149: 0 });
  b.raw(169, { 392: 999, 393: 0 }); // out-of-range eventId
  b.raw(62, {});
  b.raw(63, {});
  b.raw(65, { 151: 0 });
  b.raw(64, {});
  b.raw(114, { 224: btn.shape, 225: 2 });
  b.raw(168, { 389: 999 }); // out-of-range eventId

  const m = new Movie(pack([b]));
  m.select(0, -1, 0);
  assert.equal(m.events().length, 0);
  m.pointerDown(50, 50);
  assert.equal(m.events().length, 0);
  assert.equal(m.nestedInput("NoSuch/Path", "X"), null);
  assert.throws(() => m.setNestedInput("NoSuch", "X", 1), /unknown nested/);
  assert.throws(() => m.fireNestedTrigger("NoSuch", "X"), /unknown nested/);
});

test("a group mask blocks pointer listeners on the obscured part of a shape", () => {
  const b = new Builder("Clipped", 200, 100);
  const mask = b.rect(0, 50, 50, 70, 90, 0);
  const group = b.add(2, { 5: 0 });
  b.add(42, { 5: group, 92: mask.shape, 94: 1 });
  const button = b.rect(group, 100, 50, 180, 90, 0xffd14312);
  const event = b.add(128, { 4: "Visible", 5: 0 });
  b.raw(31, { 55: "Rest", 56: 60, 57: 60 });
  b.raw(53, { 55: "Controls" });
  b.raw(57);
  b.raw(61, { 149: 0 });
  b.raw(62);
  b.raw(63);
  b.raw(65, { 151: 0 });
  b.raw(64);
  b.raw(114, { 224: button.shape, 225: 2 });
  b.raw(168, { 389: event });
  const m = new Movie(pack([b]));
  m.select(0, -1, 0);
  m.pointerDown(150, 50);
  assert.deepEqual(m.takeEvents(), []);
  m.pointerUp(150, 50);
  m.pointerDown(50, 50);
  assert.deepEqual(m.takeEvents().map((e) => e.name), ["Visible"]);
  m.dispose();
});

test("capture observes a press from the artboard towards the target before normal handling", () => {
  for (const multi of [false, true]) {
    for (const order of [[1, 2], [2, 1, 0], [3, 2, 1, 0]]) {
      const b = new Builder("Press", 180, 120);
      const group = b.add(2, { 4: "Host", 5: 0, 13: 40, 14: 40 });
      const { shape } = b.rect(group, 20, 20, 40, 40, 0xff00aacc);
      const targets = [0, group, shape, shape];
      b.raw(53, { 55: "Press" });
      for (const name of ["Root", "Group", "Target", "Last"]) b.raw(56, { 138: name, 140: 0 });
      b.raw(57);
      b.raw(63);
      for (const id of order) {
        const listener = { 224: targets[id], 535: id === 3 ? 0 : 1 };
        if (multi) {
          b.raw(654, listener);
          b.raw(658, { 965: 2 });
        } else {
          b.raw(114, { ...listener, 225: 2 });
        }
        b.raw(118, { 227: id, 229: id + 1 });
        b.raw(118, { 227: 3, 229: id + 1 });
      }
      const m = new Movie(pack([b]));
      try {
        m.select(0, -1, 0);
        m.picture(0);
        assert.equal(m.pointerDown(60, 60), true);
        assert.deepEqual(m.picture(0.016).inputs, [order.includes(0) ? 1 : 0, 2, 3, order.includes(3) ? 4 : 3]);
      } finally {
        m.dispose();
      }
    }
  }
});
