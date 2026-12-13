// Original koi pond vector scene with bone-skinned koi in nested artboards.
import { Board, rgb } from "./format.mjs";

const PI = Math.PI;
const TAU = PI * 2;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

// Pack 4 uint8 channels LSB-first for Rive Weight/CubicWeight bitfields.
function pack4(a, b = 0, c = 0, d = 0) {
  return ((a & 255) | ((b & 255) << 8) | ((c & 255) << 16) | ((d & 255) << 24)) >>> 0;
}

// Periodic sine keyframes; integer `cycles` yields a seamless loop over `duration`.
function waveKeys(duration, base, amp, cycles = 1, phase = 0, steps = 36) {
  return Array.from({ length: steps + 1 }, (_, i) => [
    Math.round((duration * i) / steps),
    base + amp * Math.sin(TAU * ((i / steps) * cycles + phase)),
  ]);
}

function paintRadial(b, parent, x1, y1, x2, y2, colors) {
  const fill = b.add(20, { 5: parent });
  const grad = b.add(17, { 5: fill, 42: x1, 33: y1, 34: x2, 35: y2 });
  return colors.map((c, i) => b.add(19, { 5: grad, 38: rgb(c), 39: i / (colors.length - 1) }));
}

// Child artboard with centered origin (0.5, 0.5) and clipping disabled (196: 0).
// Local orientation: nose faces -X (-148, 0), tail extends to +X (+204, 0).
function buildKoiBoard(name, palette, phaseShift = 0) {
  const b = new Board(name, 440, 260, { 11: 0.5, 12: 0.5, 196: 0, 236: undefined });
  const tracks = [];
  const DUR = 180; // 3.0s at 60fps

  // 6-bone spine chain along +X from head to caudal tip.
  const joints = [-146, -86, -24, 38, 96, 150, 204];
  const boneCount = joints.length - 1;
  const boneCenters = Array.from({ length: boneCount }, (_, i) => (joints[i] + joints[i + 1]) * 0.5);

  const bones = [];
  bones.push(b.add(41, { 4: "SpineRoot", 5: 0, 90: joints[0], 91: 0, 89: joints[1] - joints[0], 15: 0 }));
  for (let i = 1; i < boneCount; i++) {
    bones.push(b.add(40, { 4: "Spine" + i, 5: bones[i - 1], 89: joints[i + 1] - joints[i], 15: 0 }));
  }

  // Smoothstep 2-bone skin weights by X; tendon indices are 1-based (0 = identity).
  function weightsAt(x) {
    if (x <= boneCenters[0]) return { v: pack4(255), idx: pack4(1) };
    const last = boneCount - 1;
    if (x >= boneCenters[last]) return { v: pack4(255), idx: pack4(last + 1) };
    let k = 0;
    while (k < last - 1 && x > boneCenters[k + 1]) k++;
    const t = clamp((x - boneCenters[k]) / (boneCenters[k + 1] - boneCenters[k]), 0, 1);
    const s = t * t * (3 - 2 * t);
    const w1 = Math.round(s * 255);
    const w0 = 255 - w1;
    if (w1 === 0) return { v: pack4(255), idx: pack4(k + 1) };
    if (w0 === 0) return { v: pack4(255), idx: pack4(k + 2) };
    return { v: pack4(w0, w1), idx: pack4(k + 1, k + 2) };
  }

  // Bind PointsPath in artboard space (identity Skin) with per-bone bind transforms on Tendons.
  function skinnedPath(paint, segments, stroke = 0, extra = {}) {
    const shapeId = b.add(3, { 5: 0, ...extra });
    const pathId = b.add(16, { 5: shapeId, 32: stroke ? 0 : 1 });

    const skinId = b.add(43, { 5: pathId, 104: 1, 105: 0, 106: 0, 107: 1, 108: 0, 109: 0 });
    for (let i = 0; i < boneCount; i++) {
      b.add(44, {
        5: skinId,
        95: bones[i],
        96: 1, 97: 0, 98: 0, 99: 1, 100: joints[i], 101: 0,
      });
    }

    const points = [];
    for (let i = 0; i < segments.length; i++) {
      const s = segments[i];
      const [x, y] = s.slice(-2);
      const point = { 24: x, 25: y, 5: pathId };
      if (s.length === 6) {
        const prev = points.at(-1);
        prev[86] = Math.atan2(s[1] - prev[25], s[0] - prev[24]);
        prev[87] = Math.hypot(s[0] - prev[24], s[1] - prev[25]);
        prev._ox = s[0];
        point[84] = Math.atan2(s[3] - y, s[2] - x);
        point[85] = Math.hypot(s[2] - x, s[3] - y);
        point._ix = s[2];
      }
      if (!stroke && i && i === segments.length - 1 && x === points[0][24] && y === points[0][25]) {
        Object.assign(points[0], point);
      } else {
        points.push(point);
      }
    }

    for (const v of points) {
      const ix = v._ix ?? v[24];
      const ox = v._ox ?? v[24];
      delete v._ix;
      delete v._ox;
      const isCubic = 84 in v || 86 in v;
      const vid = b.add(isCubic ? 6 : 5, v);
      const pw = weightsAt(v[24]);
      if (isCubic) {
        const iw = weightsAt(ix);
        const ow = weightsAt(ox);
        b.add(46, {
          5: vid,
          102: pw.v, 103: pw.idx,
          110: iw.v, 111: iw.idx,
          112: ow.v, 113: ow.idx,
        });
      } else {
        b.add(45, { 5: vid, 102: pw.v, 103: pw.idx });
      }
    }
    const color = b.paint(shapeId, paint, stroke);
    return { id: shapeId, path: pathId, color };
  }

  // Draw order follows Rive default hierarchy: lower object ID renders in front.
  skinnedPath(
    palette.dorsalLine,
    [[-48, 0], [-20, -4, 18, -5, 62, 0]],
    2.0,
    { 18: 0.72 },
  );
  skinnedPath(
    [-52, -10, 68, 12, palette.finTip, palette.finBase, palette.finTip],
    [
      [-52, 0],
      [-34, -10, -8, -15, 22, -11],
      [42, -8, 60, -4, 68, 2],
      [54, 9, 30, 12, 4, 9],
      [-20, 7, -40, 5, -52, 0],
    ],
    0,
    { 18: 0.78 },
  );

  skinnedPath(
    [-115, -16, 10, 10, "B2FFFFFF", "34FFFFFF", "00FFFFFF"],
    [
      [-114, -7],
      [-94, -18, -56, -21, -22, -14],
      [-4, -10, 12, -5, 18, -1],
      [-8, -1, -44, -6, -78, -5],
      [-98, -4, -110, -3, -114, -7],
    ],
    0,
    { 18: 0.68 },
  );

  // Head features parented to SpineRoot (local X = world X + 146).
  const head = b.group("HeadDetails", 0, 0, bones[0]);
  for (const side of [-1, 1]) {
    const ey = side * 20.5;
    b.oval(head, 29, ey - side * 1.1, 3.3, 2.5, "FFFDF6");
    b.oval(head, 28, ey, 7.6, 6.2, "182032");
    b.oval(head, 28, ey, 11.4, 8.8, palette.eyeRim);
    b.path(
      head,
      palette.barbel,
      [[3, side * 9], [-5, side * 17, -2, side * 25, 8, side * 30]],
      1.9,
      { 18: 0.82 },
    );
    b.path(
      head,
      palette.gill,
      [[48, side * 22], [53, side * 27, 51, side * 32, 43, side * 33]],
      1.5,
      { 18: 0.28 },
    );
  }
  b.oval(head, 12, -6.5, 3.1, 2.1, palette.nostril, { 18: 0.4 });
  b.oval(head, 12, 6.5, 3.1, 2.1, palette.nostril, { 18: 0.4 });

  for (const patch of palette.patches) {
    skinnedPath(patch.paint, patch.segments, 0, patch.extra || {});
  }

  const bodySegments = [
    [-148, 0],
    [-147, -14, -131, -24, -108, -30],
    [-84, -37, -56, -42, -26, -38],
    [6, -34, 38, -22, 68, -13],
    [86, -8, 98, -7, 108, -6],
    [113, -3, 113, 3, 108, 6],
    [98, 7, 86, 8, 68, 13],
    [38, 22, 6, 34, -26, 38],
    [-56, 42, -84, 37, -108, 30],
    [-131, 24, -147, 14, -148, 0],
  ];
  skinnedPath(palette.body, bodySegments);
  skinnedPath(
    palette.bodyRim,
    [
      [-136, 12],
      [-104, 33, -52, 43, -12, 36],
      [26, 29, 64, 15, 96, 7],
      [62, 11, 22, 23, -18, 28],
      [-58, 33, -106, 26, -136, 12],
    ],
    0,
    { 18: 0.35 },
  );

  const rayTips = [
    [186, -54], [192, -36], [184, -19],
    [184, 19], [192, 36], [186, 54],
  ];
  for (const [rx, ry] of rayTips) {
    skinnedPath(
      palette.ray,
      [[102, ry * 0.08], [142, ry * 0.42, 168, ry * 0.76, rx, ry]],
      1.3,
      { 18: 0.42 },
    );
  }
  skinnedPath(
    [96, 0, 200, 0, palette.tailBase, palette.tailMid, palette.tailEdge],
    [
      [96, -7],
      [126, -19, 162, -48, 194, -64],
      [205, -52, 200, -26, 182, -10],
      [172, -3, 165, 0, 160, 0],
      [165, 0, 172, 3, 182, 10],
      [200, 26, 205, 52, 194, 64],
      [162, 48, 126, 19, 96, 7],
      [92, 3, 92, -3, 96, -7],
    ],
    0,
    { 18: 0.9 },
  );

  // Pectoral fins parented to shoulder bone (bones[1]); left/right out of phase by 0.5 cycle.
  for (const side of [-1, 1]) {
    const fin = b.group(side < 0 ? "PecFinL" : "PecFinR", 14, side * 31, bones[1]);
    for (const f of [0.28, 0.52, 0.76]) {
      b.path(
        fin,
        palette.ray,
        [[2, side * 2], [18 + f * 18, side * (16 + f * 20), 32 + f * 26, side * (22 + f * 32), 42 + f * 26, side * (18 + f * 38)]],
        1.1,
        { 18: 0.38 },
      );
    }
    b.path(
      fin,
      [0, 0, 56, side * 52, palette.pecBase, palette.pecMid, palette.pecTip],
      [
        [0, 0],
        [10, side * 24, 34, side * 52, 62, side * 58],
        [78, side * 56, 80, side * 34, 64, side * 18],
        [46, side * 6, 22, side * 2, 0, 0],
      ],
      0,
      { 18: 0.88 },
    );
    const phase = (side < 0 ? 0.10 : 0.60) + phaseShift;
    tracks.push([fin, 15, waveKeys(DUR, side * -0.05, 0.22, 1, phase, 24)]);
    tracks.push([fin, 16, waveKeys(DUR, 0.97, 0.08, 1, phase + 0.18, 24)]);
  }

  // Pelvic fins parented to mid-body bone (bones[2]).
  for (const side of [-1, 1]) {
    const pelvic = b.group(side < 0 ? "PelvicL" : "PelvicR", 26, side * 23, bones[2]);
    b.path(
      pelvic,
      [0, 0, 32, side * 28, palette.pecBase, palette.pecTip],
      [
        [0, 0],
        [8, side * 16, 22, side * 30, 38, side * 30],
        [44, side * 24, 36, side * 10, 20, side * 3],
        [10, 0, 4, 0, 0, 0],
      ],
      0,
      { 18: 0.72 },
    );
    const phase = (side < 0 ? 0.32 : 0.82) + phaseShift;
    tracks.push([pelvic, 15, waveKeys(DUR, 0, 0.14, 1, phase, 24)]);
  }

  const shadowSegs = [
    [-136, 18],
    [-124, -10, -76, -24, -22, -20],
    [22, -16, 62, -2, 102, 10],
    [138, -8, 174, -36, 202, -44],
    [206, -12, 192, 18, 174, 18],
    [192, 34, 206, 66, 196, 80],
    [164, 62, 130, 34, 98, 25],
    [54, 38, 8, 56, -34, 58],
    [-76, 60, -124, 46, -136, 18],
  ];
  skinnedPath("38041524", shadowSegs);

  // Travelling spine wave: increasing amplitude and progressive phase lag from head to tail.
  const spineWave = [
    { amp: 0.032, phase: 0.06 },
    { amp: 0.092, phase: 0.85 },
    { amp: 0.175, phase: 0.63 },
    { amp: 0.285, phase: 0.40 },
    { amp: 0.370, phase: 0.17 },
    { amp: 0.420, phase: 0.94 },
  ];
  for (let i = 0; i < boneCount; i++) {
    tracks.push([
      bones[i],
      15,
      waveKeys(DUR, 0, spineWave[i].amp, 1, spineWave[i].phase + phaseShift, 36),
    ]);
  }
  tracks.push([bones[0], 91, waveKeys(DUR, 0, 2.4, 1, 0.31 + phaseShift, 36)]);

  b.clip("Swim", DUR, tracks, 1);
  return b;
}

const kohakuPalette = {
  body: [-140, -34, 90, 36, "FFFDF6", "FAF0DD", "E7D4B8"],
  bodyRim: "C5A98A",
  eyeRim: "E5D8C2",
  barbel: "F2C7A2",
  gill: "B5977B",
  nostril: "9E846C",
  dorsalLine: "FFEBD6",
  finBase: "D4FFF8EC",
  finTip: "58FFFFFF",
  tailBase: "E8FFF6E8",
  tailMid: "A8FFF7EB",
  tailEdge: "3CFFFFFF",
  pecBase: "DCFFF5E4",
  pecMid: "96FFEAD4",
  pecTip: "30FFFFFF",
  ray: "F5D7B8",
  patches: [
    {
      paint: [-136, -24, -46, 22, "F04B27", "DC2E1F", "B9211B"],
      segments: [
        [-132, -8],
        [-126, -22, -104, -29, -80, -30],
        [-60, -30, -44, -20, -42, -4],
        [-40, 12, -52, 24, -72, 22],
        [-90, 20, -98, 6, -114, 6],
        [-126, 6, -136, 2, -132, -8],
      ],
    },
    {
      paint: [-26, -34, 48, 28, "F76A2D", "DF3321", "B8221D"],
      segments: [
        [-28, -28],
        [-8, -36, 20, -28, 36, -16],
        [46, -8, 46, 8, 32, 16],
        [18, 25, -4, 30, -20, 22],
        [-34, 14, -22, 2, -26, -8],
        [-30, -16, -38, -22, -28, -28],
      ],
    },
    {
      paint: [-56, -34, -22, -10, "FFB246", "F27529"],
      segments: [
        [-58, -30],
        [-44, -36, -30, -34, -24, -26],
        [-28, -16, -42, -16, -54, -22],
        [-60, -25, -62, -28, -58, -30],
      ],
      extra: { 18: 0.85 },
    },
    {
      paint: [54, -12, 92, 10, "F15328", "CE2B1E"],
      segments: [
        [54, -10],
        [68, -14, 84, -10, 92, -3],
        [90, 6, 76, 11, 62, 8],
        [52, 5, 48, -4, 54, -10],
      ],
    },
    {
      paint: "232B3E",
      segments: [
        [-72, 16], [-62, 12, -52, 16, -54, 24],
        [-56, 30, -68, 32, -74, 25], [-77, 21, -76, 18, -72, 16],
      ],
      extra: { 18: 0.88 },
    },
    {
      paint: "232B3E",
      segments: [
        [20, -16], [28, -20, 38, -16, 36, -9],
        [34, -3, 24, -3, 19, -9], [16, -12, 17, -14, 20, -16],
      ],
      extra: { 18: 0.86 },
    },
  ],
};

const yamabukiPalette = {
  body: [-140, -34, 90, 36, "FFF6D2", "FCD478", "E89F38"],
  bodyRim: "C47625",
  eyeRim: "F2C87B",
  barbel: "FAD689",
  gill: "B8742A",
  nostril: "A66A29",
  dorsalLine: "FFF7DC",
  finBase: "D4FFF5D6",
  finTip: "50FFFBF0",
  tailBase: "E8FFEEC4",
  tailMid: "A8FFE5AA",
  tailEdge: "34FFFBF0",
  pecBase: "DCFFEDC2",
  pecMid: "92FFE1A0",
  pecTip: "2CFFFDF5",
  ray: "F5C878",
  patches: [
    {
      paint: [-126, -22, 40, 24, "FFAD3B", "F06A24", "D8491C"],
      segments: [
        [-126, -12],
        [-96, -28, -48, -32, -8, -22],
        [24, -14, 42, -6, 46, 2],
        [30, 14, -4, 22, -40, 18],
        [-74, 14, -110, 10, -126, -12],
      ],
      extra: { 18: 0.78 },
    },
    {
      paint: [-88, -18, -34, 12, "FFDF80", "F79832"],
      segments: [
        [-88, -14], [-68, -22, -44, -18, -36, -6],
        [-40, 8, -64, 12, -82, 4], [-92, -2, -94, -10, -88, -14],
      ],
      extra: { 18: 0.72 },
    },
  ],
};

const koiRed = buildKoiBoard("Koi", kohakuPalette, 0.0);
const koiGold = buildKoiBoard("GoldKoi", yamabukiPalette, 0.35);

// Main artboard (index 0); child artboards follow at indices 1 (Koi) and 2 (GoldKoi).
const pond = new Board("KoiPond", 960, 600);
const pondTracks = [];
const POND_DUR = 540; // 9.0s at 60fps; nested speeds 1, 4/3, 5/3 yield 3, 4, 5 exact cycles

function addLotusLeaf(x, y, radius, notchAngle, darkTone, lightTone, swayPhase = 0) {
  const leaf = pond.group("LotusLeaf", x, y, 0, { 15: notchAngle });
  pondTracks.push([leaf, 15, waveKeys(POND_DUR, notchAngle, 0.032, 1, swayPhase, 36)]);
  pondTracks.push([leaf, 13, waveKeys(POND_DUR, x, 3.2, 1, swayPhase + 0.18, 36)]);
  pondTracks.push([leaf, 14, waveKeys(POND_DUR, y, 2.4, 1, swayPhase + 0.42, 36)]);

  const r = radius;
  const notchHalf = 0.20;
  const veinCount = 9;
  for (let i = 0; i < veinCount; i++) {
    const a = notchHalf + 0.28 + ((TAU - notchHalf * 2 - 0.56) * i) / (veinCount - 1);
    const len = r * (0.86 + 0.04 * Math.sin(i * 2.1));
    const vx = Math.cos(a) * len;
    const vy = Math.sin(a) * len;
    const mx = Math.cos(a + 0.06) * len * 0.52;
    const my = Math.sin(a + 0.06) * len * 0.52;
    pond.path(leaf, "62B9E09C", [[0, 0], [mx, my, mx * 1.4, my * 1.4, vx, vy]], 1.25);
  }
  pond.oval(leaf, 0, 0, r * 0.11, r * 0.11, "A8E2F2BA");

  const pts = [[r * 0.14, 0]];
  const segs = 12;
  const aStart = notchHalf;
  const aEnd = TAU - notchHalf;
  for (let i = 0; i <= segs; i++) {
    const a = aStart + ((aEnd - aStart) * i) / segs;
    const wobble = 1 + 0.035 * Math.sin(i * 2.3 + 0.5);
    const px = Math.cos(a) * r * wobble;
    const py = Math.sin(a) * r * wobble;
    if (i === 0) {
      pts.push([Math.cos(aStart) * r * 0.52, Math.sin(aStart) * r * 0.52, px * 0.85, py * 0.85, px, py]);
    } else {
      const aPrev = aStart + ((aEnd - aStart) * (i - 1)) / segs;
      const wPrev = 1 + 0.035 * Math.sin((i - 1) * 2.3 + 0.5);
      const da = (a - aPrev) / 3;
      const c1x = Math.cos(aPrev) * r * wPrev - Math.sin(aPrev) * r * wPrev * da * 1.04;
      const c1y = Math.sin(aPrev) * r * wPrev + Math.cos(aPrev) * r * wPrev * da * 1.04;
      const c2x = px + Math.sin(a) * r * wobble * da * 1.04;
      const c2y = py - Math.cos(a) * r * wobble * da * 1.04;
      pts.push([c1x, c1y, c2x, c2y, px, py]);
    }
  }
  pts.push([Math.cos(aEnd) * r * 0.65, Math.sin(aEnd) * r * 0.65, r * 0.25, -r * 0.05, r * 0.14, 0]);
  pond.path(leaf, [-r * 0.6, -r * 0.7, r * 0.7, r * 0.7, lightTone, darkTone], pts);
  pond.oval(leaf, 10, 14, r * 1.98, r * 1.92, "44041522");
  return leaf;
}

function addLotusFlower(x, y, scale, rot, phase = 0) {
  const flower = pond.group("LotusFlower", x, y, 0, { 15: rot, 16: scale, 17: scale });
  pondTracks.push([flower, 15, waveKeys(POND_DUR, rot, 0.04, 1, phase, 36)]);
  pondTracks.push([flower, 16, waveKeys(POND_DUR, scale, scale * 0.025, 2, phase, 36)]);
  pondTracks.push([flower, 17, waveKeys(POND_DUR, scale, scale * 0.025, 2, phase, 36)]);

  pond.oval(flower, 0, 0, 14, 14, "FFD86B");
  pond.oval(flower, 0, 0, 22, 22, "76FFBE42");
  for (let i = 0; i < 8; i++) {
    const a = (TAU * i) / 8;
    pond.oval(flower, Math.cos(a) * 10, Math.sin(a) * 10, 3.6, 3.6, "FFF4B8");
  }
  for (let i = 0; i < 6; i++) {
    const a = (TAU * i) / 6 + 0.26;
    const p = pond.group("InnerPetal", 0, 0, flower, { 15: a });
    pond.path(p, [0, 0, 34, 0, "FFF7F5", "FFDCE2", "F5B8C8"], [
      [4, 0],
      [12, -10, 26, -10, 35, 0],
      [26, 10, 12, 10, 4, 0],
    ]);
  }
  for (let i = 0; i < 8; i++) {
    const a = (TAU * i) / 8;
    const p = pond.group("OuterPetal", 0, 0, flower, { 15: a });
    pond.path(p, [4, 0, 48, 0, "FFFDFB", "FCE2E7", "EBADC0"], [
      [6, 0],
      [18, -14, 38, -13, 50, 0],
      [38, 13, 18, 14, 6, 0],
    ]);
  }
  pond.oval(flower, 5, 7, 82, 82, "36061A26");
  return flower;
}

function addRipple(x, y, maxR, cycles, phase, color = "78C8F2EE") {
  const g = pond.group("Ripple", x, y, 0, { 16: 0.3, 17: 0.3, 18: 0 });
  const s = pond.add(3, { 5: g });
  pond.add(4, { 5: s, 20: maxR * 2, 21: maxR * 2 });
  pond.paint(s, color, 1.8);

  const steps = 36;
  const sKeys = [];
  const oKeys = [];
  for (let i = 0; i <= steps; i++) {
    const u = ((i / steps) * cycles + phase) % 1;
    const frame = Math.round((POND_DUR * i) / steps);
    sKeys.push([frame, 0.25 + 0.85 * u]);
    const op = Math.sin(u * PI);
    oKeys.push([frame, op * op * 0.62]);
  }
  pondTracks.push([g, 16, sKeys]);
  pondTracks.push([g, 17, sKeys]);
  pondTracks.push([g, 18, oKeys]);
}

// Local-frame glide: small longitudinal oscillation avoids visible backward drift
// while lateral weave and heading yaw remain synchronized.
function addGlideTracks(id, cx, cy, baseRot, {
  latAmp = 14,
  fwdAmp = 5,
  yawAmp = 0.09,
  latCycles = 1,
  fwdCycles = 3,
  phase = 0,
  steps = 48,
}) {
  // Child fish faces local -X, so world forward is (-cos, -sin) and lateral is (sin, -cos).
  const fx = -Math.cos(baseRot);
  const fy = -Math.sin(baseRot);
  const lx = Math.sin(baseRot);
  const ly = -Math.cos(baseRot);

  const xKeys = [], yKeys = [], rKeys = [];
  for (let i = 0; i <= steps; i++) {
    const u = i / steps;
    const frame = Math.round(POND_DUR * u);
    const lat = latAmp * Math.sin(TAU * (u * latCycles + phase));
    const latVel = Math.cos(TAU * (u * latCycles + phase));
    const fwd = fwdAmp * Math.sin(TAU * (u * fwdCycles + phase));
    xKeys.push([frame, cx + fwd * fx + lat * lx]);
    yKeys.push([frame, cy + fwd * fy + lat * ly]);
    rKeys.push([frame, baseRot - yawAmp * latVel]);
  }
  pondTracks.push([id, 13, xKeys]);
  pondTracks.push([id, 14, yKeys]);
  pondTracks.push([id, 15, rKeys]);
}

// Layer order (front to back): surface glints/bubbles -> foliage -> ripples -> nested koi -> water depth -> backdrop.
const sparkles = [
  [335, 165, 5.2, 0.10], [678, 224, 4.6, 0.35], [584, 386, 5.8, 0.58],
  [248, 366, 4.2, 0.78], [720, 340, 4.8, 0.22], [356, 422, 4.0, 0.90],
  [268, 232, 4.4, 0.48], [625, 182, 3.8, 0.66],
];
for (const [sx, sy, sr, ph] of sparkles) {
  const sp = pond.path(
    0,
    "E6FFFDF0",
    [
      [sx, sy - sr * 1.6], [sx + sr * 0.35, sy - sr * 0.35],
      [sx + sr * 1.6, sy], [sx + sr * 0.35, sy + sr * 0.35],
      [sx, sy + sr * 1.6], [sx - sr * 0.35, sy + sr * 0.35],
      [sx - sr * 1.6, sy], [sx - sr * 0.35, sy - sr * 0.35],
    ],
    0,
    { 18: 0.4 },
  );
  pondTracks.push([sp.id, 18, waveKeys(POND_DUR, 0.38, 0.36, 3, ph, 36)]);
}

const bubbles = [
  [380, 240, 6.2, 0.05], [398, 260, 3.8, 0.16], [628, 286, 5.4, 0.42],
  [318, 434, 4.8, 0.64], [608, 430, 4.4, 0.82], [448, 178, 3.6, 0.30],
];
for (const [bx, by, br, ph] of bubbles) {
  const bg = pond.group("Bubble", bx, by, 0, { 18: 0.5 });
  pond.oval(bg, -br * 0.28, -br * 0.28, br * 0.45, br * 0.45, "E8FFFFFF");
  const rim = pond.add(3, { 5: bg });
  pond.add(4, { 5: rim, 20: br * 2, 21: br * 2 });
  pond.paint(rim, "A4DDF8FA", 1.2);
  pond.oval(bg, 0, 0, br * 2, br * 2, "24B2EEF2");
  pondTracks.push([bg, 14, waveKeys(POND_DUR, by, 8.5, 2, ph, 36)]);
  pondTracks.push([bg, 13, waveKeys(POND_DUR, bx, 4.2, 1, ph + 0.25, 36)]);
  pondTracks.push([bg, 18, waveKeys(POND_DUR, 0.52, 0.32, 2, ph, 36)]);
}

addLotusFlower(122, 110, 0.94, 0.2, 0.12);
addLotusFlower(862, 488, 0.82, -0.45, 0.58);
addLotusFlower(838, 78, 0.64, 0.85, 0.82);

addLotusLeaf(78, 148, 82, 0.42, "1B5E4A", "3C9169", 0.05);
addLotusLeaf(170, 56, 58, 1.55, "1F6950", "4BA373", 0.32);
addLotusLeaf(896, 444, 86, 2.75, "195745", "378962", 0.52);
addLotusLeaf(808, 552, 64, 3.92, "1F6950", "45996D", 0.78);
addLotusLeaf(884, 106, 68, 2.18, "1B5E4A", "3E966C", 0.20);
addLotusLeaf(78, 530, 70, -0.82, "195847", "398B65", 0.64);

addRipple(466, 304, 126, 2, 0.0, "66BCEEF0");
addRipple(466, 304, 92, 2, 0.22, "4CAADDE4");
addRipple(534, 114, 74, 3, 0.45, "58B4E8EC");
addRipple(418, 492, 78, 2, 0.72, "52A8E0E8");

// NestedArtboard (92) instances with NestedSimpleAnimation (96); integer cycle ratios over 9s loop.
const heroKoi = pond.add(92, {
  4: "HeroKoi", 5: 0, 197: 1,
  13: 454, 14: 304,
  15: PI - 0.14,
  16: 1.06, 17: 1.06,
  18: 1,
});
pond.add(96, { 5: heroKoi, 198: 0, 199: 1.0, 201: 1 });
addGlideTracks(heroKoi, 454, 304, PI - 0.14, {
  latAmp: 15, fwdAmp: 5, yawAmp: 0.095, latCycles: 1, fwdCycles: 3, phase: 0.05,
});

const upperKohaku = pond.add(92, {
  4: "CompanionKoi", 5: 0, 197: 1,
  13: 552, 14: 112,
  15: -0.20,
  16: 0.62, 17: 0.62,
  18: 0.95,
});
pond.add(96, { 5: upperKohaku, 198: 0, 199: 4 / 3, 201: 1 });
addGlideTracks(upperKohaku, 552, 112, -0.20, {
  latAmp: 12, fwdAmp: 4.5, yawAmp: 0.11, latCycles: 1, fwdCycles: 4, phase: 0.38,
});

const lowerGold = pond.add(92, {
  4: "GoldCompanionKoi", 5: 0, 197: 2,
  13: 416, 14: 492,
  15: PI + 0.20,
  16: 0.66, 17: 0.66,
  18: 0.96,
});
pond.add(96, { 5: lowerGold, 198: 0, 199: 5 / 3, 201: 1 });
addGlideTracks(lowerGold, 416, 492, PI + 0.20, {
  latAmp: 13, fwdAmp: 4.5, yawAmp: 0.11, latCycles: 1, fwdCycles: 5, phase: 0.72,
});

for (const [cx, cy, w, h, rot, ph] of [
  [345, 202, 250, 70, -0.24, 0.0],
  [642, 344, 270, 78, -0.18, 0.45],
  [495, 476, 220, 60, 0.16, 0.78],
  [235, 345, 190, 54, -0.30, 0.25],
]) {
  const glow = pond.oval(0, cx, cy, w, h, "1C5EC8C8", { 15: rot, 18: 0.55 });
  pondTracks.push([glow.id, 13, waveKeys(POND_DUR, cx, 16, 1, ph, 36)]);
  pondTracks.push([glow.id, 18, waveKeys(POND_DUR, 0.46, 0.22, 2, ph, 36)]);
}

for (let i = 0; i < 4; i++) {
  const y0 = 138 + i * 114;
  const ribbon = pond.path(
    0,
    "2454B6C2",
    [
      [40, y0],
      [260, y0 - 26, 460, y0 + 28, 700, y0 - 12],
      [810, y0 - 26, 890, y0 + 10, 940, y0],
    ],
    2.2,
    { 18: 0.45 },
  );
  pondTracks.push([ribbon.id, 14, waveKeys(POND_DUR, 0, 8, 1, i * 0.24, 36)]);
  pondTracks.push([ribbon.id, 18, waveKeys(POND_DUR, 0.4, 0.2, 2, i * 0.27, 36)]);
}

for (const [sx, sy, sw, sh, rot] of [
  [310, 152, 54, 36, 0.3], [612, 462, 66, 42, -0.4],
  [548, 134, 44, 30, 0.6], [238, 498, 52, 34, -0.2],
  [736, 314, 48, 32, 0.5],
]) {
  pond.oval(0, sx, sy, sw, sh, "38072336", { 15: rot });
}

const water = pond.add(3, { 5: 0, 13: 480, 14: 300 });
pond.add(7, { 5: water, 20: 960, 21: 600, 31: 0 });
paintRadial(pond, water, -40, -30, 490, 280, ["1E6F7E", "134B62", "0C2E45", "071B2E"]);

pond.clip("Pond", POND_DUR, pondTracks, 1);
pond.add(53, { 55: "PondFlow" });
pond.add(57, { 138: "Flow" });
pond.add(61, { 149: 0 });
pond.add(62);
pond.add(63);
pond.add(65, { 151: 0 });
pond.add(64);

// Append child artboards without duplicating the leading Backboard record.
pond.records.push(...koiRed.records.slice(1));
pond.records.push(...koiGold.records.slice(1));
pond.save("koi");
