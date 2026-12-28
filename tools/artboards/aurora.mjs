// 极光观测站 (Aurora Observatory): curved layered light curtains, a readable
// cliff observatory with telescope, warm windows, staircase and snow pine,
// distant valley lights, snow reflections and three real looping state clips.
// Built inside the AOT-supported subset.
import { Board, rgb } from "./format.mjs";
import { compactWave as wave, wave2 as fullWave2, radial, sparkle, clampOpacity, ringAt } from "./featured-kit.mjs";

const D = 480;
const wave2 = (d, base, amp, cycles = 1, phase = 0, steps = 24, amp2 = 0) =>
  fullWave2(d, base, amp, cycles, phase, cycles <= 1 ? 8 : Math.min(10, cycles * 4), amp2);
const MODES = ["微光", "涌动", "爆发"];

export function auroraBytes() {
  const b = new Board("Aurora Observatory", 800, 480, { 583: 0 });
  const states = MODES.map(() => []);
  const ambient = [];
  const ambientWave = (target, prop, base, amp, cycles = 1, phase = 0, steps = 16) => {
    ambient.push([target, prop, wave(D, base, amp, cycles, phase, steps)]);
  };

  // ---------- front controls: three large prism lenses, well separated ----------
  const centers = [[536, 405], [642, 405], [748, 405]];
  const buttons = [];
  for (let i = 0; i < 3; i++) {
    const [cx, cy] = centers[i];
    const label = MODES[i];
    const icon = b.group("Rune " + label, cx, cy);
    if (i === 0) {
      b.path(icon, "FFF8E0", [
        [4, -17], [-9, -13, -17, -2, -14, 9],
        [-12, 17, 0, 21, 10, 16], [-1, 15, -10, 9, -11, 0],
        [-11, -8, -4, -14, 4, -17],
      ]);
      sparkle(b, icon, 11, -4, 5.5, "FFF8E0");
    } else if (i === 1) {
      for (let row = -1; row <= 1; row++) {
        const y = row * 9;
        b.path(icon, "FFF8E0", [
          [-17, y], [-10, y - 7, 1, y + 7, 8, y], [12, y - 4, 15, y - 3, 17, y - 1],
        ], 3.4);
      }
    } else {
      for (let k = 0; k < 8; k++) {
        const a = k * Math.PI / 4;
        const r0 = k % 2 ? 8 : 10;
        const r1 = k % 2 ? 17 : 21;
        b.path(icon, "FFF8E0", [
          [Math.cos(a) * r0, Math.sin(a) * r0], [Math.cos(a) * r1, Math.sin(a) * r1],
        ], k % 2 ? 2.8 : 3.6);
      }
      b.oval(icon, 0, 0, 8, 8, "FFF8E0");
    }
    const button = b.oval(0, cx, cy, 82, 82, "12394A", { 4: "Prism " + label });
    const semantic = b.add(668, { 5: button.id, 982: 12, 983: label, 987: 34 });
    const ring = ringAt(b, 0, cx, cy, 96, "C9A46C", 4.5);
    ringAt(b, 0, cx, cy, 84, "7A6544", 1.8);
    const halo = b.group("Prism halo " + label, cx, cy, 0, { 18: 0 });
    b.oval(halo, 0, 0, 104, 104, "285DE8CF");
    buttons.push({ button, semantic, cx, cy, ring, halo, icon });
  }

  // Snow-dusted wooden and brass console plate behind the lenses.
  b.path(0, [565, 398, 792, 480, "10222E", "1A3440", "0D1E29", "08131D"], [
    [470, 480], [488, 440], [522, 412], [574, 395], [642, 388], [716, 392], [800, 412], [800, 480],
  ]);
  b.path(0, "D8F2F6", [[476, 478], [494, 439], [528, 412], [578, 395], [644, 388], [718, 392], [800, 411]], 3, { 18: 0.58 });
  b.path(0, "0C1D29", [[514, 446], [556, 414], [612, 400], [700, 398], [768, 418]], 2, { 18: 0.55 });
  for (const [x, y] of [[504, 453], [580, 407], [668, 397], [752, 412], [788, 448]]) {
    b.oval(0, x, y, 7, 7, "B79B68");
    b.oval(0, x, y, 11, 11, "40B79B68");
  }

  // ---------- drifting snow in front of the landscape ----------
  const snow = b.group("Snow", 0, 0);
  for (let i = 0; i < 42; i++) {
    const x = (i * 173 + 37) % 820 - 10;
    const y = (i * 97 + 29) % 420 + 14;
    const size = 1.2 + (i % 4) * 0.8;
    b.oval(snow, x, y, size * 2.2, size * 2.2, i % 3 ? "9CEBFAFF" : "D9FFFFFF");
  }

  // ---------- spirit motes (state driven) ----------
  const motes = b.group("Spirit motes", 0, 0, 0, { 18: 0.78 });
  for (let i = 0; i < 16; i++) {
    const x = [104, 164, 238, 288, 344, 396, 446, 490, 546, 600, 438, 262, 516, 366, 310, 672][i];
    const y = [282, 324, 250, 356, 296, 338, 268, 372, 308, 344, 230, 300, 252, 392, 342, 316][i];
    const d = 3 + (i % 3) * 1.6;
    b.oval(motes, x, y, d * 2.8, d * 2.8, i % 2 ? "28FFF0A8" : "28A8FFF0");
    b.oval(motes, x, y, d, d, i % 2 ? "FFF8C8" : "D8FFF6");
  }

  // ---------- foreground snow pine in front of the right cliff ----------
  const pine = b.group("Snow pine", 612, 394);
  const tiers = [
    [-238, -208, 20], [-208, -176, 32], [-176, -142, 44], [-142, -106, 56],
    [-106, -68, 68], [-68, -26, 80], [-26, 8, 90],
  ];
  for (const [yTop, yBot, w] of tiers) {
    const h = yBot - yTop;
    // Snow cap and rim needles sit in front of the dark bough.
    b.path(pine, "E6F6FF", [
      [0, yTop - 4], [w * 0.2, yTop + h * 0.3], [w * 0.5, yBot - 8],
      [w * 0.3, yBot - 12], [w * 0.16, yBot - 18], [0, yBot - 10],
      [-w * 0.18, yBot - 18], [-w * 0.36, yBot - 8], [-w * 0.46, yBot - 12],
      [-w * 0.2, yTop + h * 0.28], [0, yTop - 4],
    ], 0, { 18: 0.86 });
    b.path(pine, "9ED6E4", [
      [0, yTop + 4], [w * 0.3, yTop + h * 0.54], [w * 0.62, yBot - 8],
    ], 1.6, { 18: 0.55 });
    b.path(pine, "7AB8CA", [
      [0, yTop + 6], [-w * 0.3, yTop + h * 0.56], [-w * 0.62, yBot - 8],
    ], 1.4, { 18: 0.45 });
    b.path(pine, [0, yTop, 0, yBot, "245562", "143B48", "0C2530"], [
      [0, yTop], [w * 0.24, yTop + h * 0.28], [w * 0.58, yBot - 4],
      [w * 0.36, yBot - 8], [w * 0.2, yBot - 16], [0, yBot - 6],
      [-w * 0.2, yBot - 18], [-w * 0.4, yBot - 6], [-w * 0.6, yBot - 4],
      [-w * 0.24, yTop + h * 0.3], [0, yTop],
    ]);
  }
  b.path(pine, "102A36", [[-5, 8], [-4, -70], [-2, -172], [2, -172], [4, -70], [5, 8]]);
  b.path(pine, "4E8898", [[-3, 6], [-2, -170]], 1.4, { 18: 0.5 });
  ambientWave(pine, 15, 0, 0.01, 2, 0.12, 12);

  // ---------- foreground right cliff (behind the pine) ----------
  // Details and snow crest are authored in front of the base rock fill.
  b.path(0, [740, 330, 760, 430, "2A4B60", "152F42", "0D1F30"], [
    [800, 298], [768, 342], [738, 376], [786, 362], [800, 350],
  ]);
  b.path(0, [670, 372, 700, 454, "23475A", "112A3D", "0B1A2A"], [
    [690, 342], [654, 366], [620, 390], [588, 408], [614, 432], [664, 420], [704, 384], [730, 352],
  ]);
  b.path(0, "E2F5FF", [
    [800, 280], [762, 296], [726, 320], [688, 338], [654, 362], [620, 386], [584, 404],
    [576, 412], [618, 398], [658, 375], [692, 352], [730, 334], [764, 312], [800, 296],
  ], 0, { 18: 0.88 });
  b.path(0, "A9D2E8", [
    [800, 296], [764, 312], [730, 334], [692, 352], [658, 375], [618, 398], [576, 412],
  ], 2.2, { 18: 0.65 });
  b.path(0, "D4ECFA", [[690, 366], [734, 392], [778, 376], [794, 400], [744, 414], [696, 394]], 0, { 18: 0.45 });
  b.path(0, "98C6DE", [[760, 322], [776, 354], [792, 338]], 1.8, { 18: 0.5 });
  b.path(0, "7FB0CA", [[632, 404], [652, 438], [674, 416]], 1.6, { 18: 0.38 });
  b.path(0, [730, 300, 730, 520, "1B3448", "0D2030", "07141F"], [
    [800, 282], [762, 298], [726, 322], [688, 340], [654, 364], [620, 388],
    [586, 406], [552, 434], [526, 462], [506, 480], [800, 480],
  ]);

  // ---------- observatory tower, telescope, windows, balcony, stairs, keeper ----------
  const tower = b.group("Observatory", 0, 0);

  // Telescope barrel angled up-right from the dome.
  const scope = b.group("Telescope", 164, 220, 0, { 15: -0.48 });
  const scopeGlass = b.add(3, { 5: scope, 13: 92, 14: -2 });
  b.add(4, { 5: scopeGlass, 20: 14, 21: 28 });
  const lensStops = radial(b, scopeGlass, -6, -10, 8, 10, ["D8FFF4", "5BF0C0", "175E70"]);
  b.oval(scope, 92, -2, 22, 36, "7E6A48");
  b.oval(scope, 92, -2, 26, 40, "D6B37B");
  for (const x of [-10, 20, 54, 78]) {
    b.path(scope, "6E5538", [[x, -10], [x, 10]], 3);
    b.path(scope, "FFE2A8", [[x - 1.4, -9], [x - 1.4, 9]], 0.8, { 18: 0.6 });
  }
  // Finder scope above the barrel.
  b.path(scope, "223E50", [[12, -18], [58, -24]], 5);
  b.path(scope, "C9A46C", [[10, -18], [20, -19]], 3);
  b.path(scope, [0, -12, 0, 12, "E0B878", "A8753E", "5E3B28"], [
    [-16, -10], [82, -13], [88, 0], [82, 13], [-16, 10], [-24, 0],
  ]);
  b.path(scope, "FFE2A8", [[-8, -8], [74, -11]], 2, { 18: 0.55 });
  b.path(scope, "5E3B28", [[-8, -10], [-20, -6], [-28, -2], [-20, 4], [-8, 10]], 4);

  // Rotating weather vane and roof finial above the dome.
  const vane = b.group("Weather vane", 154, 170, 0, { 15: -0.18 });
  b.path(vane, "E7C68C", [[-20, 2], [11, 2], [5, -5], [17, 1], [5, 7], [11, 3], [-20, 2]]);
  b.path(vane, "B18D57", [[0, 2], [0, 18]], 2.2);
  b.path(vane, "E7C68C", [[-4, 18], [10, 18]], 2.5);
  ambientWave(vane, 15, -0.18, 0.16, 3, 0.08, 16);
  b.path(tower, "C9A46C", [[154, 174], [154, 152]], 3.4);

  // Dome roof in patinated copper, slit behind the telescope, snow over the crown.
  b.path(tower, [154, 238, 154, 188, "3D7C82", "24515E", "163543"], [
    [112, 242], [116, 222, 128, 202, 154, 184],
    [180, 202, 192, 222, 196, 242], [196, 250], [112, 250],
  ]);
  b.path(tower, "0B1C29", [[140, 226], [146, 198], [166, 188], [176, 208], [172, 232], [154, 238]]);
  for (const x of [124, 142, 168, 186]) {
    b.path(tower, "6DB2B4", [[x, 240], [x + (154 - x) * 0.25, 214], [154 + (x - 154) * 0.35, 190]], 1.6, { 18: 0.45 });
  }
  b.path(tower, "E6F6FF", [[120, 224], [132, 204], [144, 190], [154, 182], [166, 190],
    [162, 194], [150, 188], [138, 206], [128, 226]], 0, { 18: 0.85 });
  b.path(tower, "FFE2A8", [[114, 242], [194, 242]], 2, { 18: 0.45 });
  // Chimney with rising smoke puffs (ambient).
  b.rect(tower, 126, 212, 12, 24, 2, "2A4A58");
  b.rect(tower, 126, 198, 16, 5, 2, "E0F2FA", { 18: 0.8 });
  const smoke = b.group("Chimney smoke", 126, 192, 0, { 18: 0.4 });
  for (const [ox, oy, w] of [[0, 0, 12], [4, -13, 16], [10, -28, 20]]) {
    b.oval(smoke, ox, oy, w, w * 0.75, "9CB8C8D0");
  }
  ambientWave(smoke, 14, 192, 6, 2, 0.2, 12);
  ambientWave(smoke, 13, 126, 5, 1, 0.1, 12);
  ambientWave(smoke, 18, 0.32, 0.12, 2, 0.3, 10);
  ambientWave(smoke, 16, 1, 0.12, 2, 0.2, 10);
  ambientWave(smoke, 17, 1, 0.12, 2, 0.2, 10);

  // Warm windows, doors, balcony rail and beams sit in front of the tower body.
  const winGlow = (x, y, w, h) => b.rect(tower, x, y, w + 26, h + 30, 8, "3AFFC96D");
  winGlow(154, 286, 24, 36);
  b.rect(tower, 154, 286, 22, 38, 5, "102532");
  b.rect(tower, 154, 286, 16, 32, 4, "FFD27A");
  b.rect(tower, 154, 286, 3, 32, 1.5, "2A1C20");
  b.rect(tower, 154, 286, 16, 3, 1.5, "2A1C20");
  b.rect(tower, 154, 286, 9, 15, 3, "FFF0BF");
  winGlow(154, 330, 20, 24);
  b.rect(tower, 154, 332, 22, 32, 7, "102532");
  b.rect(tower, 154, 334, 15, 25, 5, "FFD98A");
  b.rect(tower, 154, 334, 2.4, 25, 1.2, "2A1C20");
  b.rect(tower, 154, 344, 12, 2, 1, "2A1C20");
  // Balcony and railing.
  b.rect(tower, 154, 306, 68, 6, 2, "122B3A");
  b.rect(tower, 154, 300, 58, 3, 1.5, "C8E4EC", { 18: 0.65 });
  b.path(tower, "2A5668", [[122, 300], [186, 300]], 3.4);
  for (const x of [124, 138, 152, 166, 180]) b.rect(tower, x, 295, 2.4, 24, 1, "254A5C");
  b.rect(tower, 154, 301, 60, 2.2, 1, "D8F0F8", { 18: 0.55 });
  // Timber braces, a warm doorway and stone courses sit in front of the body.
  b.path(tower, "234E5E", [[132, 244], [126, 348]], 3.6);
  b.path(tower, "234E5E", [[176, 244], [182, 348]], 3.6);
  b.path(tower, "0B1E2C", [[154, 246], [150, 306]], 2.4);
  b.rect(tower, 154, 342, 22, 28, 7, "0A1C28");
  b.rect(tower, 154, 344, 16, 22, 5, "FFD27A", { 18: 0.92 });
  b.rect(tower, 154, 344, 2.2, 22, 1, "2A1C20");
  for (const y of [258, 274, 292, 318, 338]) {
    b.path(tower, "3E6A78", [[134, y], [174, y]], 1.4, { 18: 0.35 });
  }
  // Tapered tower body behind those details.
  b.path(tower, [154, 250, 154, 360, "24566A", "173B4C", "0F2535"], [
    [131, 350], [138, 300], [138, 244], [170, 244], [170, 300], [177, 350],
  ]);
  // Rocky foundation blocks.
  b.path(tower, "0F2634", [[116, 352], [194, 352], [204, 372], [110, 372]]);
  b.path(tower, "4E7C8A", [[116, 353], [194, 353]], 2, { 18: 0.45 });

  // Keeper silhouette with lantern on the right-hand ledge.
  const keeper = b.group("Keeper", 222, 342);
  b.path(keeper, "07131F", [
    [-14, 0], [-12, -22], [-16, -44], [-8, -62], [0, -66], [8, -62], [16, -44],
    [18, -22], [20, 0],
  ]);
  b.path(keeper, "07131F", [[-12, -62], [-18, -72], [0, -86], [16, -72], [12, -62]]);
  b.oval(keeper, 0, -64, 15, 15, "07131F");
  b.path(keeper, "07131F", [[6, -48], [18, -42], [28, -40]], 5.2);
  b.path(keeper, "24566A", [[-9, -34], [-22, -16], [-24, 0]], 4);
  b.path(keeper, "8FC8D8", [[-16, -44], [-10, -64], [0, -80]], 1.6, { 18: 0.45 });
  // Scarf trailing in the wind.
  b.path(keeper, "B74854", [[-8, -56], [-26, -52], [-36, -60]], 3.2);
  const lantern = b.group("Lantern", 250, 302);
  b.oval(lantern, 0, 0, 26, 26, "34FFD07A");
  const lanternGlow = b.oval(lantern, 0, 0, 56, 56, "20FFD07A");
  b.oval(lantern, 0, 0, 11, 14, "FFF3B0");
  b.path(lantern, "C99E62", [[0, -10], [0, -17], [-5, -17], [5, -17]], 2.4);
  ambientWave(lanternGlow.id, 16, 1, 0.23, 4, 0.1, 16);
  ambientWave(lanternGlow.id, 17, 1, 0.23, 4, 0.1, 16);

  // Wooden switchback stairs climbing the cliff to the door.
  const stairs = b.group("Cliff stairs", 0, 0);
  for (let i = 0; i < 8; i++) {
    const sx = 44 + i * 9;
    const sy = 432 - i * 10;
    b.rect(stairs, sx + 13, sy, 28, 6, 2, "122C3A");
    b.rect(stairs, sx + 13, sy - 2, 28, 2.4, 1.2, "DCEFF8", { 18: 0.7 });
  }
  b.path(stairs, "1E4150", [[50, 426], [112, 356]], 3.6);
  for (let i = 0; i < 5; i++) {
    const px = 54 + i * 14, py = 420 - i * 16;
    b.rect(stairs, px, py - 12, 2.4, 26, 1, "254C5C");
  }
  b.path(stairs, "254C5C", [[52, 408], [110, 344]], 2.6);
  b.path(stairs, "DFF4FF", [[52, 406], [110, 342]], 1.2, { 18: 0.6 });

  // Left cliff details sit in front of the base mass below.
  b.path(0, "E0F4FF", [
    [0, 342], [44, 331], [92, 334], [138, 344], [188, 350], [238, 360],
    [282, 378], [318, 400], [342, 426], [350, 442], [336, 430], [310, 406],
    [276, 386], [234, 370], [184, 360], [136, 353], [90, 344], [42, 342], [0, 350],
  ], 0, { 18: 0.85 });
  b.path(0, "9CCADE", [[0, 350], [42, 342], [90, 344], [136, 353], [184, 360], [234, 370], [276, 386], [310, 406], [336, 430]], 2.2, { 18: 0.55 });
  b.path(0, "123448", [
    [22, 372], [80, 358], [132, 390], [194, 394], [232, 378], [280, 412],
    [232, 434], [166, 418], [100, 440], [44, 418],
  ], 0, { 18: 0.8 });
  b.path(0, [24, 360, 24, 470, "2B566A", "173749", "0C2132"], [
    [8, 390], [58, 366], [96, 388], [64, 442], [18, 462],
  ], 0, { 18: 0.55 });
  b.path(0, "4E8296", [[100, 346], [118, 363], [132, 348]], 1.8, { 18: 0.5 });
  b.path(0, "E4F6FF", [[44, 404], [88, 386], [136, 402], [176, 392], [156, 408], [102, 402], [64, 418]], 0, { 18: 0.7 });
  // Icy waterfall streak on the cliff face.
  b.path(0, "9ED6E8", [[296, 398], [302, 436], [296, 466], [288, 438]], 0, { 18: 0.55 });
  b.path(0, "E6FAFF", [[297, 402], [299, 436]], 1.6, { 18: 0.65 });
  // Small snow-dusted pine on the left cliff.
  const pineSmall = b.group("Small pine", 36, 374);
  for (const [yTop, yBot, w] of [[-64, -46, 14], [-46, -26, 20], [-26, -4, 26]]) {
    b.path(pineSmall, "E2F4FF", [[0, yTop - 2], [w * 0.5, yBot - 4], [0, yBot - 6], [-w * 0.5, yBot - 4], [0, yTop - 2]], 0, { 18: 0.8 });
    b.path(pineSmall, "143C4A", [[0, yTop], [w * 0.55, yBot], [0, yBot - 6], [-w * 0.55, yBot], [0, yTop]]);
  }
  ambientWave(pineSmall, 15, 0, 0.012, 2, 0.3, 12);
  // Base cliff mass is deepest, behind the tower, stairs and snow details.
  b.path(0, [160, 334, 160, 520, "1D4354", "0F2A3A", "081A27"], [
    [0, 342], [44, 331], [92, 334], [138, 344], [188, 350], [238, 360],
    [282, 378], [318, 400], [342, 426], [356, 452], [352, 480], [0, 480],
  ]);

  // ---------- telescope beam from the objective lens ----------
  const beam = b.group("Telescope beam", 242, 176, 0, { 15: -0.48, 18: 0.6 });
  b.path(beam, [0, 0, 370, -82, "7AE9FFF2", "3CA8F6E8", "00A8F6E8"], [
    [8, -7], [326, -105], [386, -41], [10, 7],
  ]);
  b.path(beam, [0, 0, 300, -68, "66FFFFFF", "22C8FFF8", "00C8FFF8"], [
    [8, -3], [270, -72], [310, -36], [9, 3],
  ]);

  // ---------- horizon mist bands ----------
  const mistGroups = [];
  for (const [x, y, w, s] of [[170, 386, 460, 1], [590, 370, 390, 0.82], [390, 350, 320, 0.58]]) {
    const g = b.group("Horizon mist", x, y, 0, { 16: s, 17: s });
    const m1 = b.path(g, [0, -12, 0, 14, "30C9F7F3", "00C9F7F3"], [
      [-w * 0.5, 2], [-w * 0.42, -9], [-w * 0.26, -12], [-w * 0.12, -5],
      [0, -15], [w * 0.16, -8], [w * 0.32, -13], [w * 0.46, -3], [w * 0.5, 4],
      [w * 0.3, 10], [0, 12], [-w * 0.3, 9],
    ]);
    mistGroups.push({ g, m1 });
  }

  // ---------- distant valley village lights on the ridge ----------
  const villageGroups = [];
  for (const [gi, dots] of [
    [[430, 372, 4], [454, 367, 3], [476, 373, 4], [498, 365, 3], [516, 370, 3]],
    [[544, 362, 3], [562, 357, 4], [582, 364, 3], [604, 358, 3], [620, 365, 4]],
    [[380, 378, 3], [398, 381, 3], [640, 372, 3]],
  ].entries()) {
    const g = b.group("Village lights " + gi, 0, 0);
    for (const [x, y, d] of dots) {
      b.oval(g, x, y, d * 3.2, d * 3.2, "38FFC878");
      b.oval(g, x, y, d, d, "FFE6A0");
    }
    villageGroups.push(g);
    ambientWave(g, 18, 0.75, 0.2, 2 + (gi % 2), gi * 0.27, 12);
  }
  // Tiny roof silhouettes under the lights.
  for (const [x, y, w] of [[430, 376, 16], [476, 377, 18], [562, 362, 14], [604, 363, 16]]) {
    b.path(0, "0E2236", [[x - w * 0.5, y], [x, y - 6], [x + w * 0.5, y]]);
  }

  // ---------- frozen inlet with snowbanks and reflection ----------
  const bandColors = [
    ["77E9FFF2", "77E9FFF2", "B3FFE5A0"],
    ["66A8F8EC", "66A8F8EC", "88A0F4FF"],
    ["77FFD6E8", "77FFD6E8", "B3FFF3D0"],
  ];
  const bands = [];
  for (const [i, [x, y, w, h]] of [
    [348, 423, 112, 4], [404, 431, 78, 3.4], [316, 438, 95, 3.4],
    [432, 443, 88, 3.8], [362, 450, 64, 3], [470, 455, 52, 3],
    [326, 461, 42, 2.6], [410, 464, 30, 2.4], [252, 440, 34, 2.4], [260, 452, 24, 2],
  ].entries()) {
    bands.push(b.rect(0, x, y, w, h, h * 0.5, bandColors[1][i % 3], { 18: 0.6 }));
  }
  // Warm lantern and village reflection streaks.
  b.rect(0, 258, 435, 32, 2.4, 1.2, "99FFD890", { 18: 0.55 });
  b.rect(0, 262, 445, 20, 2, 1, "88FFE6A8", { 18: 0.45 });
  b.rect(0, 520, 432, 46, 2.2, 1.1, "88FFE0A0", { 18: 0.4 });
  // Snowbanks at the inlet edges.
  b.path(0, "E0F4FF", [[208, 414], [244, 406], [278, 408], [282, 418], [248, 418], [218, 424]], 0, { 18: 0.85 });
  b.path(0, "D4ECFA", [[598, 410], [630, 406], [650, 414], [632, 422], [604, 418]], 0, { 18: 0.82 });
  b.path(0, "E8F8FF", [[282, 454], [330, 462], [354, 472], [316, 474], [278, 466]], 0, { 18: 0.72 });
  b.path(0, "9FCAD8", [[212, 414], [278, 406], [350, 410], [430, 404], [512, 410], [582, 406], [648, 414]], 2.2, { 18: 0.55 });
  b.path(0, "7FB4C6", [[270, 432], [348, 424], [432, 430], [506, 424], [576, 431]], 1.4, { 18: 0.35 });
  b.path(0, [400, 407, 400, 480, "1D6474", "10465E", "0A2238"], [
    [212, 414], [278, 406], [350, 410], [430, 404], [512, 410], [582, 406],
    [648, 414], [612, 442], [548, 458], [486, 470], [420, 474], [350, 464],
    [282, 450], [236, 432],
  ]);

  // ---------- layered ridges behind the inlet ----------
  b.path(0, [400, 348, 400, 420, "1E3A56", "10243E"], [
    [0, 362], [44, 354], [86, 360], [130, 350], [176, 366], [222, 358],
    [268, 376], [310, 368], [356, 384], [412, 366], [466, 378], [522, 358],
    [574, 366], [628, 348], [680, 362], [732, 346], [800, 358], [800, 420], [0, 420],
  ]);
  b.path(0, "D4ECFA", [[58, 304], [78, 312], [68, 318], [58, 312], [48, 320]], 0, { 18: 0.7 });
  b.path(0, "C4E0F0", [[166, 296], [190, 306], [176, 312], [164, 304], [150, 312]], 0, { 18: 0.65 });
  b.path(0, "D4ECFA", [[512, 290], [538, 302], [522, 310], [508, 300], [494, 309]], 0, { 18: 0.68 });
  b.path(0, "C4E0F0", [[638, 288], [662, 298], [646, 306], [632, 298], [616, 306]], 0, { 18: 0.6 });
  b.path(0, [400, 310, 400, 390, "34567C", "1E3A64", "142A4A"], [
    [0, 322], [58, 304], [108, 320], [166, 296], [214, 318], [278, 300],
    [334, 322], [392, 298], [448, 318], [512, 290], [574, 314], [638, 288],
    [704, 312], [758, 294], [800, 306], [800, 390], [0, 390],
  ]);

  // ---------- curved aurora curtains (arcs, veils and fine filaments) ----------
  const layerSpecs = [
    {
      name: "High veil", ax: 400, ay: 162, baseRot: 0.0, phase: 0.04,
      ribbons: [
        {
          stops: ["0A8CFFE0", "B85CF2C6", "E07CF4C8", "1274E8E8"], alpha: 0.88,
          segs: [
            [-410, 96], [-270, -42, -110, -150, 30, -136], [170, -124, 290, -12, 410, 54],
            [410, 116], [286, 48, 162, -58, 26, -70], [-118, -80, -260, 22, -410, 152], [-406, 146],
          ],
        },
        {
          stops: ["0A6CF3C8", "9070EED8", "C880F4E0", "0A4FD4D8"], alpha: 0.58,
          segs: [
            [-394, 130], [-252, -8, -96, -108, 36, -96], [164, -86, 286, 24, 404, 80],
            [402, 110], [272, 48, 150, -44, 28, -52], [-104, -60, -244, 44, -394, 174],
          ],
        },
      ],
      filaments: [
        [-236, -10, -260, 96, 16, "34B8FFE8"], [-160, -72, -176, 98, 22, "4468F0D8"],
        [-84, -112, -96, 110, 18, "4C8CF4E8"], [-8, -126, -14, 118, 26, "446CF0DC"],
        [72, -104, 86, 112, 20, "4C7CF4E8"], [156, -70, 182, 102, 24, "445CF0DC"],
        [240, -20, 272, 92, 16, "3C9CF8E8"],
      ],
    },
    {
      name: "Left fan", ax: 170, ay: 128, baseRot: -0.06, phase: 0.24,
      ribbons: [
        {
          stops: ["0A4FC8D0", "A868F0D0", "B050E4BC", "0A1C6A88"], alpha: 0.78,
          segs: [
            [-164, 92], [-96, -18, -20, -84, 42, -78], [118, -68, 170, 10, 222, 58],
            [212, 102], [152, 42, 94, -24, 34, -32], [-28, -42, -98, 24, -164, 134],
          ],
        },
        {
          stops: ["0A5CE0D8", "8C64E8D4", "A072F0D8", "0A348CB0"], alpha: 0.56,
          segs: [
            [-178, 132], [-112, 22, -34, -42, 34, -34], [100, -26, 158, 34, 216, 88],
            [210, 118], [146, 68, 88, 8, 26, 2], [-34, -6, -106, 60, -172, 166],
          ],
        },
      ],
      filaments: [
        [-124, -4, -150, 92, 20, "34A8FFE8"], [-62, -54, -78, 92, 24, "3C88F4E8"],
        [-8, -74, -8, 98, 18, "4870F0E0"], [46, -68, 64, 90, 22, "3C8CF4E8"],
        [102, -34, 132, 82, 18, "3488F0E0"],
      ],
    },
    {
      name: "Right veil", ax: 620, ay: 142, baseRot: 0.08, phase: 0.44,
      ribbons: [
        {
          stops: ["0A4AD0D8", "A070ECDC", "C678ECF0", "0A2C7890"], alpha: 0.76,
          segs: [
            [-176, 106], [-110, 0, -36, -78, 28, -80], [102, -82, 156, -8, 218, 42],
            [208, 92], [148, 42, 90, -30, 28, -38], [-32, -46, -102, 26, -176, 146],
          ],
        },
        {
          stops: ["0A72E8D0", "866CEAD0", "98A8F0E0", "0A3F98A8"], alpha: 0.52,
          segs: [
            [-194, 152], [-126, 38, -48, -34, 22, -36], [94, -38, 150, 30, 212, 80],
            [204, 112], [144, 62, 86, 0, 20, -4], [-38, -8, -116, 66, -190, 184],
          ],
        },
      ],
      filaments: [
        [-132, 4, -152, 90, 18, "3880F8E8"], [-72, -46, -86, 96, 22, "3C8CF4E8"],
        [-14, -72, -14, 104, 20, "4C7CF4E8"], [48, -64, 62, 92, 18, "4074F0E0"],
        [108, -26, 126, 82, 16, "3498F8E8"],
      ],
    },
    {
      name: "Low arc", ax: 420, ay: 286, baseRot: 0.0, phase: 0.62,
      ribbons: [
        {
          stops: ["0068E8D8", "7A64F0D0", "8A7CF4DC", "0058D0C8"], alpha: 0.55,
          segs: [
            [-390, 42], [-260, -28, -120, -62, 10, -58], [140, -54, 270, -8, 386, 34],
            [386, 66], [268, 28, 138, -20, 10, -24], [-120, -28, -260, 14, -390, 76],
          ],
        },
      ],
      filaments: [
        [-230, -8, -252, 50, 12, "2E74F0D8"], [-120, -44, -132, 46, 14, "3870F0D8"],
        [10, -52, 10, 48, 14, "3C74F4E0"], [146, -38, 160, 44, 12, "306CF0D8"],
        [274, -10, 296, 42, 10, "2C70E8D0"],
      ],
    },
  ];
  const layerPalettes = [
    [ // 微光: cool teal/blue, translucent
      [
        ["0A5EC8C8", "805AD8C8", "9A62D6C8", "0E246A88"],
        ["0A48B0B8", "6E5ACAD0", "8856C8D0", "08205878"],
      ],
      [
        ["0A4AAEB8", "9060D0C8", "A65CCCB8", "0A1E6078"],
        ["0A3EA0B0", "7A58C4C8", "905AC4C8", "081E586C"],
      ],
      [
        ["0A48AEC0", "8064D0D0", "9868D0D8", "0A246A80"],
        ["0A3EA2B4", "705EC4D0", "825CC4D0", "081E5C70"],
      ],
      [
        ["005CBECE", "7056D8C8", "8060DCC8", "004AA8B8"],
      ],
    ],
    [ // 涌动 (default): luminous emerald, aqua and violet
      [
        ["0A8CFFE0", "C05CF2C6", "EA78F4CC", "1274E8E8"],
        ["0A6CF3D8", "A870EEDC", "DC80F4E4", "0A4FD4D8"],
      ],
      [
        ["0A4FC8D0", "B868F0D8", "C850E4C8", "0A1C6A88"],
        ["0A5CE0D8", "9A64E8DC", "B672F0E0", "0A348CB0"],
      ],
      [
        ["0A4AD0D8", "A670ECE4", "D678ECF4", "0A2C7890"],
        ["0A72E8D0", "906CEADC", "A6A8F0E6", "0A3F98A8"],
      ],
      [
        ["0068E8E0", "8864F0D8", "9A7CF4E4", "0058D0D8"],
      ],
    ],
    [ // 爆发: rose, magenta and gold
      [
        ["0A9A2458", "D8FF4F86", "F0FF8A7A", "182A1248"],
        ["0A8C2050", "B8FF6A94", "D8FFB8A8", "14261240"],
      ],
      [
        ["0A7A1C48", "D0FF4A7E", "E8FF7A6E", "12201240"],
        ["0A882454", "B0FF7A9A", "D0FFD0A8", "122A1648"],
      ],
      [
        ["0A841E50", "D2FF568C", "EAFF9AA8", "14261448"],
        ["0A902858", "B4FF7A9E", "D2FFC8B0", "142C184C"],
      ],
      [
        ["008A1C50", "B0FF5A88", "C8FF8C8C", "006A1648"],
      ],
    ],
  ];
  const layers = [];
  for (const [li, spec] of layerSpecs.entries()) {
    const g = b.group(spec.name, spec.ax, spec.ay);
    const ribbons = [];
    for (const r of spec.ribbons) {
      const shape = b.path(g, [0, -150, 0, 160, r.stops[0], r.stops[1], r.stops[2], r.stops[3]], r.segs, 0, { 18: r.alpha });
      ribbons.push({ shape, stops: shape.color });
    }
    const fil = b.group("Filaments " + li, 0, 0, g);
    const filaments = spec.filaments.map(([x0, y0, x1, y1, w, color], i) => {
      const f = b.path(fil, [0, y0, 0, y1, color, "00" + color.slice(2), color, "00" + color.slice(2)], [
        [x0, y0], [x0 + 18, y0 + (y1 - y0) * 0.34, x0 - 16, y0 + (y1 - y0) * 0.68, x1, y1],
        [x1 + w, y1], [x1 + w - 14, y0 + (y1 - y0) * 0.64, x0 + w + 22, y0 + (y1 - y0) * 0.3, x0 + w * 0.4, y0],
      ], 0, { 18: 0.38 + (i % 3) * 0.08 });
      return { f, phase: i * 0.17 };
    });
    const hi = b.path(g, "D8FFF6", [
      ...spec.ribbons[0].segs.slice(0, 3).map((p) => p.slice(-2)),
    ], 2.2, { 18: 0.32 });
    layers.push({ g, spec, ribbons, fil, filaments, hi });
  }

  // ---------- high clouds ----------
  const cloudG = b.group("High cloud", 0, 0, 0, { 18: 0.78 });
  const cloudStops = [];
  {
    const cloud = b.path(cloudG, [0, -8, 0, 12, "26A8E0F4", "1290C8E0", "0C6CA8CC", "0678B4D0"], [
      [-40, 80], [110, 56, 240, 96, 420, 68], [560, 48, 670, 88, 840, 58],
      [840, 78], [672, 106, 548, 68, 414, 90], [238, 114, 112, 78, -40, 102],
    ]);
    cloudStops.push(cloud.color);
    const wisp = b.path(cloudG, [0, -4, 0, 8, "1C9CC8E0", "0E8CC0D8", "0680B8CC", "0080B8C0"], [
      [220, 154], [330, 132, 460, 168, 600, 144], [670, 134, 730, 148, 760, 154],
      [640, 170, 470, 148, 330, 174], [278, 178, 240, 166, 220, 154],
    ]);
    cloudStops.push(wisp.color);
  }
  ambient.push([cloudG, 13, wave(D, 0, 22, 1, 0.2, 16)]);

  // ---------- stars ----------
  for (let i = 0; i < 46; i++) {
    const x = (i * 193 + 41) % 800;
    const y = (i * 113 + 17) % 270 + 8;
    const size = 1.1 + (i % 5) * 0.55;
    const color = i % 4 === 0 ? "FFEFC8" : i % 3 === 0 ? "CFE8FF" : "E6F6FF";
    const base = 0.35 + (i % 4) * 0.12;
    const s = i % 8 === 0
      ? sparkle(b, 0, x, y, size * 3.4, color, { 18: base })
      : b.oval(0, x, y, size * 2.2, size * 2.2, color, { 18: base });
    ambientWave(s.id, 18, base, 0.3, 1 + (i % 3), (i * 0.137) % 1, 12);
  }
  for (const [i, [x, y, size]] of [[118, 92, 8], [492, 74, 10], [704, 124, 7], [352, 44, 6], [606, 58, 5], [252, 148, 5]].entries()) {
    const s = sparkle(b, 0, x, y, size, "FFF5D8", { 18: 0.72 });
    ambientWave(s.id, 18, 0.72, 0.26, 2, i * 0.17, 16);
    ambientWave(s.id, 15, 0, 0.12, 2, i * 0.13, 12);
  }

  // ---------- horizon glow and night sky ----------
  const glowShape = b.add(3, { 5: 0, 13: 350, 14: 300 });
  b.add(4, { 5: glowShape, 20: 680, 21: 340 });
  const glowFill = b.add(20, { 5: glowShape });
  const glowGrad = b.add(17, { 5: glowFill, 42: 0, 33: 0, 34: 300, 35: 130 });
  const glowStops = [
    b.add(19, { 5: glowGrad, 38: rgb("405F4DE8"), 39: 0 }),
    b.add(19, { 5: glowGrad, 38: rgb("245E48D0"), 39: 0.45 }),
    b.add(19, { 5: glowGrad, 38: rgb("005F4DE8"), 39: 1 }),
  ];
  const sky = b.rect(0, 400, 240, 800, 480, 0, [0, -240, 0, 240, "0A1838", "11345C", "16506E", "1D5E72"]);
  const skyStops = sky.color;

  // ---------- per-state tracks ----------
  const stateColors = [
    [
      { fill: "234A56", ring: "9DC4CC", halo: 0.35, icon: 1 },
      { fill: "183A48", ring: "8A7A60", halo: 0.1, icon: 0.68 },
      { fill: "3A2238", ring: "76604F", halo: 0.1, icon: 0.65 },
    ],
    [
      { fill: "1B4250", ring: "8A7A60", halo: 0.12, icon: 0.7 },
      { fill: "2FE0AC", ring: "F5DCA8", halo: 0.9, icon: 1 },
      { fill: "2A3856", ring: "8A765A", halo: 0.12, icon: 0.7 },
    ],
    [
      { fill: "1C3B4E", ring: "907A5E", halo: 0.12, icon: 0.7 },
      { fill: "3C2A4C", ring: "8B6E55", halo: 0.1, icon: 0.7 },
      { fill: "E23A70", ring: "FFE0B0", halo: 0.95, icon: 1 },
    ],
  ];
  const snowAmp = [-8, 18, 44];
  const snowCycles = [1, 1, 2];
  const snowAlpha = [0.34, 0.62, 0.95];
  const beamAlpha = [0.3, 0.62, 0.9];
  const beamAmp = [0.025, 0.07, 0.13];
  const beamCycles = [1, 1, 2];
  const mistPalette = [
    ["30B6ECF0", "00B6ECF0"], ["38C9F7F3", "00C9F7F3"], ["3CFFA8C8", "00FFA8C8"],
  ];
  const cloudPalette = [
    ["1890CCE8", "0E78B4D0", "0A6498BC", "046094B8"],
    ["2AA8E0F4", "1A88C4E0", "1474AED0", "0E6CA8C8"],
    ["2EFF9CB8", "1AA0A8D0", "147C8EC0", "0E7C90B8"],
  ];
  const lensPalette = [
    ["C6F7FF", "4FCBD0", "1B5570"],
    ["D8FFF4", "5BF0C0", "175E70"],
    ["FFE6F0", "FF83A8", "4A1F55"],
  ];
  const glowPalette = [
    ["3458C0D8", "1C4AA8C0", "0058C0D8"],
    ["4C5F4DE8", "2C5E48D0", "005F4DE8"],
    ["58FF5D8C", "309A2C78", "00FF5D8C"],
  ];
  const skyPalette = [
    ["08142E", "0D2648", "123F5C", "174C63"],
    ["0A1838", "11345C", "16506E", "1D5E72"],
    ["160C30", "2A1848", "3A205C", "33264E"],
  ];
  const bandX = [348, 404, 316, 432, 362, 470, 326, 410, 252, 260];
  for (let si = 0; si < 3; si++) {
    const t = states[si];
    for (let bi = 0; bi < 3; bi++) {
      const item = buttons[bi];
      const sel = bi === si;
      const sc = stateColors[si][bi];
      t.push([item.semantic, 997, [[0, sel]]]);
      t.push([item.button.color, 37, [[0, rgb(sc.fill)]]]);
      t.push([item.ring.color, 37, [[0, rgb(sc.ring)]]]);
      t.push([item.icon, 18, [[0, sc.icon]]]);
      t.push([item.halo, 18, wave(D, sel ? sc.halo * 0.7 : 0, sel ? sc.halo * 0.26 : 0, 1, 0.2, 12)]);
      t.push([item.halo, 16, [[0, sel ? 1 : 0.72]]]);
      t.push([item.halo, 17, [[0, sel ? 1 : 0.72]]]);
    }
    t.push([snow, 13, wave(D, 0, snowAmp[si], snowCycles[si], 0.1, 20)]);
    t.push([snow, 18, wave(D, snowAlpha[si], snowAlpha[si] * 0.22, 2, 0.1, 12)]);
    t.push([snow, 15, wave(D, 0, si === 2 ? 0.06 : 0.015, 1, 0.2, 12)]);
    t.push([beam, 15, wave(D, -0.48 + [-0.02, 0, 0.03][si], beamAmp[si], beamCycles[si], 0.15, 24)]);
    t.push([beam, 18, wave(D, beamAlpha[si], beamAlpha[si] * 0.32, 1, 0.2, 16)]);

    // Curved light layers.
    for (const [li, layer] of layers.entries()) {
      const cycles = si === 0 ? [1, 1, 1] : si === 1 ? [1, 2, 2] : [2, 3, 4];
      const amp = si === 0 ? 0.5 : si === 1 ? 1 : 1.5;
      const phase = layer.spec.phase;
      t.push([layer.g, 13, wave2(D, layer.spec.ax, 16 * amp, cycles[0], phase, 20, 5 * amp)]);
      t.push([layer.g, 14, wave(D, layer.spec.ay, 5 * amp, cycles[0], phase + 0.2, 14)]);
      t.push([layer.g, 15, wave2(D, layer.spec.baseRot, 0.04 * amp, cycles[1], phase + 0.1, 18, 0.012 * amp)]);
      t.push([layer.g, 16, wave(D, 1, 0.045 * amp, cycles[2], phase + 0.3, 14)]);
      t.push([layer.g, 17, wave(D, 1, 0.03 * amp, cycles[0], phase + 0.15, 14)]);
      t.push([layer.g, 18, wave(D, [0.62, 1, 0.96][si], 0.06, 2, phase, 12)]);
      for (const [ri, ribbon] of layer.ribbons.entries()) {
        const pal = layerPalettes[si][li][Math.min(ri, layerPalettes[si][li].length - 1)];
        ribbon.stops.forEach((stop, k) => t.push([stop, 38, [[0, rgb(pal[k])]]]));
        const a = layer.spec.ribbons[ri].alpha * [0.7, 1, 1.04][si];
        t.push([ribbon.shape.id, 18, wave(D, a, a * (si === 0 ? 0.14 : 0.24), cycles[1], phase + ri * 0.19, 16)]);
      }
      t.push([layer.fil, 15, wave(D, 0, 0.035 * amp, cycles[1], phase + 0.22, 16)]);
      t.push([layer.fil, 18, [[0, si === 0 ? 0.55 : si === 1 ? 0.85 : 1]]]);
      for (const { f, phase: fp } of layer.filaments) {
        t.push([f.id, 18, wave(D, si === 0 ? 0.16 : si === 1 ? 0.32 : 0.46, 0.16, cycles[2], phase + fp, 14)]);
      }
      t.push([layer.hi.id, 18, wave(D, si === 0 ? 0.1 : si === 1 ? 0.28 : 0.4, 0.12, cycles[2], phase + 0.3, 12)]);
    }
    for (const { m1 } of mistGroups) {
      m1.color.forEach((stop, k) => t.push([stop, 38, [[0, rgb(mistPalette[si][k])]]]));
    }
    for (const stops of cloudStops) {
      stops.forEach((stop, k) => t.push([stop, 38, [[0, rgb(cloudPalette[si][k])]]]));
    }
    lensStops.forEach((stop, k) => t.push([stop, 38, [[0, rgb(lensPalette[si][k])]]]));
    t.push([scopeGlass, 16, wave(D, 1, 0.035, 2, 0.1, 12)]);
    t.push([scopeGlass, 17, wave(D, 1, 0.035, 2, 0.1, 12)]);
    glowStops.forEach((stop, k) => t.push([stop, 38, [[0, rgb(glowPalette[si][k])]]]));
    skyStops.forEach((stop, k) => t.push([stop, 38, [[0, rgb(skyPalette[si][k])]]]));
    for (const [i, band] of bands.entries()) {
      t.push([band.color, 37, [[0, rgb(bandColors[si][i % 3])]]]);
      t.push([band.id, 13, wave(D, bandX[i], 7 + si * 3, 1 + (i % 2), i * 0.13, 16)]);
      t.push([band.id, 18, wave(D, si === 0 ? 0.34 : si === 1 ? 0.64 : 0.84, 0.16, 2, i * 0.17, 12)]);
    }
    t.push([motes, 18, wave(D, si === 0 ? 0.1 : si === 1 ? 0.8 : 0.94, si === 0 ? 0.04 : 0.15, 1, 0.1, 12)]);
    t.push([motes, 14, wave(D, 0, si === 0 ? 4 : si === 1 ? 18 : 30, 1, 0.1, 16)]);
  }

  // ---------- clips and state machine ----------
  for (const [i, tracks] of states.entries()) b.clip(MODES[i], D, clampOpacity(tracks), 1);
  b.clip("Ambient", D, clampOpacity(ambient), 1);

  b.add(53, { 55: "Aurora Observatory" });
  b.add(57, { 138: "Ambient" });
  b.add(61, { 149: 3 });
  b.add(62);
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(64);

  b.add(57, { 138: "Mood" });
  for (const index of MODES.keys()) b.add(61, { 149: index });
  b.add(63);
  b.add(62);
  for (const index of MODES.keys()) {
    b.add(65, { 151: index });
    b.add(482);
    b.add(474);
    b.add(447, { 586: 637, 588: [0, 0] });
    b.add(479);
    b.add(485, { 653: index });
  }
  b.add(64);
  for (const [index, item] of buttons.entries()) {
    b.add(654, { 138: MODES[index], 224: item.button.id });
    b.add(658, { 965: 6 });
    b.add(669, { 965: 16 });
    b.add(670);
    b.add(474, { 637: index });
    b.add(447, { 586: 637, 587: 1, 588: [0, 0] });
    b.add(487);
  }
  b.records.splice(1, 0,
    [438, { 572: "Mood" }],
    ...MODES.map((key) => [445, { 578: key }]),
    [435, { 557: "Aurora" }],
    [439, { 557: "mood", 574: 0 }],
    [437, { 4: "Default", 566: 0 }],
    [432, { 554: 0, 560: 1 }],
  );
  return b.bytes();
}
