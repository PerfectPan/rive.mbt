// 铸造车间 (Ember Foundry): AOT-friendly mechanical foundry with a numeric
// speed input, on-art ignition/shutdown buttons, press, gears, conveyor,
// furnace, crucible pour, bird casting, steam, sparks and a cold night window.
import { Board, rgb } from "./format.mjs";
import { TAU, compactWave as wave, spin as fullSpin, sparkle, clampOpacity, ringAt } from "./featured-kit.mjs";

const D = 480;
const spin = (d, turns, start = 0) => {
  if (turns === 0) return [[0, start]];
  return fullSpin(d, turns, start, 2);
};

function gearPath(teeth, outer, inner) {
  const pts = [];
  for (let i = 0; i < teeth; i++) {
    const a0 = (i / teeth) * TAU;
    const a1 = a0 + TAU / teeth * 0.26;
    const a2 = a0 + TAU / teeth * 0.5;
    const a3 = a0 + TAU / teeth * 0.76;
    pts.push([Math.cos(a0) * outer, Math.sin(a0) * outer]);
    pts.push([Math.cos(a1) * outer, Math.sin(a1) * outer]);
    pts.push([Math.cos(a2) * inner, Math.sin(a2) * inner]);
    pts.push([Math.cos(a3) * inner, Math.sin(a3) * inner]);
  }
  return pts;
}

export function foundryBytes() {
  const b = new Board("Ember Foundry", 800, 480);
  const states = [[], [], [], []]; // Off, Low, Mid, High
  const push = (si, id, prop, keys) => states[si].push([id, prop, keys]);
  const poseAll = (id, prop, values) => {
    for (let si = 0; si < 4; si++) push(si, id, prop, [[0, values[si]]]);
  };
  const waveAll = (id, prop, bases, amps, cycles, phase = 0, steps = 16) => {
    for (let si = 0; si < 4; si++) {
      push(si, id, prop, wave(D, bases[si], amps[si], cycles[si], phase, steps));
    }
  };

  // ---------- front controls: ignite, stop and speed gauge ----------
  const igniteCx = 540, stopCx = 640, gaugeCx = 752, ctrlCy = 412;
  // Rune icons sit in front of their button fills.
  const igniteIcon = b.group("Ignite rune", igniteCx, ctrlCy);
  b.path(igniteIcon, "FFF2D2", [
    [2, -17], [-10, -2, -13, 7, -8, 13], [-4, 18, 7, 17, 11, 9],
    [15, 1, 11, -10, 5, -8], [4, -3, 3, -11, 2, -17],
  ]);
  b.path(igniteIcon, "FFD58A", [[2, 2], [-3, 8], [0, 13], [4, 10], [3, 5]], 0, { 18: 0.75 });
  const stopIcon = b.group("Stop rune", stopCx, ctrlCy);
  b.rect(stopIcon, 0, 0, 18, 18, 4, "FFF2D2");
  b.rect(stopIcon, 0, 0, 8, 8, 2, "1B1418");

  const ignite = b.oval(0, igniteCx, ctrlCy, 78, 78, "382426", { 4: "Ignite lever" });
  const stop = b.oval(0, stopCx, ctrlCy, 78, 78, "2B3944", { 4: "Stop lever" });
  const igniteRing = ringAt(b, 0, igniteCx, ctrlCy, 92, "C99C62", 4.5);
  const stopRing = ringAt(b, 0, stopCx, ctrlCy, 92, "B58C5C", 4.5);
  ringAt(b, 0, igniteCx, ctrlCy, 82, "6E5338", 1.8);
  ringAt(b, 0, stopCx, ctrlCy, 82, "65503C", 1.8);
  const igniteHalo = b.group("Ignite halo", igniteCx, ctrlCy, 0, { 18: 0 });
  b.oval(igniteHalo, 0, 0, 112, 112, "34FF8C4A");
  const stopHalo = b.group("Stop halo", stopCx, ctrlCy, 0, { 18: 0 });
  b.oval(stopHalo, 0, 0, 112, 112, "3068C8E8");

  // Brass speed gauge on the rail.
  const needle = b.group("Gauge needle", gaugeCx, ctrlCy);
  b.path(needle, "FFE0A0", [[0, 4], [-3, -22], [0, -28], [3, -22]], 0);
  b.oval(needle, 0, 0, 8, 8, "F4D090");
  ringAt(b, 0, gaugeCx, ctrlCy, 70, "D0A468", 5);
  ringAt(b, 0, gaugeCx, ctrlCy, 58, "6A5038", 1.6);
  b.oval(0, gaugeCx, ctrlCy, 56, 56, "241A1D");
  for (let i = 0; i < 7; i++) {
    const a = -2.2 + i * 0.73;
    b.path(0, i < 2 ? "7AC8E8" : i > 4 ? "FF7A58" : "F0D090", [
      [gaugeCx + Math.sin(a) * 22, ctrlCy - Math.cos(a) * 22],
      [gaugeCx + Math.sin(a) * 27, ctrlCy - Math.cos(a) * 27],
    ], 2);
  }

  // Iron rail the controls are bolted to, behind them.
  b.path(0, [400, 440, 400, 490, "2B1B1C", "1C1214", "120C0E"], [
    [-10, 446], [120, 438], [300, 442], [500, 436], [810, 442], [810, 490], [-10, 490],
  ]);
  b.path(0, "795C48", [[0, 442], [220, 438], [480, 442], [800, 438]], 2.2, { 18: 0.55 });
  b.path(0, "FFC07A", [[500, 438], [650, 440], [800, 438]], 1.4, { 18: 0.3 });
  for (const x of [502, 610, 708, 794]) b.oval(0, x, 456, 7, 7, "8C6A4E");
  for (const x of [520, 600, 680, 760]) b.oval(0, x, 472, 4.5, 4.5, "FFD08A", { 18: 0.5 });

  // ---------- sparks and embers (front of anvil and furnace) ----------
  const sparks = [];
  for (let i = 0; i < 8; i++) {
    const ang = -0.9 + i * 0.26;
    const r = 24 + (i % 3) * 12;
    const sx = 486 + Math.cos(ang) * r, sy = 330 + Math.sin(ang) * r * 0.6;
    const g = b.group("Spark " + i, 0, 0);
    const shape = sparkle(b, g, 0, 0, 3.4 + (i % 2) * 1.6, i % 3 ? "FFE2A0" : "FFF8E8", { 18: 0.95 });
    sparks.push({ g, shape, sx, sy, phase: i * 0.13, dir: ang });
  }
  const embers = [];
  for (let i = 0; i < 7; i++) {
    const g = b.group("Ember " + i, 112 + (i * 37) % 144, 300 + (i * 31) % 90);
    const dot = b.oval(g, 0, 0, 4 + (i % 3) * 1.5, 4 + (i % 3) * 1.5, i % 2 ? "FFC46A" : "FF8C48");
    embers.push({ g, dot, x: 112 + (i * 37) % 144, y: 300 + (i * 31) % 90, phase: i * 0.17 });
  }

  // ---------- poured metal, crucible, press, anvil and bird mould ----------
  const pourGroup = b.group("Molten pour", 444, 150, 0, { 18: 0.95 });
  const pour = b.path(pourGroup, [0, 0, 44, 162, "FFF8E0", "FFD470", "FF8C3E", "FFB24A"], [
    [-8, 0], [10, 0], [58, 156], [34, 168], [12, 150], [0, 80],
  ]);
  const pourStops = pour.color;
  const pourGlow = b.oval(pourGroup, 42, 154, 70, 104, "38FFC86A", { 18: 0.8 });

  const crucible = b.group("Crucible", 414, 144, 0, { 15: 0.12 });
  ringAt(b, crucible, 0, -8, 26, "D8AA68", 4);
  b.path(crucible, [0, -26, 0, 30, "D0A068", "8E623C", "4A3028"], [
    [-28, -14], [-20, 18], [18, 18], [30, -12], [16, -20], [-16, -20],
  ]);
  b.path(crucible, "FFE0A0", [[-22, -12], [-14, -18], [10, -18]], 3, { 18: 0.55 });
  b.oval(crucible, 2, -17, 42, 12, "FFE8A8", { 18: 0.95 });
  b.oval(crucible, 2, -17, 26, 7, "FFFBE8");
  b.path(crucible, "7E5A3C", [[26, -16], [36, -8], [34, 4]], 4);
  // Chain links from the top beam to the crucible hanger.
  for (let y = 44; y < 126; y += 13) {
    b.oval(0, 414, y, 7, 11, "8C7458");
    b.oval(0, 414, y, 3.2, 6, "21171A");
  }
  // Top hoist beam behind the chain.
  b.rect(0, 566, 44, 360, 16, 5, "2A1C1E", { 18: 0.95 });
  b.rect(0, 566, 38, 360, 5, 2, "7A5A42", { 18: 0.6 });

  // Press hammer group moves vertically over the bird mould.
  const press = b.group("Press hammer", 492, 236);
  b.rect(press, 0, 0, 10, 86, 3, "6A4A3A");
  b.rect(press, 0, 0, 6, 86, 2, "B98E60", { 18: 0.5 });
  b.rect(press, 0, 28, 76, 34, 8, "2A1B1F");
  b.rect(press, 0, 20, 72, 8, 3, "7A5644");
  b.rect(press, 0, 43, 66, 10, 3, "D0A66C", { 18: 0.72 });
  b.path(press, "1B1215", [[-30, 46], [0, 58], [30, 46], [24, 58], [-24, 58]]);
  // Press guide frame columns and crosshead.
  for (const x of [428, 556]) {
    b.rect(0, x, 250, 14, 250, 4, "2C1E22");
    b.rect(0, x - 4, 250, 3, 220, 1.5, "7A5A48", { 18: 0.5 });
  }
  b.rect(0, 492, 118, 170, 14, 5, "2C1E22");
  b.rect(0, 492, 114, 150, 4, 2, "73523E", { 18: 0.55 });

  // Anvil and bird-shaped casting share one group at the anvil position so
  // their local coordinates land on the worktop, not the artboard origin.
  const anvil = b.group("Anvil and casting", 492, 322);
  const bird = b.path(anvil, "FFD26A", [
    [-24, -22], [-8, -34], [2, -21], [26, -35], [21, -16], [40, -9],
    [19, -2], [26, 14], [2, 5], [-15, 19], [-11, 3], [-33, 6], [-21, -9],
  ], 0, { 18: 1 });
  b.path(anvil, "FFF6D0", [[-16, -20], [-8, -27], [0, -22], [12, -27]], 1.8, { 18: 0.75 });
  b.path(anvil, "7A4A28", [[-4, -16], [10, -18], [20, -10]], 1.4, { 18: 0.55 });
  const birdGlow = b.oval(anvil, 0, 2, 132, 84, "44FFD070");
  b.path(anvil, [0, -18, 0, 22, "9A7864", "5A3E32", "2A1C20"], [
    [-36, -2], [-58, -8], [22, -14], [62, -6], [54, 8], [26, 14], [-20, 12], [-30, 6],
  ]);
  b.path(anvil, "E8C090", [[-44, -6], [-22, -13], [30, -13]], 2.4, { 18: 0.65 });
  // Anvil waist and foot behind the worktop.
  b.path(anvil, [0, 14, 0, 82, "3A2A2E", "261B20", "160F13"], [
    [-52, 14], [54, 14], [44, 30], [22, 40], [28, 66], [58, 80],
    [-56, 80], [-28, 66], [-22, 40], [-44, 30],
  ]);
  b.path(anvil, "9A8070", [[-46, 16], [44, 16]], 2.6, { 18: 0.55 });
  b.rect(0, 492, 410, 130, 18, 5, "1C1418");

  // ---------- gears on the wall (behind hammer/anvil) ----------
  const gears = [];
  function addGear(name, x, y, teeth, outer, inner, turnsRatio, color, hubColor) {
    const g = b.group(name, x, y);
    // Bright spokes and hub are authored first (in front of the wheel blank).
    b.oval(g, 0, 0, outer * 0.38, outer * 0.38, "E2B474");
    b.oval(g, 0, 0, outer * 0.17, outer * 0.17, "1A1215");
    for (let i = 0; i < 4; i++) {
      const a = i * Math.PI / 2;
      b.path(g, "F0C888", [[Math.cos(a) * outer * 0.2, Math.sin(a) * outer * 0.2],
        [Math.cos(a) * outer * 0.78, Math.sin(a) * outer * 0.78]], 8);
      b.path(g, "6A4A34", [[Math.cos(a) * outer * 0.2, Math.sin(a) * outer * 0.2],
        [Math.cos(a) * outer * 0.78, Math.sin(a) * outer * 0.78]], 2);
    }
    const gear = b.path(g, [0, -outer, 0, outer, color[0], color[1], color[2]], gearPath(teeth, outer, inner));
    b.oval(g, 0, 0, outer * 1.5, outer * 1.5, "1A000000", { 18: 0.08 });
    ringAt(b, g, 0, 0, outer * 1.42, "FFE2A8", 2.2, { 18: 0.42 });
    gears.push({ g, ratio: turnsRatio });
    return g;
  }
  const gearBig = addGear("Main gear", 682, 294, 16, 70, 54, 1, ["D89C58", "9A6438", "5E3B2A"], "6B4A34");
  const gearSmall = addGear("Pinion", 590, 248, 10, 40, 30, 2, ["E0AC68", "A87040", "643E2C"], "74503A");
  const gearTiny = addGear("Wall gear", 752, 226, 8, 28, 20, 3, ["C88C50", "8C5A36", "503226"], "674834");

  // ---------- conveyor belt with spinning rollers and sliding treads ----------
  const beltFrame = b.rect(0, 678, 360, 232, 26, 12, "24191D");
  b.rect(0, 678, 357, 218, 8, 4, "6C5040", { 18: 0.7 });
  const treads = b.group("Belt treads", 0, 0);
  for (let i = 0; i < 9; i++) {
    const x = 574 + i * 26;
    b.rect(treads, x, 355, 13, 4, 2, "B89878", { 18: 0.65 });
  }
  const rollers = [];
  for (const x of [590, 644, 698, 752]) {
    const g = b.group("Belt roller", x, 374);
    b.oval(g, 0, 0, 16, 16, "7C624E");
    b.path(g, "24181C", [[-6, 0], [6, 0]], 2.2);
    b.path(g, "24181C", [[0, -6], [0, 6]], 2.2);
    rollers.push(g);
  }

  // ---------- furnace and fire (left) ----------
  // Grate bars in front of the flames.
  for (const x of [108, 140, 172, 204, 236]) {
    b.rect(0, x, 320, 7, 196, 3, "2C1B1D");
    b.rect(0, x - 2, 320, 2, 180, 1, "7A5642", { 18: 0.5 });
  }
  b.rect(0, 172, 336, 190, 8, 3, "2D1C1E");
  b.rect(0, 172, 333, 180, 2, 1, "8C6448", { 18: 0.5 });

  // Logs, coals and a fuller roaring fire.
  b.path(0, "1C1013", [[92, 412], [144, 400], [196, 406], [248, 414]], 14);
  b.path(0, "3A2220", [[118, 420], [190, 410], [244, 402]], 9);
  for (const [cx, cy, d] of [[110, 402, 14], [134, 408, 10], [158, 398, 12], [182, 406, 15], [208, 400, 11], [232, 408, 13]]) {
    b.oval(0, cx, cy, d * 2.4, d * 1.7, "58FF8A3E");
    b.oval(0, cx, cy, d, d * 0.8, "FFD078");
  }
  const flames = [];
  for (const [i, [fx, fy, h, w, col]] of [
    [104, 408, 88, 58, ["FFB24A", "FF7A3A", "A82E22"]],
    [144, 412, 132, 66, ["FFE08C", "FF9A42", "C43C24"]],
    [184, 412, 152, 72, ["FFD070", "FF8438", "AC2E22"]],
    [224, 410, 114, 60, ["FFCF68", "FA7836", "A82A20"]],
    [252, 408, 78, 46, ["FFB24A", "F06A32", "96261E"]],
  ].entries()) {
    const g = b.group("Flame " + i, fx, fy);
    b.path(g, "FFF2C0", [
      [0, 0], [-w * 0.2, -h * 0.18, -w * 0.16, -h * 0.46, -w * 0.02, -h * 0.62],
      [w * 0.1, -h * 0.48, w * 0.16, -h * 0.24, 0, 0],
    ], 0, { 18: 0.85 });
    b.path(g, [0, 0, 0, -h, col[0], col[1], col[2]], [
      [0, 0],
      [-w * 0.46, -h * 0.16, -w * 0.62, -h * 0.44, -w * 0.26, -h * 0.62],
      [-w * 0.08, -h * 0.78, w * 0.18, -h * 0.9, w * 0.05, -h],
      [w * 0.38, -h * 0.72, w * 0.64, -h * 0.46, w * 0.5, -h * 0.24],
      [w * 0.36, -h * 0.1, w * 0.16, -h * 0.03, 0, 0],
    ]);
    flames.push({ g, h });
  }
  // Bright inner core is revealed at higher speeds.
  const flameCore = b.group("Furnace core", 172, 404);
  b.path(flameCore, "FFF4C8", [
    [0, 0], [-30, -26, -12, -62, 2, -92], [22, -54, 36, -24, 0, 0],
  ], 0, { 18: 0.9 });
  b.oval(flameCore, 0, -18, 86, 52, "66FFE6A0");

  // Brick arch (thick stroked ring), keystone and soot courses.
  b.path(0, [170, 190, 170, 430, "8E4E38", "5A2C28", "2C171C"], [
    [66, 426], [66, 292], [66, 232, 112, 180, 170, 180],
    [228, 180, 274, 232, 274, 292], [274, 426],
  ], 38);
  for (const [x, y, r] of [[82, 360, -0.1], [80, 310, -0.35], [96, 256, -0.65],
    [132, 208, -0.9], [170, 196, 0], [208, 208, 0.9], [246, 256, 0.65],
    [262, 310, 0.35], [260, 360, 0.1]]) {
    b.rect(0, x, y, 26, 12, 3, "3A1E1E", { 15: r, 18: 0.45 });
  }
  b.path(0, "C88458", [[142, 176], [170, 160], [198, 176], [192, 202], [170, 190], [148, 202]]);
  b.path(0, "F2C482", [[148, 175], [170, 163], [192, 175]], 2, { 18: 0.55 });
  // Furnace glow halo sits in front of the brick mass and behind the flames.
  const fireGlowShape = b.add(3, { 5: 0, 13: 170, 14: 310 });
  b.add(4, { 5: fireGlowShape, 20: 300, 21: 330 });
  const fireFill = b.add(20, { 5: fireGlowShape });
  const fireGrad = b.add(17, { 5: fireFill, 42: 0, 33: 0, 34: 150, 35: 150 });
  const fireStops = [
    b.add(19, { 5: fireGrad, 38: rgb("CCFFB24A"), 39: 0 }),
    b.add(19, { 5: fireGrad, 38: rgb("88D85A2E"), 39: 0.45 }),
    b.add(19, { 5: fireGrad, 38: rgb("004A1418"), 39: 1 }),
  ];
  // Furnace outer brick mass behind arch and glow.
  b.path(0, [150, 300, 150, 500, "3C2024", "28161B", "180F13"], [
    [22, 480], [24, 330], [36, 236], [94, 176], [170, 154], [246, 176],
    [304, 236], [318, 330], [320, 480],
  ]);
  b.path(0, "6C3C36", [[38, 236], [94, 178], [170, 156], [246, 178], [302, 236]], 3, { 18: 0.45 });
  // Furnace exhaust hood and flue.
  b.path(0, "221519", [[96, 190], [126, 146], [150, 132], [190, 132], [214, 146], [244, 190]]);
  b.rect(0, 170, 112, 34, 90, 7, "2A1A1E");
  b.rect(0, 170, 104, 26, 12, 5, "5A3A32", { 18: 0.8 });

  // ---------- steam and chimney smoke ----------
  const steam = [];
  for (const [i, [x, y, s]] of [[306, 396, 0.85], [372, 404, 0.7], [126, 120, 0.72]].entries()) {
    const g = b.group("Steam " + i, x, y, 0, { 16: s, 17: s, 18: 0.35 });
    for (const [ox, oy, w, h] of [[0, 0, 56, 36], [-30, -22, 42, 30], [34, -16, 48, 28], [8, -44, 34, 24]]) {
      b.oval(g, ox, oy, w, h, i === 2 ? "A6918C98" : "A6B09A94");
    }
    steam.push(g);
  }

  // ---------- wall pipes, lantern, tool rack, masonry and window shaft ----------
  // A warm wall lantern on the center column.
  b.path(0, "1E1418", [[324, 148], [352, 148], [346, 160]], 4);
  b.oval(0, 348, 172, 46, 46, "26FFB45A");
  b.path(0, "3C2828", [[336, 152], [360, 152], [356, 174], [340, 174]]);
  b.oval(0, 348, 166, 14, 20, "FFE2A0");
  b.rect(0, 348, 154, 24, 4, 2, "6C4C40");
  // Heavy vertical pipe and valve beside the furnace.
  b.rect(0, 302, 300, 14, 230, 4, "2A1B1F");
  b.rect(0, 298, 300, 3, 220, 1.5, "8C6650", { 18: 0.55 });
  b.rect(0, 302, 180, 30, 12, 4, "4A3230");
  b.oval(0, 302, 180, 22, 22, "B88C58");
  b.oval(0, 302, 180, 9, 9, "2A1A1C");
  for (const y of [250, 340, 420]) b.rect(0, 302, y, 24, 7, 2, "6E5040");
  // Tool rack on the left of the center column.
  b.rect(0, 376, 142, 86, 6, 2, "2E1E22");
  for (const [x, len, w] of [[350, 44, 5], [368, 56, 4], [386, 38, 6], [402, 50, 4]]) {
    b.path(0, "1C1316", [[x, 146], [x + (x % 2 ? 4 : -3), 146 + len]], w);
    b.rect(0, x, 146 + len, w + 7, w + 5, 2, "3C2A2A");
  }
  // Pipes and cable tray near the window.
  b.path(0, "22171B", [[590, 86], [618, 118], [618, 210]], 6);
  b.path(0, "5A403C", [[590, 84], [616, 116]], 1.6, { 18: 0.45 });
  b.rect(0, 590, 112, 26, 8, 3, "402C2E");
  // Masonry courses and soot streaks across the back wall.
  for (const [x, y, w, h, r] of [[372, 92, 78, 16, -0.02], [470, 128, 96, 15, 0.03],
    [392, 196, 86, 14, -0.03], [520, 250, 82, 15, 0.02], [470, 444, 96, 10, 0],
    [630, 456, 110, 10, 0], [154, 448, 120, 10, 0]]) {
    b.rect(0, x, y, w, h, 3, "351F21", { 15: r, 18: 0.55 });
  }
  for (const [x, y, len] of [[372, 214, 38], [414, 300, 46], [466, 100, 32], [200, 440, 30]]) {
    b.path(0, "1E1418", [[x, y], [x + 4, y + len]], 2, { 18: 0.45 });
  }
  // Cold light shaft spilling from the night window toward the floor.
  b.path(0, [0, 60, 0, 420, "2E9CE8FF", "145A9CD0", "009CE8FF", "0068A8D8"], [
    [650, 92], [754, 92], [720, 405], [486, 405],
  ], 0, { 18: 0.32 });
  b.path(0, "5EC8F0FF", [[620, 188], [540, 360], [452, 428]], 2, { 18: 0.18 });
  // Hanging crook and spare crucible hook near the hoist.
  b.path(0, "2A1C1E", [[300, 58], [300, 96], [312, 108], [326, 100], [330, 86]], 5);
  b.path(0, "70503E", [[298, 58], [298, 94]], 1.5, { 18: 0.5 });

  // ---------- cold night window (right wall, behind gears) ----------
  const winG = b.group("Night window", 704, 140);
  // Mullions first (in front of glass).
  b.rect(winG, 0, 0, 6, 128, 2, "23181C");
  b.rect(winG, 0, 0, 106, 5, 2, "23181C");
  b.rect(winG, 0, 0, 2, 128, 0, "8A7A78", { 18: 0.35 });
  // Moon and ridge.
  b.oval(winG, 26, -28, 30, 30, "D8ECFF");
  b.oval(winG, 33, -31, 26, 26, "163A5C");
  b.path(winG, "0C2848", [[-58, 58], [-30, 36], [-6, 48], [14, 28], [38, 46], [58, 34], [58, 68], [-58, 68]]);
  b.path(winG, [0, -70, 0, 70, "2C6A92", "163C64", "0A1E3E"], [
    [-58, -52], [-42, -70], [0, -78], [42, -70], [58, -52], [58, 62], [-58, 62],
  ]);
  // Deep stone arch frame.
  b.path(0, [704, 140, 704, 240, "3C262A", "24171C", "160F13"], [
    [628, 226], [628, 100], [636, 72, 668, 54, 704, 54],
    [740, 54, 772, 72, 780, 100], [780, 226],
  ], 20);
  b.path(0, "6C4640", [[628, 140], [628, 100], [636, 72, 668, 54, 704, 54], [740, 54, 772, 72, 780, 100], [780, 140]], 2, { 18: 0.4 });

  // ---------- background wall and structural beams ----------
  // Vertical iron columns and trusses behind machinery.
  b.rect(0, 346, 250, 22, 320, 5, "1E1418");
  b.rect(0, 342, 250, 5, 310, 2, "5A3E38", { 18: 0.5 });
  b.path(0, "24181C", [[0, 70], [800, 50], [800, 66], [0, 86]]);
  b.path(0, "6A4A40", [[0, 72], [800, 52]], 2, { 18: 0.4 });
  for (const x of [46, 324, 606, 786]) {
    b.rect(0, x, 190, 20, 340, 4, "23161A");
    b.rect(0, x - 7, 190, 3, 320, 1.5, "624640", { 18: 0.45 });
  }
  // Wall masonry patches.
  for (const [x, y, w, h, c] of [[360, 120, 76, 28, "2A191C"], [510, 150, 88, 24, "28171A"],
    [420, 80, 120, 18, "231418"], [60, 420, 100, 22, "2A191C"], [360, 320, 54, 18, "24161A"]]) {
    b.rect(0, x, y, w, h, 3, c, { 18: 0.6 });
  }
  // Warm ambient glow from the furnace across the room.
  const roomShape = b.add(3, { 5: 0, 13: 330, 14: 250 });
  b.add(4, { 5: roomShape, 20: 760, 21: 460 });
  const roomFill = b.add(20, { 5: roomShape });
  const roomGrad = b.add(17, { 5: roomFill, 42: 0, 33: 0, 34: 380, 35: 230 });
  const roomStops = [
    b.add(19, { 5: roomGrad, 38: rgb("42FF8C3E"), 39: 0 }),
    b.add(19, { 5: roomGrad, 38: rgb("1E8C3A24"), 39: 0.55 }),
    b.add(19, { 5: roomGrad, 38: rgb("008C3A24"), 39: 1 }),
  ];
  // Deepest wall gradient.
  b.rect(0, 400, 240, 800, 480, 0, [0, -240, 0, 240, "2E1A1C", "201216", "150D11", "0B080B"]);

  // ---------- per-state tracks ----------
  const buttonColors = [
    { ignite: "2E2A2C", igniteRing: "7A6A58", igniteIcon: 0.55, igniteHalo: 0.08,
      stop: "3E9CC4", stopRing: "B8D8E8", stopIcon: 1, stopHalo: 0.65 },
    { ignite: "E66A36", igniteRing: "F0C080", igniteIcon: 1, igniteHalo: 0.7,
      stop: "35292C", stopRing: "8A7460", stopIcon: 0.55, stopHalo: 0.08 },
    { ignite: "F0783E", igniteRing: "FFD090", igniteIcon: 1, igniteHalo: 0.85,
      stop: "35292C", stopRing: "8A7460", stopIcon: 0.55, stopHalo: 0.08 },
    { ignite: "FF8C52", igniteRing: "FFE2B0", igniteIcon: 1, igniteHalo: 1,
      stop: "35292C", stopRing: "8A7460", stopIcon: 0.55, stopHalo: 0.08 },
  ];
  const firePalette = [
    ["88D85A2E", "44A83420", "004A1418"],
    ["B8FF9A42", "68D85A2E", "004A1418"],
    ["E6FFC85C", "9EFF7A3A", "005A1E1A"],
    ["F2FFF4D8", "B8FFD070", "006A2A20"],
  ];
  const roomPalette = [
    ["28C86438", "12582A20", "00582A20"],
    ["38FF8C44", "1C8C3A24", "008C3A24"],
    ["4CFFA04C", "249C4028", "009C4028"],
    ["60FFD27A", "2EB84E30", "00B84E30"],
  ];
  const birdColors = ["73503E", "C88442", "FFD26A", "EAFBFF"];
  const birdGlowColors = ["18C86438", "44FFB24A", "66FFD070", "88DFF8FF"];
  const roomGlowFactor = [0.35, 0.72, 1, 1.2];
  const flameCycles = [1, 1, 2, 3];
  const flameScale = [0.25, 0.64, 1, 1.16];
  const fireAlpha = [0.35, 0.72, 1, 1];
  const hammerY = [0, 1, 2, 4];
  const hammerAmp = [0, 46, 58, 68];
  const gearTurns = [0, 1, 2, 5];
  const beltCycles = [0, 1, 2, 4];
  const pressBase = -40;
  const pourAlpha = [0, 0.55, 0.95, 1];
  const pourScaleY = [0.06, 0.55, 0.96, 1.06];
  const sparkAlpha = [0, 0.35, 0.9, 1];
  const steamAlpha = [0.22, 0.4, 0.62, 0.86];
  const needleRot = [-2.25, -1.1, 0.05, 1.05];
  const flameBaseY = [0, 0, 0, 0];
  void flameBaseY;
  for (let si = 0; si < 4; si++) {
    const bc = buttonColors[si];
    push(si, ignite.color, 37, [[0, rgb(bc.ignite)]]);
    push(si, igniteRing.color, 37, [[0, rgb(bc.igniteRing)]]);
    push(si, igniteIcon, 18, [[0, bc.igniteIcon]]);
    push(si, igniteHalo, 18, wave(D, bc.igniteHalo * 0.75, bc.igniteHalo * 0.2, 1, 0.2, 12));
    push(si, igniteHalo, 16, [[0, bc.igniteHalo > 0.2 ? 1 : 0.7]]);
    push(si, igniteHalo, 17, [[0, bc.igniteHalo > 0.2 ? 1 : 0.7]]);
    push(si, stop.color, 37, [[0, rgb(bc.stop)]]);
    push(si, stopRing.color, 37, [[0, rgb(bc.stopRing)]]);
    push(si, stopIcon, 18, [[0, bc.stopIcon]]);
    push(si, stopHalo, 18, wave(D, bc.stopHalo * 0.75, bc.stopHalo * 0.2, 1, 0.3, 12));
    push(si, stopHalo, 16, [[0, bc.stopHalo > 0.2 ? 1 : 0.7]]);
    push(si, stopHalo, 17, [[0, bc.stopHalo > 0.2 ? 1 : 0.7]]);
    push(si, needle, 15, wave(D, needleRot[si], si === 0 ? 0.02 : 0.06 + si * 0.02, si === 0 ? 1 : 2, 0.1, 12));

    // Fire and light.
    fireStops.forEach((stop, k) => push(si, stop, 38, [[0, rgb(firePalette[si][k])]]));
    roomStops.forEach((stop, k) => push(si, stop, 38, [[0, rgb(roomPalette[si][k])]]));
    push(si, fireGlowShape, 16, wave(D, roomGlowFactor[si], 0.04, 2, 0.1, 12));
    push(si, fireGlowShape, 17, wave(D, roomGlowFactor[si], 0.04, 2, 0.1, 12));
    push(si, fireGlowShape, 18, wave(D, fireAlpha[si], fireAlpha[si] * 0.12, 2, 0.15, 12));
    push(si, roomShape, 18, wave(D, 0.55 + si * 0.15, 0.08, 1, 0.2, 12));
    for (const [fi, f] of flames.entries()) {
      const cyc = flameCycles[si];
      const sc = flameScale[si];
      push(si, f.g, 17, wave(D, sc * (0.9 + (fi % 2) * 0.08), sc * 0.16, cyc, fi * 0.13, 16));
      push(si, f.g, 16, wave(D, sc, sc * 0.1, cyc, fi * 0.17 + 0.2, 14));
      push(si, f.g, 15, wave(D, 0, 0.06, cyc, fi * 0.21, 14));
      push(si, f.g, 18, wave(D, fireAlpha[si], fireAlpha[si] * 0.15, cyc, fi * 0.19, 12));
    }
    push(si, flameCore, 17, wave(D, 0.5 + si * 0.22, 0.12 + si * 0.03, flameCycles[si], 0.2, 14));
    push(si, flameCore, 16, wave(D, 0.75 + si * 0.1, 0.1, flameCycles[si], 0.1, 14));
    push(si, flameCore, 18, wave(D, si === 0 ? 0.1 : 0.55 + si * 0.12, 0.15, flameCycles[si], 0.3, 12));

    // Press, anvil casting, pour and crucible.
    push(si, press, 14, wave(D, 236 + pressBase, hammerAmp[si], hammerY[si], 0.05, 20));
    push(si, bird.color, 37, [[0, rgb(birdColors[si])]]);
    push(si, birdGlow.color, 37, [[0, rgb(birdGlowColors[si])]]);
    push(si, birdGlow.id, 16, wave(D, si === 0 ? 0.88 : 1 + si * 0.04, 0.08, 2, 0.1, 12));
    push(si, birdGlow.id, 17, wave(D, si === 0 ? 0.88 : 1 + si * 0.04, 0.08, 2, 0.1, 12));
    push(si, birdGlow.id, 18, wave(D, si === 0 ? 0.25 : 0.6 + si * 0.1, 0.15, 2, 0.2, 12));
    push(si, pourGroup, 18, wave(D, pourAlpha[si], pourAlpha[si] * (si === 0 ? 0 : 0.12), 1, 0.1, 12));
    push(si, pourGroup, 17, [[0, pourScaleY[si]]]);
    push(si, pourGroup, 16, [[0, si === 0 ? 0.4 : 0.9 + si * 0.06]]);
    push(si, crucible, 15, wave(D, [-0.14, -0.04, 0.1, 0.16][si], si === 0 ? 0.01 : 0.025 + si * 0.01, 2, 0.1, 16));
    const metallic = [
      ["FFF2D8", "FFD070", "FF8C3E", "FFB24A"],
      ["FFF2D8", "FFD070", "FF8C3E", "FFB24A"],
      ["FFFBE8", "FFE08C", "FF9A42", "FFC05A"],
      ["F2FFFFFF", "E0F4FF", "9CD8F0", "C8F0FF"],
    ][si];
    pourStops.forEach((stop, k) => push(si, stop, 38, [[0, rgb(metallic[k])]]));
    push(si, pourGlow.color, 37, [[0, rgb(si === 3 ? "55DFF8FF" : "38FFC86A")]]);

    // Gears, conveyor, sparks, embers, steam.
    for (const gear of gears) {
      const turns = gearTurns[si] * gear.ratio;
      push(si, gear.g, 15, spin(D, turns));
    }
    for (const [ri, roller] of rollers.entries()) {
      push(si, roller, 15, spin(D, gearTurns[si] * 2, ri * 0.5));
    }
    push(si, treads, 13, wave(D, 0, beltCycles[si] ? 10 + beltCycles[si] * 3 : 0, beltCycles[si], 0.1, 16));
    push(si, treads, 18, [[0, si === 0 ? 0.25 : 0.65]]);
    for (const [spi, spark] of sparks.entries()) {
      const cyc = si === 0 ? 1 : 1 + si;
      push(si, spark.g, 13, wave(D, spark.sx + Math.cos(spark.dir) * 10, 8 + si * 3, cyc, spark.phase, 14));
      push(si, spark.g, 14, wave(D, spark.sy - 10, 16 + si * 6, cyc, spark.phase + 0.2, 14));
      push(si, spark.g, 18, wave(D, sparkAlpha[si], sparkAlpha[si] * 0.4, cyc, spark.phase + 0.1, 12));
    }
    for (const [ei, ember] of embers.entries()) {
      const cyc = si === 0 ? 1 : 1 + Math.floor(si / 1);
      push(si, ember.g, 13, wave(D, ember.x, 9 + si * 2, cyc, ember.phase, 14));
      push(si, ember.g, 14, wave(D, ember.y - 30, 24 + si * 6, cyc, ember.phase + 0.25, 14));
      push(si, ember.g, 18, wave(D, si === 0 ? 0.18 : 0.55 + si * 0.12, 0.28, cyc, ember.phase, 12));
    }
    for (const [sti, g] of steam.entries()) {
      push(si, g, 14, wave(D, [396, 404, 120][sti], 8 + si * 5, 1 + (si % 2), sti * 0.2, 14));
      push(si, g, 13, wave(D, [306, 372, 126][sti], 6 + si * 3, 1, sti * 0.25, 14));
      push(si, g, 18, wave(D, steamAlpha[si], steamAlpha[si] * 0.3, 1 + (si % 2), sti * 0.17, 12));
      push(si, g, 16, wave(D, [0.85, 0.7, 0.72][sti] * (0.85 + si * 0.08), 0.12, 2, sti * 0.2, 12));
      push(si, g, 17, wave(D, [0.85, 0.7, 0.72][sti] * (0.85 + si * 0.08), 0.12, 2, sti * 0.2, 12));
    }
    // Window coldness stays constant; slightly brighter when the room is hot.
    // Static shapes do not need tracks here.
  }

  // ---------- clips and machine ----------
  for (let si = 0; si < 4; si++) b.clip(["Off", "Low", "Mid", "High"][si], D, clampOpacity(states[si]), 1);

  b.add(53, { 55: "Foundry" });
  b.add(56, { 138: "速度", 140: 1 });
  b.add(59, { 138: "运行", 141: 1 });
  b.add(57, { 138: "Drive" });
  for (let si = 0; si < 4; si++) b.add(61, { 149: si });
  b.add(63);
  b.add(62);
  // Any -> Off when 运行 is false.
  b.add(65, { 151: 0 });
  b.add(71, { 155: 1, 156: 1 });
  // Any -> Low when running and 速度 <= 0.75.
  b.add(65, { 151: 1 });
  b.add(71, { 155: 1, 156: 0 });
  b.add(70, { 155: 0, 156: 2, 157: 0.75 });
  // Any -> Mid when running and 0.75 < 速度 <= 1.5 (mutually exclusive bands).
  b.add(65, { 151: 2 });
  b.add(71, { 155: 1, 156: 0 });
  b.add(70, { 155: 0, 156: 5, 157: 0.75 });
  b.add(70, { 155: 0, 156: 2, 157: 1.5 });
  // Any -> High when running and 速度 > 1.5.
  b.add(65, { 151: 3 });
  b.add(71, { 155: 1, 156: 0 });
  b.add(70, { 155: 0, 156: 5, 157: 1.5 });
  b.add(64);

  // Pointer listeners on the two root-level lever shapes.
  b.add(114, { 224: ignite.id, 225: 6 });
  b.add(117, { 227: 1, 228: 1 });
  b.add(114, { 224: stop.id, 225: 6 });
  b.add(117, { 227: 1, 228: 0 });
  return b.bytes();
}
