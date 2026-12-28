// 珊瑚潮汐 (Tideglass Grotto): a bone-driven manta, brass diving bell,
// sunken coral arch, fish schools, current and a feeding trigger.
import { Board, rgb } from "./format.mjs";
import { TAU, clamp, smooth, wave, radial, clampOpacity, ringAt } from "./featured-kit.mjs";

const D = 540;
const MODES = ["平静", "涌流", "风暴"];

const pack4 = (a = 0, b = 0, c = 0, d = 0) =>
  ((a & 255) | ((b & 255) << 8) | ((c & 255) << 16) | ((d & 255) << 24)) >>> 0;

const mat = (x = 0, y = 0, rot = 0, sx = 1, sy = 1) => {
  const c = Math.cos(rot), s = Math.sin(rot);
  return [c * sx, s * sx, -s * sy, c * sy, x, y];
};
const mul = (m, n) => [
  m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1],
  m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3],
  m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5],
];

// ---------------------------------------------------------------------------
// Bone-driven manta child board. Local nose points -X, tail extends +X.
// ---------------------------------------------------------------------------
function buildMantaBoard() {
  const b = new Board("Manta", 560, 320, { 11: 0.5, 12: 0.5, 196: 0, 236: undefined });
  const tracks = [];
  const DUR = 180;

  const rest = [
    mat(0, 0, 0),
    mat(-10, 0, -Math.PI / 2),
    mul(mat(-10, 0, -Math.PI / 2), mat(78, 0, 0)),
    mat(-10, 0, Math.PI / 2),
    mul(mat(-10, 0, Math.PI / 2), mat(78, 0, 0)),
    mat(70, 0, 0),
    mul(mat(70, 0, 0), mat(55, 0, 0)),
    mul(mul(mat(70, 0, 0), mat(55, 0, 0)), mat(50, 0, 0)),
    mul(mul(mul(mat(70, 0, 0), mat(55, 0, 0)), mat(50, 0, 0)), mat(45, 0, 0)),
  ];
  const bones = [];
  bones.push(b.add(41, { 4: "Body", 5: 0, 90: 0, 91: 0, 89: 100, 15: 0 }));
  bones.push(b.add(41, { 4: "WingL", 5: 0, 90: -10, 91: 0, 89: 78, 15: -Math.PI / 2 }));
  bones.push(b.add(40, { 4: "WingLTip", 5: bones[1], 89: 48, 15: 0 }));
  bones.push(b.add(41, { 4: "WingR", 5: 0, 90: -10, 91: 0, 89: 78, 15: Math.PI / 2 }));
  bones.push(b.add(40, { 4: "WingRTip", 5: bones[3], 89: 48, 15: 0 }));
  bones.push(b.add(41, { 4: "Tail0", 5: 0, 90: 70, 91: 0, 89: 55, 15: 0 }));
  bones.push(b.add(40, { 4: "Tail1", 5: bones[5], 89: 50, 15: 0 }));
  bones.push(b.add(40, { 4: "Tail2", 5: bones[6], 89: 45, 15: 0 }));
  bones.push(b.add(40, { 4: "Tail3", 5: bones[7], 89: 40, 15: 0 }));

  function wingWeights(x, y) {
    const ay = Math.abs(y);
    const t = smooth(clamp((ay - 6) / 64, 0, 1));
    const u = smooth(clamp((ay - 64) / 56, 0, 1));
    const wa = Math.round((1 - t) * 255);
    const restWeight = 255 - wa;
    const wc = Math.round(u * restWeight);
    const wb = restWeight - wc;
    if (wb === 0 && wc === 0) return { v: pack4(255), idx: pack4(1) };
    if (wc === 0) return { v: pack4(wa, wb), idx: pack4(1, y < 0 ? 2 : 4) };
    if (wb === 0) return { v: pack4(wa, wc), idx: pack4(1, y < 0 ? 3 : 5) };
    return { v: pack4(wa, wb, wc), idx: pack4(1, y < 0 ? 2 : 4, y < 0 ? 3 : 5) };
  }

  const tailCenters = [97.5, 150, 197.5, 240];
  function tailWeights(x) {
    if (x <= tailCenters[0]) return { v: pack4(255), idx: pack4(6) };
    if (x >= tailCenters[3]) return { v: pack4(255), idx: pack4(9) };
    let k = 0;
    while (k < 2 && x > tailCenters[k + 1]) k++;
    const t = smooth(clamp((x - tailCenters[k]) / (tailCenters[k + 1] - tailCenters[k]), 0, 1));
    const w1 = Math.round(t * 255);
    const w0 = 255 - w1;
    if (w1 === 0) return { v: pack4(255), idx: pack4(6 + k) };
    if (w0 === 0) return { v: pack4(255), idx: pack4(7 + k) };
    return { v: pack4(w0, w1), idx: pack4(6 + k, 7 + k) };
  }

  function skinnedPath(paint, segments, stroke, extra, weightAt) {
    const shape = b.add(3, { 5: 0, ...extra });
    const path = b.add(16, { 5: shape, 32: stroke ? 0 : 1 });
    const skin = b.add(43, { 5: path, 104: 1, 105: 0, 106: 0, 107: 1, 108: 0, 109: 0 });
    for (let i = 0; i < bones.length; i++) {
      const m = rest[i];
      b.add(44, { 5: skin, 95: bones[i], 96: m[0], 97: m[2], 98: m[1], 99: m[3], 100: m[4], 101: m[5] });
    }
    const points = [];
    for (let i = 0; i < segments.length; i++) {
      const s = segments[i];
      const [x, y] = s.slice(-2);
      const point = { 24: x, 25: y, 5: path };
      if (s.length === 6) {
        const prev = points.at(-1);
        prev[86] = Math.atan2(s[1] - prev[25], s[0] - prev[24]);
        prev[87] = Math.hypot(s[0] - prev[24], s[1] - prev[25]);
        prev._ox = s[0];
        prev._oy = s[1];
        point[84] = Math.atan2(s[3] - y, s[2] - x);
        point[85] = Math.hypot(s[2] - x, s[3] - y);
        point._ix = s[2];
        point._iy = s[3];
      }
      if (!stroke && i && i === segments.length - 1 && x === points[0][24] && y === points[0][25]) {
        Object.assign(points[0], point);
      } else {
        points.push(point);
      }
    }
    for (const v of points) {
      const ix = v._ix ?? v[24], iy = v._iy ?? v[25];
      const ox = v._ox ?? v[24], oy = v._oy ?? v[25];
      const { _ix, _iy, _ox, _oy, ...p } = v;
      const isCubic = 84 in p || 86 in p;
      const vid = b.add(isCubic ? 6 : 5, p);
      const pw = weightAt(p[24], p[25]);
      if (isCubic) {
        const iw = weightAt(ix, iy);
        const ow = weightAt(ox, oy);
        b.add(46, {
          5: vid, 102: pw.v, 103: pw.idx,
          110: iw.v, 111: iw.idx, 112: ow.v, 113: ow.idx,
        });
      } else {
        b.add(45, { 5: vid, 102: pw.v, 103: pw.idx });
      }
    }
    const color = b.paint(shape, paint, stroke);
    return { id: shape, path, color };
  }

  // Large pale eyes and curled cephalic lobes sit at the front of the head.
  for (const side of [-1, 1]) {
    b.oval(0, -164, side * 21, 26, 21, "08182C");
    b.oval(0, -168, side * 21, 15, 13, "D8F6F2");
    b.oval(0, -170, side * 21, 7, 7, "0B2135");
    b.oval(0, -172, side * 20, 2.4, 2.4, "FFFFFF");
    b.path(0, "1E4A66", [
      [-182, side * 12], [-210, side * 15], [-232, side * 8], [-226, side * 1],
      [-196, side * 3], [-178, side * 3],
    ]);
    b.path(0, "98E8E4", [[-184, side * 12], [-210, side * 13], [-228, side * 8]], 2.6, { 18: 0.8 });
  }

  // Pale dorsal markings, sheet lines and remoras all follow the wing skin.
  skinnedPath([-190, -100, 60, 100, "88F7FFF2", "40D8F8FF", "00D8F8FF"], [
    [-150, -10], [-60, -54], [10, -108], [34, -122], [56, -96], [26, -42], [-10, -18],
    [12, 46], [30, 94], [8, 118], [-62, 54], [-152, 8],
  ], 0, { 18: 0.62 }, wingWeights);

  for (const side of [-1, 1]) {
    skinnedPath("A8F4EC", [
      [-172, side * 12], [-120, side * 38, -40, side * 84, 14, side * 118],
      [26, side * 124, 44, side * 103, 32, side * 82],
    ], 3.0, { 18: 0.75 }, wingWeights);
    skinnedPath("35B8D8E0", [
      [-130, side * 34], [-64, side * 66, 0, side * 92, 26, side * 96],
      [24, side * 74, -6, side * 50, -38, side * 42],
      [-78, side * 34, -108, side * 28, -130, side * 34],
    ], 0, { 18: 0.55 }, wingWeights);
    // Shoulder spots.
    for (const [x, y, d] of [[-78, side * 42, 11], [-46, side * 66, 9], [-12, side * 92, 8], [-106, side * 26, 7]]) {
      skinnedPath("CDFFF8", [[x - d * 0.5, y - d * 0.4], [x + d * 0.2, y - d * 0.5],
        [x + d * 0.5, y + d * 0.2], [x - d * 0.1, y + d * 0.5], [x - d * 0.5, y - d * 0.4]],
        0, { 18: 0.86 }, wingWeights);
    }
    // Remora near the wing root.
    const rx = -72, ry = side * 44;
    skinnedPath("1C5E70", [
      [rx - 14, ry], [rx - 8, ry - 4, rx + 4, ry - 4, rx + 12, ry],
      [rx + 4, ry + 4, rx - 8, ry + 4, rx - 14, ry],
    ], 0, { 18: 0.95 }, wingWeights);
    skinnedPath("9ADAD8", [[rx + 12, ry], [rx + 4, ry - 5, rx - 4, ry - 5, rx - 12, ry]], 2, { 18: 0.5 }, wingWeights);
  }

  // Dorsal sheen sits in front of the body silhouette.
  skinnedPath([-160, -20, 60, 22, "88D8FFF4", "44A8E8EC", "00A8E8EC"], [
    [-176, 0], [-96, -24], [-10, -36], [54, -20], [72, 0],
    [54, 20], [-10, 36], [-96, 24], [-176, 0],
  ], 0, { 18: 0.62 }, wingWeights);
  // Body silhouette, its rim light and the long whip tail.
  skinnedPath("A8E4E0", [
    [-200, 0], [-162, -28, -76, -92, 8, -124], [26, -129, 42, -116, 34, -96],
    [52, -66, 70, -36, 80, -12],
  ], 2.4, { 18: 0.55 }, wingWeights);
  skinnedPath([-210, -110, 120, 110, "255E82", "18496C", "0E3352"], [
    [-198, 0],
    [-164, -22, -84, -82, 4, -116],
    [24, -126, 46, -126, 44, -108],
    [30, -88, 24, -76, 34, -62],
    [54, -42, 74, -22, 80, -9],
    [86, -3, 86, 3, 80, 9],
    [74, 22, 54, 42, 34, 62],
    [24, 76, 30, 88, 44, 108],
    [46, 126, 24, 126, 4, 116],
    [-84, 82, -164, 22, -198, 0],
  ], 0, {}, wingWeights);
  // Belly sheen highlight on the dorsal center.
  skinnedPath([-160, -20, 60, 22, "55D8FFF4", "22A8E8EC", "00A8E8EC"], [
    [-176, 0], [-96, -24], [-10, -36], [54, -20], [72, 0],
    [54, 20], [-10, 36], [-96, 24], [-176, 0],
  ], 0, { 18: 0.55 }, wingWeights);

  skinnedPath([0, 0, 260, 0, "1A4664", "0D2D48", "0A233A"], [
    [74, -10], [112, -7], [160, -5], [210, -3], [252, -1], [270, 0],
    [252, 1], [210, 3], [160, 5], [112, 7], [74, 10], [70, 0],
  ], 0, {}, tailWeights);
  skinnedPath("8CDCD8", [[76, -6], [120, -4], [180, -2], [252, 0]], 1.8, { 18: 0.5 }, tailWeights);

  // Bone animation: paired wing sweep, lagging tips and a traveling tail wave.
  const add = (id, prop, base, amp, phase, steps = 24) =>
    tracks.push([id, prop, wave(DUR, base, amp, 1, phase, steps)]);
  add(bones[1], 15, -Math.PI / 2, 0.34, 0);
  add(bones[3], 15, Math.PI / 2, -0.34, 0);
  add(bones[2], 15, -0.12, -0.24, 0.12);
  add(bones[4], 15, 0.12, 0.24, 0.12);
  add(bones[5], 15, 0, 0.15, 0.08);
  add(bones[6], 15, 0, 0.22, 0.24);
  add(bones[7], 15, 0, 0.28, 0.42);
  add(bones[8], 15, 0, 0.34, 0.58);
  b.clip("Swim", DUR, tracks, 1);
  return b;
}

// ---------------------------------------------------------------------------
// Main scene
// ---------------------------------------------------------------------------
export function reefBytes() {
  const manta = buildMantaBoard();
  const b = new Board("Tideglass Grotto", 800, 480);
  const states = MODES.map(() => []);
  const ambient = [];
  const feedTracks = [];
  const ambientWave = (target, prop, base, amp, cycles = 1, phase = 0, steps = 16) => {
    ambient.push([target, prop, wave(D, base, amp, cycles, phase, steps)]);
  };

  // ---------- front controls: three clam bells and one feeding blossom ----------
  const buttons = [];
  const centers = [[54, 408], [146, 408], [238, 408]];
  for (let i = 0; i < 3; i++) {
    const [cx, cy] = centers[i];
    const label = MODES[i];
    const icon = b.group("Tide rune " + label, cx, cy);
    if (i === 0) {
      b.path(icon, "FFF5DE", [[-17, 2], [-8, -7, 2, 9, 17, 0]], 3.2);
      b.oval(icon, 12, -10, 6, 6, "FFF5DE");
    } else if (i === 1) {
      b.path(icon, "FFF5DE", [[-18, -3], [-9, -11, 3, 7, 18, -3]], 3.2);
      b.path(icon, "FFF5DE", [[-18, 9], [-9, 1, 3, 19, 18, 9]], 3.2);
    } else {
      b.path(icon, "FFF5DE", [
        [16, 0], [12, -13, -8, -15, -14, -4], [-18, 5, -8, 15, 2, 11],
        [-6, 8, -3, -2, 6, -3], [10, -3, 11, 4, 5, 6],
      ], 3.2);
    }
    const button = b.oval(0, cx, cy, 78, 78, "123B4C", { 4: "Clam " + label });
    const semantic = b.add(668, { 5: button.id, 982: 12, 983: label, 987: 34 });
    // Scallop shell rim behind the glowing pearl.
    for (let k = 0; k < 8; k++) {
      const a = k * TAU / 8;
      const px = cx + Math.cos(a) * 33, py = cy + Math.sin(a) * 33;
      b.oval(0, px, py, 12, 12, k % 2 ? "A86E5A" : "8B574A", { 18: 0.9 });
    }
    const ring = ringAt(b, 0, cx, cy, 88, "D0A074", 4.5);
    ringAt(b, 0, cx, cy, 76, "6E5A4A", 1.8);
    const halo = b.group("Clam halo " + label, cx, cy, 0, { 18: 0 });
    b.oval(halo, 0, 0, 98, 98, "2E7CFFF0");
    buttons.push({ button, semantic, ring, halo, icon, cx, cy });
  }
  const feedCx = 330, feedCy = 408;
  const feedIcon = b.group("Feeding blossom rune", feedCx, feedCy);
  for (let i = 0; i < 5; i++) {
    const a = i * TAU / 5 - Math.PI / 2;
    b.oval(feedIcon, Math.cos(a) * 9, Math.sin(a) * 9, 6, 6, "FFF4D8");
  }
  b.oval(feedIcon, 0, 0, 5, 5, "FFD188");
  const feedButton = b.oval(0, feedCx, feedCy, 74, 74, "C4544A", { 4: "Feeding Blossom" });
  const feedSemantic = b.add(668, { 5: feedButton.id, 982: 12, 983: "投喂", 987: 34 });
  for (let k = 0; k < 7; k++) {
    const a = k * TAU / 7;
    b.oval(0, feedCx + Math.cos(a) * 33, feedCy + Math.sin(a) * 33, 12, 12, "BC6A58", { 18: 0.9 });
  }
  const feedRing = ringAt(b, 0, feedCx, feedCy, 84, "F0B47A", 4);
  const feedHalo = b.group("Feeding halo", feedCx, feedCy, 0, { 18: 0 });
  b.oval(feedHalo, 0, 0, 98, 98, "48FFB07A");

  // ---------- feeding burst (dedicated layers, hidden until the trigger) ----------
  const feedBurst = b.group("Feeding burst", 0, 0, 0, { 18: 0 });
  const burstCenter = b.group("Burst center", 418, 226, feedBurst);
  const rippleA = b.group("Ripple A", 0, 0, burstCenter);
  ringAt(b, rippleA, 0, 0, 62, "D8FFF8A8", 5);
  const rippleB = b.group("Ripple B", 0, 0, burstCenter);
  ringAt(b, rippleB, 0, 0, 104, "A8FFE8C8", 4);
  const pellets = b.group("Food pellets", 0, 0, burstCenter);
  for (let i = 0; i < 14; i++) {
    const a = i * 2.39996;
    const r = 26 + (i % 5) * 15;
    const x = Math.cos(a) * r, y = Math.sin(a) * r * 0.72;
    b.oval(pellets, x, y, 14, 14, i % 3 ? "38FFD88A" : "2C9CFFE8");
    b.oval(pellets, x, y, 5.5, 5.5, i % 3 ? "FFE6A0" : "C8FFF8");
  }
  const goldFish = b.group("Feeding fish", 0, 0, burstCenter);
  for (let i = 0; i < 5; i++) {
    const a = i * TAU / 5;
    const x = Math.cos(a) * 62, y = Math.sin(a) * 42;
    const f = b.group("Feed fish " + i, x, y, goldFish, { 15: a + Math.PI / 2 });
    b.path(f, "FFC86A", [
      [-13, 0], [-4, -5, 5, -4, 11, 0], [5, 4, -4, 5, -13, 0],
    ]);
    b.path(f, "FFE4A0", [[11, 0], [19, -6], [16, 0], [19, 6], [11, 0]]);
  }
  const burstCore = b.oval(burstCenter, 0, 0, 84, 84, "40FFE6A8");

  // ---------- foreground kelp and coral shelf ----------
  const kelps = [];
  for (const [i, [x, y, h, s]] of [
    [26, 472, 188, 1], [64, 480, 152, 0.9], [112, 476, 128, 0.78],
    [430, 482, 156, 0.82], [458, 486, 116, 0.68], [688, 486, 132, 0.76],
    [742, 470, 176, 1.04], [778, 480, 144, 0.9], [704, 482, 120, 0.76],
  ].entries()) {
    const k = b.group("Kelp " + i, x, y, 0, { 16: s, 17: s });
    b.path(k, [0, 0, 0, -h, "A83E9B78", "8C4FA67A", "245A8462"], [
      [0, 0], [-10, -h * 0.3, 12, -h * 0.62, -4, -h],
      [18, -h * 0.7, 26, -h * 0.35, 14, 0],
    ]);
    b.path(k, "6FC798", [[-2, -h * 0.18], [-22, -h * 0.42, -28, -h * 0.58, -16, -h * 0.66],
      [-24, -h * 0.5, -18, -h * 0.3, -2, -h * 0.18]], 0, { 18: 0.55 });
    b.path(k, "A8E8B8", [[2, -h * 0.45], [22, -h * 0.7, 24, -h * 0.86, 14, -h * 0.94],
      [18, -h * 0.76, 14, -h * 0.58, 2, -h * 0.45]], 0, { 18: 0.5 });
    kelps.push(k);
  }
  // Warm coral branches on the left shelf corner.
  const coralL = b.group("Coral left", 52, 410);
  for (const [a, len, w] of [[-0.5, 72, 9], [-0.15, 98, 10], [0.2, 84, 9], [0.52, 62, 8]]) {
    b.path(coralL, "C6625A", [[0, 0], [Math.sin(a) * len * 0.45, -len * 0.55],
      [Math.sin(a) * len, -len * Math.cos(a * 0.6)]], w);
    b.path(coralL, "FFB58E", [[Math.sin(a) * len * 0.9, -len * 0.85],
      [Math.sin(a) * len * 1.05 - 6, -len * 1.03], [Math.sin(a) * len * 1.04 + 7, -len * 0.93]], 0);
  }
  // Right foreground coral fan.
  const coralR = b.group("Coral right", 758, 442);
  for (const [a, len] of [[-0.8, 92], [-0.35, 122], [0.1, 106], [0.5, 80], [0.85, 58]]) {
    b.path(coralR, "B55C68", [[0, 0], [Math.sin(a) * len * 0.4, -len * 0.54],
      [Math.sin(a) * len, -len * Math.cos(a * 0.6)]], 8);
    b.path(coralR, "FF9CB8", [[Math.sin(a) * len * 0.92, -len * 0.84],
      [Math.sin(a) * len * 1.03 - 5, -len * 1.02], [Math.sin(a) * len * 1.02 + 6, -len * 0.9]], 0, { 18: 0.7 });
  }
  // Foreground coral fan, sea grass, starfish and glowing polyps (front of shelf).
  const coralMid = b.group("Coral middle", 414, 468);
  for (const [a, len, col, w] of [[-0.95, 54, "B85A6A", 7], [-0.55, 76, "D87674", 8],
    [-0.1, 88, "C96480", 8], [0.34, 70, "E89480", 7], [0.78, 48, "C06A88", 6]]) {
    b.path(coralMid, col, [[0, 0], [Math.sin(a) * len * 0.42, -len * 0.56],
      [Math.sin(a) * len * 0.82, -len * 0.86], [Math.sin(a) * len, -len * Math.cos(a * 0.5)]], w);
    b.path(coralMid, "2A5668", [[0, 0], [Math.sin(a) * len * 0.42, -len * 0.56]], 2, { 18: 0.35 });
    b.oval(coralMid, Math.sin(a) * len, -len * Math.cos(a * 0.5), 8, 8, "B8FFE8");
  }
  // Sea grass blades.
  const grass = b.group("Sea grass", 330, 482);
  for (const [a, len, col] of [[-0.55, 46, "4F9A72"], [-0.18, 62, "6FC890"], [0.2, 54, "58AA80"],
    [0.58, 40, "7AD09A"]]) {
    b.path(grass, col, [[0, 0], [Math.sin(a) * len * 0.35, -len * 0.5],
      [Math.sin(a) * len, -len * Math.cos(a * 0.55)], [Math.sin(a) * len * 0.55 + 5, -len * 0.42],
      [2, 0]], 0, { 18: 0.85 });
  }
  // Starfish on the shelf.
  const star = b.group("Starfish", 366, 468, 0, { 15: 0.28 });
  b.path(star, "E88A6A", [
    [0, -14], [4, -4], [15, -5], [7, 3], [10, 13], [0, 7], [-10, 13], [-7, 3], [-15, -5], [-4, -4],
  ]);
  b.oval(star, 0, 1, 5, 5, "FFD0A0");
  // Glowing polyps along the front shelf edge.
  for (const [x, y, d] of [[14, 470, 8], [120, 472, 6], [286, 476, 7], [398, 478, 6],
    [676, 464, 7], [784, 458, 6]]) {
    b.oval(0, x, y, d * 2.8, d * 2.8, "30B8FFF0");
    b.oval(0, x, y, d, d, "A8FFE8");
    b.oval(0, x - d * 0.2, y - d * 0.2, d * 0.35, d * 0.35, "FFFFFF", { 18: 0.8 });
  }
  // Foreground rock shelf behind kelp roots.
  b.path(0, [200, 420, 200, 520, "17384A", "0D2434", "081724"], [
    [-20, 486], [30, 466], [88, 462], [148, 476], [220, 470], [292, 482],
    [354, 472], [404, 480], [430, 480], [-20, 480],
  ]);
  b.path(0, "4D7885", [[0, 470], [88, 462], [148, 476], [220, 470], [292, 482], [354, 472]], 2, { 18: 0.35 });
  // Right shelf fragment.
  b.path(0, "0A1A28", [
    [664, 480], [684, 468], [726, 458], [772, 462], [812, 454], [812, 480],
  ]);
  b.path(0, "3E6878", [[684, 468], [726, 458], [772, 462], [812, 454]], 1.8, { 18: 0.32 });
  // Small glowing polyps on the shelf.
  const coralTips = [];
  for (const [x, y, d] of [[14, 458, 8], [118, 470, 6], [286, 470, 7], [378, 474, 6], [700, 464, 7], [784, 458, 6]]) {
    b.oval(0, x, y, d * 1.8, d * 1.8, "30B8FFF0");
    const tip = b.oval(0, x, y, d, d, "9CFFE8");
    coralTips.push(tip);
  }

  // ---------- hero manta host ----------
  const mantaHost = b.add(92, {
    4: "Blue Manta", 5: 0, 197: 1, 13: 480, 14: 202, 15: Math.PI - 0.15,
    16: 0.95, 17: 0.95, 18: 1,
  });
  b.add(96, { 5: mantaHost, 198: 0, 199: 1, 201: 1 });
  // Manta shadow floats below it, behind the body.
  const mantaShadow = b.oval(0, 484, 238, 204, 52, "26071A2A", { 15: -0.08 });

  // ---------- diving bell ----------
  const bellSwing = b.group("Bell swing", 248, 18);
  // Chain links.
  for (let y = 0; y < 198; y += 15) {
    b.oval(bellSwing, 0, y + 7, 7, 12, "8C7B5E");
    b.oval(bellSwing, 0, y + 7, 3.4, 7, "1A2A38");
  }
  const bell = b.group("Diving bell", 0, 204, bellSwing);
  // Brass rim and porthole, diver silhouette, lamp and glass.
  ringAt(b, bell, 0, 4, 50, "E4BE7C", 5);
  b.oval(bell, 0, 4, 34, 34, "FFE8A8", { 18: 0.9 });
  // tiny diver silhouette in the porthole
  b.oval(bell, -2, 1, 10, 10, "0A1E2E");
  b.path(bell, "0A1E2E", [[-8, 14], [-6, 7], [0, 5], [6, 8], [8, 14]], 0);
  const bellGlass = b.add(3, { 5: bell, 13: 0, 14: 4 });
  b.add(4, { 5: bellGlass, 20: 36, 21: 36 });
  const bellGlassStops = radial(b, bellGlass, -8, -10, 10, 12, ["E8FFF4", "62D8C8", "1A5268"]);
  b.oval(bell, 0, 4, 44, 44, "35FFE8A8");
  // Bell dome and skirt.
  b.path(bell, [0, -58, 0, 32, "E4BE7C", "B8854F", "7A5A3E"], [
    [-34, 12], [-42, -6, -32, -28, 0, -30], [32, -28, 42, -6, 34, 12],
    [24, 20, -24, 20, -34, 12],
  ]);
  b.path(bell, "FFE8B4", [[-30, -8], [-22, -22, -6, -28, 12, -28]], 3, { 18: 0.55 });
  b.rect(bell, 0, 22, 88, 12, 5, "8A6848");
  b.rect(bell, 0, 29, 76, 4, 2, "D5AC76", { 18: 0.6 });
  for (const x of [-32, -16, 16, 32]) b.oval(bell, x, 18, 4.4, 4.4, "F4D398");
  b.path(bell, "9C7A56", [[0, -28], [0, -42]], 5);
  // Lamp cone below the bell.
  const bellBeam = b.group("Bell lamp beam", 0, 8, bell, { 15: 0.18, 18: 0.45 });
  b.path(bellBeam, [0, 0, 0, 210, "66FFE3A0", "2ECCFFE8", "00CCFFE8"], [
    [-10, 2], [72, 188], [-78, 196], [-16, 4],
  ]);

  // Hanging bubbles (ambient bob) and lamp glow.
  const bellBubbles = b.group("Bell bubbles", 0, 0, bellSwing);
  for (let i = 0; i < 6; i++) {
    const x = 22 + (i % 3) * 12, y = 150 - i * 19;
    b.oval(bellBubbles, x, y, 8 + (i % 3) * 3, 8 + (i % 3) * 3, "38CCFFF4");
    b.oval(bellBubbles, x - 1, y - 1, 3, 3, "D9FFFFFF");
  }
  const bellGlow = b.oval(bell, 0, 2, 74, 74, "26FFE6A8");

  // ---------- near fish school ----------
  const schoolNear = b.group("Near fish school", 478, 292);
  for (let i = 0; i < 14; i++) {
    const x = ((i * 97) % 180) - 90;
    const y = (((i * 53) % 86) - 43) * 0.8;
    const s = 0.65 + (i % 4) * 0.16;
    const f = b.group("Near fish " + i, x, y, schoolNear, { 15: ((i * 37) % 50 - 25) * 0.012, 16: s, 17: s });
    b.path(f, i % 3 === 0 ? "FFD08A" : "8FD8D8", [
      [-12, 0], [-4, -5, 5, -4, 11, 0], [5, 4, -4, 5, -12, 0],
    ], 0, { 18: 0.88 });
    b.path(f, i % 3 === 0 ? "FFE8B8" : "C8F4F0", [[11, 0], [19, -6], [16, 0], [19, 6], [11, 0]], 0, { 18: 0.82 });
  }

  // ---------- current streamers ----------
  const currentA = b.group("Current A", 0, 0, 0, { 18: 0.4 });
  for (const [y, x0, x1, bend] of [[128, 40, 560, -18], [186, 110, 700, 14],
    [258, 20, 520, -12], [326, 180, 760, 20], [382, 50, 430, -16]]) {
    b.path(currentA, "8CE8FFF8", [
      [x0, y], [x0 + 170, y + bend, x0 + 320, y - bend, x1, y + bend * 0.4],
    ], 2.4, { 18: 0.65 });
  }
  const currentB = b.group("Current B", 0, 0, 0, { 18: 0.25 });
  for (const [y, x0, x1, bend] of [[108, 260, 760, 16], [226, 300, 780, -18], [360, 240, 680, 12]]) {
    b.path(currentB, "A8F8F2E8", [
      [x0, y], [x0 + 150, y - bend, x0 + 300, y + bend, x1, y - bend * 0.5],
    ], 1.8, { 18: 0.6 });
  }

  // ---------- god rays ----------
  const rays = [];
  for (const [i, [x, topW, botW, len, rot]] of [
    [128, 26, 86, 384, 0.08], [272, 20, 70, 420, 0.05],
    [424, 30, 96, 448, 0.02], [586, 24, 82, 420, -0.04], [706, 18, 62, 372, -0.08],
  ].entries()) {
    const g = b.group("God ray " + i, x, -20, 0, { 15: rot, 18: 0.5 });
    b.path(g, [0, 0, 0, len, "46D8FFF4", "22B0F0E8", "00A0E0E0"], [
      [-topW * 0.5, 0], [topW * 0.5, 0], [botW * 0.5, len], [-botW * 0.5, len],
    ]);
    rays.push(g);
  }

  // ---------- coral arch and reef structures ----------
  // Thick stroked arch with lighter rim and coral growth.
  b.path(0, [180, 180, 190, 480, "1C4E60", "123B4E", "0B283A"], [
    [64, 490], [80, 356, 86, 244, 132, 194], [174, 148, 244, 148, 286, 196],
    [324, 244, 322, 360, 336, 490],
  ], 50);
  b.path(0, "6FB8BE", [
    [80, 430], [84, 354, 92, 244, 138, 196], [176, 152, 240, 152, 280, 198],
    [300, 222, 312, 260, 318, 300],
  ], 3, { 18: 0.42 });
  b.path(0, "32C8D8C8", [
    [116, 252], [134, 220, 162, 200, 192, 192],
  ], 2, { 18: 0.55 });
  // Coral fans growing on the arch crown.
  const archCoral = b.group("Arch coral", 206, 148);
  for (const [a, len, col] of [[-0.7, 32, "D06A70"], [-0.25, 46, "E68178"], [0.2, 40, "C75E70"], [0.65, 28, "F0A078"]]) {
    b.path(archCoral, col, [[0, 4], [Math.sin(a) * len * 0.5, -len * 0.58],
      [Math.sin(a) * len, -len * Math.cos(a * 0.6)]], 6);
    b.oval(archCoral, Math.sin(a) * len, -len * Math.cos(a * 0.6), 8, 8, "FFE0B8");
  }
  // Rock texture boulders at the arch feet.
  b.path(0, "0F2E40", [[20, 480], [46, 438], [94, 434], [128, 456], [144, 480]]);
  b.path(0, "154054", [[256, 480], [272, 448], [318, 440], [350, 462], [356, 480]]);
  b.path(0, "3C7380", [[46, 438], [94, 434], [128, 456]], 2, { 18: 0.35 });

  // Coral garden clusters behind the arch.
  const coralGlow = [];
  for (const [x, y, s] of [[146, 432, 1], [306, 424, 0.85], [604, 450, 0.95], [690, 436, 0.72]]) {
    const g = b.group("Coral cluster", x, y, 0, { 16: s, 17: s });
    for (const [a, len, col] of [[-0.9, 46, "B8525E"], [-0.45, 62, "CC6E68"], [0.05, 74, "B65C78"],
      [0.48, 56, "E28A78"], [0.88, 40, "C56682"]]) {
      b.path(g, col, [[0, 0], [Math.sin(a) * len * 0.45, -len * 0.58],
        [Math.sin(a) * len, -len * Math.cos(a * 0.55)]], 7);
      b.path(g, "2A5668", [[0, 0], [Math.sin(a) * len * 0.45, -len * 0.58]], 2.4, { 18: 0.35 });
      const tip = b.oval(g, Math.sin(a) * len, -len * Math.cos(a * 0.55), 9, 9, "9CFFE8");
      coralGlow.push(tip);
    }
  }

  // Sunken columns and far reef silhouettes.
  for (const [x, w, h, r] of [[500, 34, 132, -0.06], [556, 28, 104, 0.1], [632, 40, 154, -0.03]]) {
    b.rect(0, x, 420 - h * 0.36, w, h, 5, "245268", { 15: r, 18: 0.72 });
    b.rect(0, x, 420 - h * 0.72, w + 14, 12, 4, "2F6074", { 15: r, 18: 0.78 });
    b.rect(0, x, 420 - h * 0.2, w + 10, 8, 3, "1C4558", { 15: r, 18: 0.8 });
  }
  b.path(0, "153A4E", [
    [360, 480], [402, 430], [452, 438], [486, 410], [548, 432], [604, 402],
    [664, 430], [730, 408], [800, 434], [800, 480],
  ]);

  // Far school behind the columns.
  const schoolFar = b.group("Far fish school", 196, 148);
  for (let i = 0; i < 11; i++) {
    const x = ((i * 71) % 126) - 63;
    const y = (((i * 43) % 74) - 37) * 0.7;
    const s = 0.42 + (i % 3) * 0.12;
    const f = b.group("Far fish " + i, x, y, schoolFar, { 15: ((i * 29) % 40 - 20) * 0.01, 16: s, 17: s });
    b.path(f, "6FB8C8", [[-11, 0], [-4, -5, 4, -4, 10, 0], [4, 4, -4, 5, -11, 0]], 0, { 18: 0.55 });
    b.path(f, "6FB8C8", [[10, 0], [18, -5], [15, 0], [18, 5], [10, 0]], 0, { 18: 0.5 });
  }

  // ---------- water backdrop layers (light glow, particles, deepest gradient last) ----------
  const topGlowShape = b.add(3, { 5: 0, 13: 240, 14: 20 });
  b.add(4, { 5: topGlowShape, 20: 520, 21: 300 });
  const topFill = b.add(20, { 5: topGlowShape });
  const topGrad = b.add(17, { 5: topFill, 42: 0, 33: 0, 34: 260, 35: 150 });
  const glowStops = [
    b.add(19, { 5: topGrad, 38: rgb("3CB8FFF0"), 39: 0 }),
    b.add(19, { 5: topGrad, 38: rgb("1C6CE0E0"), 39: 0.5 }),
    b.add(19, { 5: topGrad, 38: rgb("006CE0E0"), 39: 1 }),
  ];

  // ambient particles
  const plankton = b.group("Plankton", 0, 0, 0, { 18: 0.6 });
  for (let i = 0; i < 16; i++) {
    const x = (i * 127 + 23) % 790, y = (i * 83 + 37) % 410 + 20;
    b.oval(plankton, x, y, 3 + (i % 3), 3 + (i % 3), i % 4 ? "99D8FFF4" : "B8FFE6A8");
  }

  const bg = b.rect(0, 400, 240, 800, 480, 0, [0, -240, 0, 240, "19748A", "10506E", "0B2F4C", "071C32"]);
  const bgStopIds = bg.color;

  // ---------- state tracks ----------
  const palettes = [
    { // 平静
      bg: ["1B6E86", "14526F", "0D3452", "08203A"], glow: ["3CA8F4F0", "1C68DCE0", "0068DCE0"],
      button: ["0F3444", "1B6878", "1A4560", "0D2A3C"], buttonRing: ["8A765D", "D0B276", "7C6A55", "77614E"],
      pearl: ["9CE8E8", "7CF0D8", "70B8D8", "78C8C8"], halo: [0.12, 0.55, 0.12, 0.2],
      coral: ["8A4E62", "9A6470", "8A5C72", "A66C74", "9A5870"],
      tips: ["7FD8D8", "88E8D8", "78C8E0", "94E0D0", "84D4D8", "7CC8D8"],
      ray: 0.27, beam: 0.3, current: 0.18, mantaBase: [500, 166, Math.PI - 0.1, 0.9],
      mantaX: 18, mantaY: 10, mantaRot: 0.04, mantaScale: 0.015, mantaCycles: 1,
      school: [0.925, 12, 6, -0.04], farSchool: [0.94, 22, 8, -0.02],
      kelpAmp: 0.035, kelpCycles: 1, bellAmp: 0.016, bellCycles: 1,
      currentAmp: 10, currentCycles: 1, coralScale: 0.88, glass: ["D8FFF4", "62D8C8", "1A5268"],
    },
    { // 涌流 (default)
      bg: ["1F8A96", "14687E", "0E4260", "081F3A"], glow: ["48D0FFF4", "2488F0D8", "0088F0D8"],
      button: ["123B4C", "1E8C86", "1A4A6A", "102F42"], buttonRing: ["A58D62", "F0D29A", "8A765A", "877256"],
      pearl: ["9CFFF0", "7CFFE0", "78F0C8", "8CE0E8"], halo: [0.1, 0.82, 0.1, 0.24],
      coral: ["C8626A", "E28A78", "D06A82", "F0A078", "D87888"],
      tips: ["9CFFF0", "B8FFE8", "A0FFF4", "C8FFE0", "B0FFF0", "A8FFE8"],
      ray: 0.55, beam: 0.6, current: 0.42, mantaBase: [468, 204, Math.PI - 0.15, 0.95],
      mantaX: 62, mantaY: 24, mantaRot: 0.1, mantaScale: 0.025, mantaCycles: 2,
      school: [0.98, 44, 18, 0.11], farSchool: [0.98, 42, 14, 0.05],
      kelpAmp: 0.085, kelpCycles: 2, bellAmp: 0.034, bellCycles: 2,
      currentAmp: 26, currentCycles: 1, coralScale: 1, glass: ["E8FFF4", "6CE8D0", "1A5E70"],
    },
    { // 风暴
      bg: ["1A3B66", "102C55", "0E1E46", "07132C"], glow: ["44FF9CC8", "246A5AC8", "006A5AC8"],
      button: ["1B3354", "2A3F6A", "B44678", "14263F"], buttonRing: ["8D7795", "8A7CA8", "FFD0B0", "80709A"],
      pearl: ["9CC8FF", "98B8E8", "FF9CC8", "9CC8E8"], halo: [0.12, 0.18, 0.88, 0.2],
      coral: ["A85C7A", "C46A86", "E07A94", "D0708A", "B85C7E"],
      tips: ["9CFFD8", "FFB8D8", "9CE8FF", "FFD0B0", "A8FFF0", "C8E8FF"],
      ray: 0.68, beam: 0.48, current: 0.55, mantaBase: [452, 228, Math.PI - 0.2, 0.98],
      mantaX: 44, mantaY: 40, mantaRot: 0.18, mantaScale: 0.03, mantaCycles: 3,
      school: [0.9, 68, 30, 0.19], farSchool: [0.88, 58, 22, 0.1],
      kelpAmp: 0.14, kelpCycles: 3, bellAmp: 0.07, bellCycles: 3,
      currentAmp: 34, currentCycles: 2, coralScale: 1.1, glass: ["FFE8F4", "FF8CB8", "3A2A5E"],
    },
  ];
  const bellBaseY = bellSwing;
  for (let si = 0; si < 3; si++) {
    const t = states[si];
    const pal = palettes[si];
    // Controls
    for (let bi = 0; bi < 3; bi++) {
      const item = buttons[bi];
      const sel = bi === si;
      t.push([item.semantic, 997, [[0, sel]]]);
      t.push([item.button.color, 37, [[0, rgb(pal.button[bi])]]]);
      t.push([item.ring.color, 37, [[0, rgb(pal.buttonRing[bi])]]]);
      t.push([item.icon, 18, [[0, sel ? 1 : 0.62]]]);
      t.push([item.halo, 18, wave(D, sel ? pal.halo[bi] * 0.72 : 0, sel ? pal.halo[bi] * 0.26 : 0, 1, 0.2, 12)]);
      t.push([item.halo, 16, [[0, sel ? 1 : 0.72]]]);
      t.push([item.halo, 17, [[0, sel ? 1 : 0.72]]]);
    }
    t.push([feedButton.color, 37, [[0, rgb("C4544A")]]]);
    t.push([feedRing.color, 37, [[0, rgb(pal.buttonRing[3])]]]);
    // Water palette
    for (let k = 0; k < 4; k++) t.push([bgStopIds[k], 38, [[0, rgb(pal.bg[k])]]]);
    for (let k = 0; k < 3; k++) t.push([glowStops[k], 38, [[0, rgb(pal.glow[k])]]]);
    // Manta host
    t.push([mantaHost, 13, wave(D, pal.mantaBase[0], pal.mantaX, 1, 0.05, 24)]);
    t.push([mantaHost, 14, wave(D, pal.mantaBase[1], pal.mantaY, pal.mantaCycles, 0.12, 24)]);
    t.push([mantaHost, 15, wave(D, pal.mantaBase[2], pal.mantaRot, 1, 0.08, 24)]);
    const scaleKeys = wave(D, pal.mantaBase[3], pal.mantaScale, 1, 0.2, 16);
    t.push([mantaHost, 16, scaleKeys]);
    t.push([mantaHost, 17, scaleKeys.map(([f, v]) => [f, v])]);
    t.push([mantaShadow.id, 13, wave(D, 484, pal.mantaX * 0.7, 1, 0.05, 20)]);
    t.push([mantaShadow.id, 18, wave(D, 0.14, 0.05, pal.mantaCycles, 0.12, 12)]);
    // Bell swing
    t.push([bellSwing, 15, wave(D, 0, pal.bellAmp, pal.bellCycles, 0.16, 24)]);
    t.push([bellBeam, 18, wave(D, pal.beam, pal.beam * 0.28, 1, 0.1, 16)]);
    t.push([bellBeam, 15, wave(D, 0.18, 0.08 + si * 0.04, 1, 0.2, 16)]);
    pal.glass.forEach((c, k) => t.push([bellGlassStops[k], 38, [[0, rgb(c)]]]));
    t.push([bellGlow.id, 18, [[0, si === 0 ? 0.18 : si === 1 ? 0.34 : 0.46]]]);
    // Fish schools
    t.push([schoolNear, 13, wave(D, 478, pal.school[1], 1, 0.1, 24)]);
    t.push([schoolNear, 14, wave(D, 292, pal.school[2], 2, 0.22, 24)]);
    t.push([schoolNear, 15, wave(D, pal.school[3], 0.05, 1, 0.02, 16)]);
    t.push([schoolNear, 16, [[0, pal.school[0]]]]);
    t.push([schoolNear, 17, [[0, pal.school[0]]]]);
    t.push([schoolNear, 18, [[0, si === 2 ? 0.75 : 0.95]]]);
    t.push([schoolFar, 13, wave(D, 196, pal.farSchool[1], 1, 0.35, 24)]);
    t.push([schoolFar, 14, wave(D, 148, pal.farSchool[2], 2, 0.1, 20)]);
    t.push([schoolFar, 15, wave(D, pal.farSchool[3], 0.04, 1, 0.1, 12)]);
    t.push([schoolFar, 16, [[0, pal.farSchool[0]]]]);
    t.push([schoolFar, 17, [[0, pal.farSchool[0]]]]);
    // Currents
    t.push([currentA, 13, wave(D, 0, pal.currentAmp, pal.currentCycles, 0.1, 20)]);
    t.push([currentA, 18, wave(D, pal.current, pal.current * 0.3, 1, 0.15, 16)]);
    t.push([currentB, 13, wave(D, 0, pal.currentAmp * 0.8, pal.currentCycles, 0.55, 20)]);
    t.push([currentB, 18, wave(D, pal.current * 0.7, pal.current * 0.2, 1, 0.45, 16)]);
    // God rays
    for (const [ri, ray] of rays.entries()) {
      t.push([ray, 18, wave(D, pal.ray * (0.82 + (ri % 3) * 0.1), pal.ray * 0.22, 1 + (ri % 2), ri * 0.17, 16)]);
      t.push([ray, 15, wave(D, [-0.08, 0.05, 0.02, -0.04, -0.08][ri] + 0.06, 0.015 + si * 0.012,
        1, ri * 0.2, 16)]);
      t.push([ray, 13, wave(D, [128, 272, 424, 586, 706][ri], 8 + si * 5, 1, ri * 0.16, 16)]);
    }
    // Kelp and corals
    for (const [ki, kelp] of kelps.entries()) {
      t.push([kelp, 15, wave(D, 0, pal.kelpAmp, pal.kelpCycles, ki * 0.17, 20)]);
    }
    t.push([coralL, 15, wave(D, 0, pal.kelpAmp * 0.45, pal.kelpCycles, 0.12, 16)]);
    t.push([coralR, 15, wave(D, 0, -pal.kelpAmp * 0.45, pal.kelpCycles, 0.4, 16)]);
    for (const [i, cluster] of [coralGlow[0], coralGlow[1], coralGlow[2], coralGlow[3]].entries()) {
      // Colour luminous tips and gently open the coral garden.
      for (let j = 0; j < 5; j++) {
        const tip = coralGlow[i * 5 + j];
        if (tip) t.push([tip.color, 37, [[0, rgb(pal.tips[(i + j) % pal.tips.length])]]]);
      }
    }
    t.push([plankton, 13, wave(D, 0, 12 + si * 8, 1, 0.2, 16)]);
    t.push([plankton, 18, wave(D, 0.35 + si * 0.12, 0.14, 2, 0.1, 12)]);
  }

  // Ambient layer: bubbles, lamp pulse, drifting plankton and bell glow.
  ambientWave(bellBubbles, 14, 0, 11, 2, 0.08, 16);
  ambientWave(bellBubbles, 13, 0, 4, 1, 0.22, 12);
  ambientWave(bellBubbles, 18, 0.72, 0.24, 2, 0.3, 12);
  ambientWave(bellGlow.id, 16, 1, 0.18, 3, 0.1, 16);
  ambientWave(bellGlow.id, 17, 1, 0.18, 3, 0.1, 16);
  ambientWave(plankton, 14, 0, 7, 2, 0.4, 16);
  ambientWave(burstCore.id, 18, 0.7, 0.28, 3, 0.1, 12);

  // Feeding clip: burst, pellets and feeding halo fade in and out once.
  feedTracks.push([feedBurst, 18, [[0, 0], [6, 0.95], [76, 0.9], [120, 0]]]);
  feedTracks.push([feedBurst, 16, [[0, 0.5], [24, 1.12], [80, 1], [120, 0.88]]]);
  feedTracks.push([feedBurst, 17, [[0, 0.5], [24, 1.12], [80, 1], [120, 0.88]]]);
  feedTracks.push([feedBurst, 15, [[0, 0], [60, 0.16], [120, 0]]]);
  feedTracks.push([rippleA, 16, [[0, 0.2], [18, 1.15], [80, 1.55], [120, 1.75]]]);
  feedTracks.push([rippleA, 17, [[0, 0.2], [18, 1.15], [80, 1.55], [120, 1.75]]]);
  feedTracks.push([rippleA, 18, [[0, 0.9], [56, 0.5], [120, 0]]]);
  feedTracks.push([rippleB, 16, [[0, 0.12], [24, 0.9], [90, 1.35], [120, 1.5]]]);
  feedTracks.push([rippleB, 17, [[0, 0.12], [24, 0.9], [90, 1.35], [120, 1.5]]]);
  feedTracks.push([rippleB, 18, [[0, 0.6], [62, 0.35], [120, 0]]]);
  feedTracks.push([pellets, 15, [[0, 0], [120, 0.8]]]);
  feedTracks.push([pellets, 16, [[0, 0.3], [28, 1.12], [120, 1.22]]]);
  feedTracks.push([pellets, 17, [[0, 0.3], [28, 1.12], [120, 1.22]]]);
  feedTracks.push([goldFish, 15, [[0, -0.3], [120, 0.5]]]);
  feedTracks.push([feedHalo, 18, [[0, 0], [8, 0.85], [60, 0.45], [120, 0]]]);
  feedTracks.push([feedHalo, 16, [[0, 0.7], [20, 1.18], [120, 0.9]]]);
  feedTracks.push([feedHalo, 17, [[0, 0.7], [20, 1.18], [120, 0.9]]]);

  // ---------- clips ----------
  for (const [i, tracks] of states.entries()) b.clip(MODES[i], D, clampOpacity(tracks), 1);
  b.clip("Ambient", D, clampOpacity(ambient), 1);
  b.clip("Idle", 60, [], 1);
  b.clip("Feed", 120, clampOpacity(feedTracks), 0);

  // ---------- state machine ----------
  b.add(53, { 55: "Tideglass Grotto" });
  b.add(56, { 138: "tide", 140: 1 });
  b.add(58, { 138: "feed" });
  // Current: tide number picks one of three looping clips.
  b.add(57, { 138: "Current" });
  for (let i = 0; i < 3; i++) b.add(61, { 149: i });
  b.add(63);
  b.add(62);
  for (let i = 0; i < 3; i++) {
    b.add(65, { 151: i });
    b.add(70, { 155: 0, 156: 0, 157: i });
  }
  b.add(64);
  // Ambient: always loops.
  b.add(57, { 138: "Ambient" });
  b.add(61, { 149: 3 });
  b.add(62);
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  // Feeding: Idle (state 0) <-> Feed one-shot (state 1) on trigger.
  b.add(57, { 138: "Feeding" });
  b.add(61, { 149: 4 });
  b.add(61, { 149: 5 });
  b.add(65, { 151: 0, 152: 12, 160: 100 });
  b.add(62);
  b.add(65, { 151: 1 });
  b.add(68, { 155: 1 });
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);
  // Listeners: click and semantic tap share one write each.
  for (let i = 0; i < 3; i++) {
    b.add(654, { 138: MODES[i], 224: buttons[i].button.id });
    b.add(658, { 965: 6 });
    b.add(669, { 965: 16 });
    b.add(670);
    b.add(118, { 227: 0, 229: i });
  }
  b.add(654, { 138: "投喂", 224: feedButton.id });
  b.add(658, { 965: 6 });
  b.add(669, { 965: 16 });
  b.add(670);
  b.add(115, { 227: 1 });

  // Append the child manta artboard records after the root scene.
  b.records.push(...manta.records.slice(1));
  return b.bytes();
}
