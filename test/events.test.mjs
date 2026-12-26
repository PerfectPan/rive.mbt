import test from "node:test";
import assert from "node:assert/strict";
import { Movie } from "../packages/host/runtime.mjs";
import { packRecords } from "./riv-writer.mjs";
import { compare } from "./reference.mjs";
import { validPixels } from "./rig-helpers.mjs";
import { opened } from "./movie-scope.mjs";
import { addClip, finishLayer, RecordBoard } from "./record-board.mjs";

test("button pointer enter/exit/down/up/click and OpenURL/Audio events match official pixels", async () => {
  const b = new RecordBoard("ButtonBoard", 200, 120, { 236: 0 });
  const bg = b.rect(0, 100, 60, 200, 120, 0xff0f172a);
  const btn = b.rect(0, 100, 60, 80, 44, 0xff2563eb);
  const evClick = b.add(128, { 4: "Pressed", 5: 0 });
  b.add(127, { 4: "Count", 5: evClick, 243: 3 });
  b.add(129, { 4: "Armed", 5: evClick, 245: 1 });
  b.add(130, { 4: "Label", 5: evClick, 246: "go" });
  const evUrl = b.add(131, { 4: "OpenDocs", 5: 0, 248: "https://example.invalid/docs", 249: 0 });
  const evAudio = b.add(407, { 4: "ClickSfx", 5: 0, 408: 12 });

  // Clips: Idle blue at x=100, Hover cyan, Active emerald shifted right.
  addClip(b, "Idle", 60, [[btn.color, 37, [[0, 0xff2563eb, 0]]]], 0);
  addClip(b, "Hover", 60, [[btn.color, 37, [[0, 0xff06b6d4, 0]]]], 0);
  addClip(b, "Active", 60, [
    [btn.color, 37, [[0, 0xff22c55e, 0]]],
    [btn.id, 13, [[0, 100], [30, 140]]],
  ], 0);

  // SM 0: inputs [0: hover(bool), 1: clicked(trigger)]
  b.add(53, { 55: "SM" });
  b.add(59, { 138: "hover", 141: 0 });
  b.add(58, { 138: "clicked" });
  b.add(57, {});
  // State 0: Idle -> Hover (hover==1) / Active (clicked)
  b.add(61, { 149: 0 });
  b.add(65, { 151: 1 });
  b.add(71, { 155: 0, 156: 0 });
  b.add(65, { 151: 2 });
  b.add(68, { 155: 1 });
  // State 1: Hover -> Idle (hover==0) / Active (clicked)
  b.add(61, { 149: 1 });
  b.add(65, { 151: 0 });
  b.add(71, { 155: 0, 156: 1 });
  b.add(65, { 151: 2 });
  b.add(68, { 155: 1 });
  b.add(169, { 392: evAudio, 393: 0 }); // transition fires ClickSfx
  // State 2: Active (atStart fires OpenDocs)
  b.add(61, { 149: 2 });
  b.add(169, { 392: evUrl, 393: 0 });
  finishLayer(b);

  // Listeners on btn.id: enter -> hover=1, exit -> hover=0, click -> fire Pressed + trigger clicked
  b.add(114, { 224: btn.id, 225: 0 });
  b.add(117, { 227: 0, 228: 1 });
  b.add(114, { 224: btn.id, 225: 1 });
  b.add(117, { 227: 0, 228: 0 });
  b.add(114, { 224: btn.id, 225: 6 });
  b.add(168, { 389: evClick });
  b.add(115, { 227: 1 });

  const bytes = packRecords([b]);
  assert.ok(bg.id >= 1);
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
  validPixels(results);
});

test("time-triggered NestedTrigger 122 drives child state machine and matches official pixels", async () => {
  // Child board: rect moves from x=30 to x=130 when trigger 0 fires, and reports event "ChildMoved".
  const child = new RecordBoard("Child", 160, 100, { 236: 0 });
  child.rect(0, 80, 50, 160, 100, 0xff1e293b);
  const dot = child.rect(0, 30, 50, 32, 32, 0xff38bdf8);
  const childEv = child.add(128, { 4: "ChildMoved", 5: 0 });
  addClip(child, "Rest", 60, [[dot.id, 13, [[0, 30, 0]]]], 0);
  addClip(child, "Slide", 60, [[dot.id, 13, [[0, 30], [30, 130]]]], 0);
  child.add(53, { 55: "ChildSM" });
  child.add(58, { 138: "Go" });
  child.add(57, {});
  child.add(61, { 149: 0 });
  child.add(65, { 151: 1 });
  child.add(68, { 155: 0 });
  child.add(61, { 149: 1 });
  child.add(169, { 392: childEv, 393: 0 });
  finishLayer(child);

  // Parent board: nests Child ("Sub"), NestedTrigger 122 fired at frame 15 (0.25s),
  // plus event listener on Sub/ChildMoved setting parent bool input 0 = 1.
  const host = new RecordBoard("Host", 200, 140, { 236: 0 });
  host.rect(0, 100, 70, 200, 140, 0xfff8fafc);
  const sub = host.add(92, { 4: "Sub", 5: 0, 13: 20, 14: 20, 197: 1 });
  const nsm = host.add(95, { 5: sub, 198: 0 });
  const ntrig = host.add(122, { 4: "FireChild", 5: nsm, 237: 0 });
  host.add(31, { 55: "Drive", 56: 60, 57: 60, 59: 0 });
  host.add(25, { 51: ntrig });
  host.add(26, { 53: 401 });
  host.add(171, { 67: 15 });
  host.add(53, { 55: "HostSM" });
  host.add(59, { 138: "ack", 141: 0 });
  host.add(57, {});
  host.add(61, { 149: 0 });
  finishLayer(host);
  host.add(114, { 224: sub, 225: 5, 399: childEv });
  host.add(117, { 227: 0, 228: 1 });

  const bytes = packRecords([host, child]);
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
  validPixels(results);
});

test("bad event references and invalid nested paths fail safely without crashing", () => {
  const b = new RecordBoard("Safe", 100, 100, { 236: 0 });
  const btn = b.rect(0, 50, 50, 40, 40, 0xffef4444);
  b.add(31, { 55: "Idle", 56: 60, 57: 60, 59: 0 });
  b.add(53, { 55: "SM" });
  b.add(57, {});
  b.add(61, { 149: 0 });
  b.add(169, { 392: 999, 393: 0 }); // out-of-range eventId
  finishLayer(b);
  b.add(114, { 224: btn.id, 225: 2 });
  b.add(168, { 389: 999 }); // out-of-range eventId

  const m = new Movie(packRecords([b]));
  m.select(0, -1, 0);
  assert.equal(m.events().length, 0);
  m.pointerDown(50, 50);
  assert.equal(m.events().length, 0);
  assert.equal(m.nestedInput("NoSuch/Path", "X"), null);
  assert.throws(() => m.setNestedInput("NoSuch", "X", 1), /unknown nested/);
  assert.throws(() => m.fireNestedTrigger("NoSuch", "X"), /unknown nested/);
});

test("a group mask blocks pointer listeners on the obscured part of a shape", () => {
  const b = new RecordBoard("Clipped", 200, 100, { 236: 0 });
  const mask = b.rect(0, 50, 50, 70, 90, 0);
  const group = b.add(2, { 5: 0 });
  b.add(42, { 5: group, 92: mask.id, 94: 1 });
  const button = b.rect(group, 100, 50, 180, 90, 0xffd14312);
  const event = b.add(128, { 4: "Visible", 5: 0 });
  b.add(31, { 55: "Rest", 56: 60, 57: 60 });
  b.add(53, { 55: "Controls" });
  b.add(57);
  b.add(61, { 149: 0 });
  finishLayer(b);
  b.add(114, { 224: button.id, 225: 2 });
  b.add(168, { 389: event });
  const m = new Movie(packRecords([b]));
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
      const b = new RecordBoard("Press", 180, 120, { 236: 0 });
      const group = b.add(2, { 4: "Host", 5: 0, 13: 40, 14: 40 });
      const { id: shape } = b.rect(group, 20, 20, 40, 40, 0xff00aacc);
      const targets = [0, group, shape, shape];
      b.add(53, { 55: "Press" });
      for (const name of ["Root", "Group", "Target", "Last"]) b.add(56, { 138: name, 140: 0 });
      b.add(57);
      b.add(63);
      for (const id of order) {
        const listener = { 224: targets[id], 535: id === 3 ? 0 : 1 };
        if (multi) {
          b.add(654, listener);
          b.add(658, { 965: 2 });
        } else {
          b.add(114, { ...listener, 225: 2 });
        }
        b.add(118, { 227: id, 229: id + 1 });
        b.add(118, { 227: 3, 229: id + 1 });
      }
      using m = opened(packRecords([b]), 0, -1, 0);
      m.picture(0);
      assert.equal(m.pointerDown(60, 60), true);
      assert.deepEqual(m.picture(0.016).inputs, [order.includes(0) ? 1 : 0, 2, 3, order.includes(3) ? 4 : 3]);
    }
  }
});
