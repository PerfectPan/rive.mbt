import assert from "node:assert/strict";
import { createCanvas } from "@napi-rs/canvas";
import { drawFrame } from "../../packages/host/canvas.mjs";
import { Movie } from "../../packages/host/runtime.mjs";

const follower = { X: 13, Y: 14 };
const paths = { Deep: "Card/Deep" };

function field(m, key) {
  if (key === "scroll") return m.componentProp("Scroll", 759, "TiledStrip");
  const dot = key.lastIndexOf(".");
  const name = dot < 0 ? key : key.slice(dot + 1);
  const owner = dot < 0 ? "" : key.slice(0, dot);
  const path = paths[owner] ?? owner;
  if (name in follower) return m.componentProp("Follower", follower[name], path);
  if (path === "") {
    return m.picture().inputs[m.machine.inputs.findIndex((i) => i.name === name)];
  }
  return m.nestedInput(path, name);
}

function scene(bytes, check) {
  const m = new Movie(bytes);
  try {
    m.select(0, -1, 0);
    m.picture(0);
    check(m);
  } finally {
    m.dispose();
  }
}

// Each step is an input and the fields it sets. A field keeps the value an
// earlier step gave it, zero to begin with, until a step names it again. The
// values are the official runtime's, which maps in single precision.
function gesture(bytes, name, steps) {
  scene(bytes, (m) => {
    const keys = [...new Set(steps.flatMap(([, , fields]) => Object.keys(fields)))];
    const expected = Object.fromEntries(keys.map((key) => [key, 0]));
    for (const [action, args, fields] of steps) {
      if (action === "tick") m.picture(0);
      else m[action](...args);
      Object.assign(expected, fields);
      for (const key of keys) {
        const actual = field(m, key);
        const wanted = expected[key];
        assert.ok(Number.isFinite(actual) && Math.abs(actual - wanted) <= 0.002,
          `${name}: ${action}(${args.join(", ")}) ${key}: expected ${wanted}, got ${actual}`);
      }
    }
  });
}

export function verifyDrawing(load) {
  scene(load("nested_mesh_pointers.riv"), m => {
    const frame = m.picture();
    // The Web Canvas reference falls back to undeformed vectors. Sample
    // inside each region using the native nested_mesh_pointer_test geometry.
    const ctx = createCanvas(600, 550).getContext("2d");
    drawFrame(ctx, m.board, frame);
    const left = [95, 189, 178, 255], right = [224, 79, 79, 255];
    const clear = [0, 0, 0, 0];
    for (const [x, y, expected] of [
      [130, 100, left], [155, 80, right], [110, 140, clear],
      [231, 140, [242, 193, 78, 255]], // Deep inside the skewed card
      [260, 60, left], [300, 100, clear], [410, 60, clear],
      [137, 300, left], [162, 300, right], [187, 300, left],
      [500, 300, [32, 36, 43, 255]], // HostPad through the hole
    ]) {
      assert.deepEqual([...ctx.getImageData(x, y, 1, 1).data], expected, [x, y].join(", "));
    }
    assert.equal(frame.draws.filter(d => d.surface).length, 5);
    assert.deepEqual(m.board.warnings, []);
  });
}

export function verifyPresses(load) {
  const bytes = load("nested_mesh_pointers.riv");
  // Inner (30, 50), Left. Undeformed this would be Inner (80, 50), Right.
  gesture(bytes, "pointers follow a nested artboard's mesh", [
    ["pointerDown", [130, 100], { "Card.Left": 1, "Card.Right": 0 }],
    ["pointerUp", [130, 100], {}],
    // Inner (60, 90), Right. Undeformed this would miss Inner altogether.
    ["pointerDown", [200, 140], { "Card.Right": 1 }],
    ["pointerUp", [200, 140], {}],
  ]);
  // Left of the skewed shape. Undeformed this would be Inner (60, 90).
  gesture(bytes, "a pointer past a nested mesh's edge hits nothing", [
    ["pointerDown", [110, 140], { "Card.Left": 0, "Card.Right": 0 }],
    ["pointerUp", [110, 140], {}],
  ]);
  gesture(bytes, "a hidden N-slice patch is a hole for pointers", [
    ["pointerDown", [300, 100], { "Sliced.Left": 0, "Sliced.Right": 0 }],
    ["pointerUp", [300, 100], {}],
    ["pointerDown", [260, 60], { "Sliced.Left": 1 }],
    ["pointerUp", [260, 60], {}],
  ]);
  // Undeformed, these are Inner (50, 50) over Right and (10, 10) over Left.
  gesture(bytes, "an N-slice with every patch hidden takes no pointers", [
    ["pointerDown", [450, 100], { "Hollow.Left": 0, "Hollow.Right": 0 }],
    ["pointerUp", [450, 100], {}],
    ["pointerDown", [410, 60], {}],
    ["pointerUp", [410, 60], {}],
  ]);
  // The native tile steps put x = 150 exactly on the shared edge. The
  // other four land a few float ulps beyond the left shape's bounds.
  for (const x of [100, 150, 200, 250, 300]) {
    scene(bytes, m => {
      m.pointerDown(x, 300);
      assert.equal(m.nestedInput("Tiled", "Right"), 1);
      assert.equal(m.nestedInput("Tiled", "Left"), Number(x === 150));
    });
  }
  scene(bytes, (m) => {
    for (const [x, y] of [[110, 140], [300, 100], [450, 100], [410, 60]]) {
      assert.equal(m.pointerDown(x, y), false, `press at ${[x, y]}`);
      m.pointerUp(x, y);
    }
  });
}

export function verifyDrags(load) {
  const bytes = load("nested_mesh_pointers.riv");
  gesture(bytes, "a drag keeps following the pointer past a nested mesh's edge", [
    ["pointerDown", [130, 100], { "Card.Left": 1, "Card.Exited": 0 }],
    ["pointerMove", [140, 100], { "Card.X": 40, "Card.Y": 50 }],
    // Off the mesh: hover unwinds, the drag follows the skew extended past
    // its edge, to Inner (-30, 90).
    ["pointerMove", [110, 140], { "Card.Exited": 1, "Card.X": -30, "Card.Y": 90 }],
    ["tick", [], {}],
    ["pointerUp", [110, 140], {}],
    ["tick", [], {}],
  ]);
  // A cancelled pointer and one that leaves both end the drag and unwind
  // hover. The bridge has no cancel, so this is the pointer leaving.
  gesture(bytes, "the pointer leaving stops a drag inside a nested mesh", [
    ["pointerDown", [130, 100], { "Card.Left": 1, "Card.Exited": 0 }],
    ["pointerMove", [140, 100], { "Card.X": 40, "Card.Y": 50 }],
    ["pointerExit", [140, 100], { "Card.Exited": 1 }],
    ["tick", [], {}],
    ["pointerMove", [135, 100], {}],
  ]);
  // Card's miss reaches Deep as a miss: its drag keeps going, and it exits.
  gesture(bytes, "a drag in an artboard nested in a meshed one survives the mesh's edge", [
    ["pointerDown", [230, 140], { "Card.Right": 1, "Deep.Exited": 0 }],
    ["pointerMove", [231, 140], { "Card.RightMoved": 1, "Deep.X": 11, "Deep.Y": 10 }],
    ["pointerMove", [245, 140], { "Deep.Exited": 1, "Deep.X": 25, "Deep.Y": 10 }],
    ["pointerUp", [245, 140], {}],
    ["tick", [], {}],
  ]);
  // Into the hole at Inner (60, 50), over Right: nothing there is reached.
  gesture(bytes, "ending a drag in an N-slice hole reaches nothing there", [
    ["pointerDown", [260, 100], { "Sliced.Left": 1, "Sliced.RightMoved": 0 }],
    ["pointerMove", [310, 100], { "Sliced.X": 60, "Sliced.Y": 50 }],
    ["pointerUp", [310, 100], {}],
    ["tick", [], {}],
    // Right listens where it is drawn, in the ring at Inner (60, 10).
    ["pointerMove", [310, 60], { "Sliced.RightMoved": 1 }],
  ]);
  // A drag of Host's own turns Holed's Inner off, and its end turns it back
  // on. Released over the hidden center patch, that end misses there too.
  gesture(bytes, "a host's drag ending over an N-slice hole reaches nothing there", [
    ["pointerDown", [430, 300], { "HostDragged": 0, "Holed.RightMoved": 0 }],
    ["pointerMove", [440, 300], { "HostDragged": 1 }],
    ["pointerMove", [510, 300], {}],
    ["pointerUp", [510, 300], {}],
    ["tick", [], {}],
    ["pointerMove", [510, 260], { "Holed.RightMoved": 1 }],
  ]);
  // A first drag step into the hole: the pad is still under the pointer in
  // the hole's left half, so its exit is owed as the drag starts. Off the pad
  // in the middle of the hole, the pointer has already left the pad.
  const entered = { "Sliced.Left": 1, "Sliced.Exited": 0 };
  gesture(bytes, "a drag's first step into a hole's left half owes the pad's exit", [
    ["pointerDown", [260, 100], entered],
    ["pointerMove", [283, 100], { "Sliced.Exited": 1, "Sliced.X": 33, "Sliced.Y": 50 }],
  ]);
  gesture(bytes, "a drag's first step to a hole's middle leaves the pad already", [
    ["pointerDown", [260, 100], entered],
    ["pointerMove", [310, 100], { "Sliced.X": 60, "Sliced.Y": 50 }],
    ["tick", [], {}],
  ]);
  gesture(bytes, "a drag leaving the pad for a hole owes its exit", [
    ["pointerDown", [260, 100], entered],
    ["pointerMove", [270, 100], { "Sliced.X": 20, "Sliced.Y": 50 }],
    ["pointerMove", [283, 100], { "Sliced.Exited": 1, "Sliced.X": 33 }],
  ]);
  gesture(bytes, "a drag on from a hole keeps following the pointer", [
    ["pointerDown", [275, 100], entered],
    ["pointerMove", [283, 100], { "Sliced.Exited": 1, "Sliced.X": 33, "Sliced.Y": 50 }],
    ["pointerMove", [315, 100], { "Sliced.X": 65 }],
    ["pointerUp", [315, 100], {}],
    ["tick", [], {}],
    ["pointerMove", [317, 100], {}],
  ]);
  // Crossing onto another copy of Inner changes the local coordinate.
  gesture(bytes, "a repeated N-slice tile maps back to the pointer's own tile", [
    ["pointerDown", [89, 300], { "Tiled.Left": 1, "Tiled.Exited": 0 }],
    ["pointerMove", [100, 300], { "Tiled.RightMoved": 1, "Tiled.X": 50, "Tiled.Y": 50 }],
    ["pointerMove", [119, 300], { "Tiled.X": 69 }],
    ["pointerMove", [148, 300], { "Tiled.X": 48 }],
    ["pointerUp", [148, 300], {}],
    ["tick", [], {}],
  ]);
  gesture(bytes, "a drag returns from past a nested mesh's edge", [
    ["pointerDown", [130, 100], { "Card.Left": 1, "Card.Exited": 0 }],
    // Inner (52, 50) is off Left; its exit is still owed, so the drag start
    // does not report it.
    ["pointerMove", [152, 100], { "Card.RightMoved": 1, "Card.X": 52, "Card.Y": 50 }],
    ["pointerMove", [110, 140], { "Card.X": -30, "Card.Y": 90 }],
    ["pointerMove", [142, 103], { "Card.X": 39, "Card.Y": 53 }],
    ["pointerMove", [180, 125], { "Card.Exited": 1, "Card.X": 55, "Card.Y": 75 }],
    ["pointerUp", [180, 125], {}],
    ["tick", [], {}],
  ]);
}

export function verifyWheel(load) {
  const bytes = load("nested_mesh_pointers.riv");
  // A delta maps through the tile under the pointer. Where this one would end
  // is in the tile before, so mapping that point would run the strip backwards.
  gesture(bytes, "a scroll over a repeated N-slice tile keeps its direction", [
    ["scroll", [137.5, 450, -40, 0], { scroll: -40 }],
    ["tick", [], {}],
    ["scroll", [162.5, 450, -45, 0], { scroll: -85 }],
    ["scroll", [195, 450, 30, 0], { scroll: -55 }],
    ["scroll", [220, 450, -60, 0], { scroll: -115 }],
    ["tick", [], {}],
  ]);
  scene(bytes, (m) => {
    // Past the mesh's edge nothing is drawn to start a gesture on.
    assert.equal(m.scroll(137.5, 380, -40, 0), false);
    assert.equal(field(m, "scroll"), 0);
  });
}

// A listener's name is its last property, so its property list ends right
// after it. Key 535, the phase, set to 1 there turns a down listener into a
// capture one.
function captureListener(bytes, name) {
  const label = Buffer.from(name);
  const at = bytes.indexOf(label);
  assert.ok(at > 0 && bytes.indexOf(label, at + 1) < 0, `one listener named ${name}`);
  const end = at + label.length;
  assert.equal(bytes[end], 0, `${name} ends its property list`);
  const copy = new Uint8Array(bytes.length + 3);
  copy.set(bytes.subarray(0, end));
  copy.set([0x97, 0x04, 0x01], end);
  copy.set(bytes.subarray(end), end + 3);
  return copy;
}

export function verifyCapture(load) {
  const bytes = load("nested_mesh_pointers.riv");
  // Only a down listener can capture, so the same edit on a drag listener is
  // rejected: it reached the listener's phase.
  scene(captureListener(bytes, "LeftDrag"), (m) => {
    assert.ok(m.info.boards[1].warnings.includes("Listener"));
  });
  const capture = captureListener(bytes, "LeftDown");
  scene(capture, (m) => assert.deepEqual(m.info.boards[1].warnings, []));
  gesture(capture, "a capture listener off a nested mesh sees the pointer leave", [
    // In Sliced's hidden center, over Inner (40, 50), Left.
    ["pointerDown", [290, 100], { "Sliced.Left": 0 }],
    ["pointerUp", [290, 100], {}],
    ["tick", [], {}],
    ["pointerDown", [260, 60], { "Sliced.Left": 1 }],
    ["pointerUp", [260, 60], {}],
    ["tick", [], {}],
  ]);
  gesture(capture, "a capture listener on an undrawn mesh does not fire", [
    ["pointerDown", [410, 60], { "Hollow.Left": 0 }],
    ["pointerUp", [410, 60], {}],
    ["tick", [], {}],
  ]);
  // Where the artboard is drawn the capture listener fires as before.
  gesture(capture, "a capture listener fires through a nested mesh", [
    ["pointerDown", [130, 100], { "Card.Left": 1 }],
    ["pointerUp", [130, 100], {}],
  ]);
}
