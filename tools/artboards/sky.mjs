import { Board, rgb } from "./format.mjs";

const modes = ["Dawn", "Day", "Night"];
const duration = 480;

function controls(board, pose) {
  const ink = "182341", paper = "FFF7DE";
  const tabs = modes.map((label, index) => {
    const x = 300 + 100 * index;
    const icon = board.group(label, x, 414);
    const paints = [];
    const line = (...points) => paints.push(board.path(icon, index ? paper : ink, points, 3.5));
    if (index === 0) {
      line([-17, 6], [17, 6]);
      line([-9, 13], [9, 13]);
      line([-10, 5], [-10, -8, 10, -8, 10, 5]);
      line([0, -11], [0, -16]);
      line([-12, -6], [-16, -10]);
      line([12, -6], [16, -10]);
    } else if (index === 1) {
      paints.push(board.oval(icon, 0, 0, 17, 17, paper));
      for (let i = 0; i < 8; i++) {
        const a = i * Math.PI / 4;
        line([13 * Math.cos(a), 13 * Math.sin(a)], [17 * Math.cos(a), 17 * Math.sin(a)]);
      }
    } else {
      paints.push(board.path(icon, paper, [
        [-3, -16], [-22, -10, -18, 15, 0, 15], [7, 15, 13, 10, 15, 4],
        [0, 9, -8, -4, -3, -16],
      ]));
      paints.push(board.shape(icon, 9, -9, paper, 52, { 20: 13, 21: 16, 125: 4, 127: .31 }));
    }
    const button = board.rect(0, x, 414, 96, 64, 32, index ? ink : paper, { 4: label });
    const semantic = board.add(668, { 5: button.id, 982: 12, 983: label, 987: 34 });
    pose(semantic, 997, modes.map((_, i) => index === i));
    pose(button.color, 37, modes.map((_, i) => rgb(index === i ? paper : ink)));
    for (const paint of paints) {
      pose(paint.color, 37, modes.map((_, i) => rgb(index === i ? ink : paper)));
    }
    return button.id;
  });
  board.rect(0, 400, 414, 312, 80, 40, ink);
  board.rect(0, 400, 414, 315, 83, 42, "90FFF4CE");
  board.rect(0, 400, 419, 316, 84, 42, "4210112F");
  return tabs;
}

function lake(board, pose, wave) {
  const mask = board.rect(0, 400, 240, 800, 480, 36, "00000000");
  const scene = board.group("Alpine Lake");
  board.add(42, { 5: scene, 92: mask.id, 94: 1 });
  function layer(colors, points, extra) {
    const shape = board.path(scene, colors[0], points, 0, extra);
    pose(shape.color, 37, colors.map(rgb));
  }
  function gradient(y1, y2, colors, points) {
    const fill = board.path(scene, [0, y1, 0, y2, ...colors[0]], points);
    for (const [i, stop] of fill.color.entries()) pose(stop, 38, colors.map(c => rgb(c[i])));
  }
  function sparkle(parent, x, y, size, color) {
    return board.shape(parent, x, y, color, 52, { 20: size, 21: size * 1.36, 125: 4, 127: .25 });
  }

  // The nearest shoreline is drawn over the roots of the foreground firs.
  const near = ["2A2346", "103F50", "100F32"];
  const middle = ["4B365B", "176358", "171949"];
  const distant = ["655079", "258073", "282866"];
  function fir(x, y, height, colors) {
    layer(colors, [
      [-3, 0], [-3, -12], [-26, -10], [-18, -18, -13, -28, -12, -33],
      [-21, -30], [-14, -40, -10, -46, -8, -55], [-15, -52], [-9, -62, -7, -68, -5, -76],
      [-10, -73], [-5, -83, -2, -93, 0, -100], [3, -90, 6, -81, 11, -72],
      [5, -75], [7, -66, 11, -59, 15, -53], [8, -55],
      [12, -43, 16, -38, 21, -30], [12, -33], [15, -23, 21, -16, 26, -10],
      [3, -12], [3, 0],
    ], { 13: x, 14: y, 16: height / 100, 17: height / 100 });
  }
  const fireflies = board.group("Fireflies", 0, 0, scene, { 18: 0 });
  pose(fireflies, 18, [0, 0, 1]);
  for (const [x, y, d] of [[36, 313, 4], [68, 351, 3], [106, 322, 5], [122, 394, 4],
    [163, 367, 3], [197, 424, 5], [613, 409, 3], [655, 373, 5], [683, 337, 4],
    [734, 303, 5], [758, 351, 4]]) {
    const glow = board.group("Light", x, y, fireflies);
    board.oval(glow, 0, 0, d, d, "FFF68D");
    board.oval(glow, 0, 0, d * 3, d * 3, "26FFDB39");
    wave(glow, 14, y, 5, 2, x);
    wave(glow, 18, .63, .36, 2, x);
  }
  layer(near, [[0, 354], [98, 377, 171, 454, 351, 480], [0, 480]]);
  layer(near, [[800, 345], [707, 364, 685, 437, 495, 480], [800, 480]]);
  for (const [x, y, h] of [[18, 384, 202], [68, 402, 138], [115, 426, 99], [158, 444, 56],
    [674, 432, 91], [712, 417, 146], [772, 390, 216], [809, 377, 144]]) fir(x, y, h, near);
  layer(middle, [[0, 338], [165, 365, 178, 460, 414, 480], [0, 480]]);
  layer(middle, [[800, 317], [725, 336, 638, 447, 451, 480], [800, 480]]);
  for (const [x, y, h] of [[48, 378, 128], [99, 399, 115], [150, 416, 84], [187, 442, 51],
    [631, 429, 78], [664, 410, 121], [744, 376, 154]]) fir(x, y, h, middle);

  // The reflection follows the hull horizontally without rocking into it.
  const boat = board.group("Sailboat", 522, 314, scene);
  wave(boat, 13, 522, 11);
  wave(boat, 14, 314, 2, 3);
  wave(boat, 15, -.02, .033, 3, .9);
  board.path(boat, "FF553B", [[1, -85], [-21, -83], [1, -76]]);
  board.path(boat, "FFF2D6", [[-3, -74], [-3, -17], [-35, -17]]);
  board.path(boat, "FFF5C4", [[4, -40], [26, -40], [29, -35], [4, -35]]);
  board.path(boat, "F46435", [[4, -64], [15, -52, 27, -38, 33, -24], [4, -24]]);
  board.path(boat, [0, -81, 0, -12, "FFFBE0", "FFDB83"], [
    [3, -81], [11, -70, 41, -36, 38, -16], [3, -16],
  ]);
  board.rect(boat, 0, -47, 2.5, 82, 1, "3A2943");
  for (const x of [-23, -13, -3]) board.oval(boat, x, -5, 3, 3, "FFE693");
  board.path(boat, "FF7953", [[-44, -12], [47, -12], [42, -8], [-42, -8]]);
  board.path(boat, "2B2540", [[-44, -12], [47, -12], [34, 0], [-33, 0]]);
  board.oval(boat, 2, 0, 112, 6, "4C212143");
  const reflection = board.group("Sail reflection", 522, 314, scene);
  wave(reflection, 13, 522, 11);
  for (const [x, y, width, color] of [[-5, 5, 78, "79251D40"], [4, 11, 56, "96251D40"],
    [6, 18, 58, "A6FFF4C8"], [15, 24, 31, "9AFC6741"], [-12, 24, 12, "91FFF4C8"],
    [12, 30, 25, "90FC6741"], [9, 38, 13, "70FFF4C8"]]) {
    board.rect(reflection, x, y, width, 3, 2, color);
  }

  const sunX = [338, 405, 451];
  const shine = board.group("Glitter", sunX[0], 0, scene);
  pose(shine, 13, sunX);
  for (const [i, [x, y, width]] of [[0, 248, 81], [-8, 254, 64], [3, 261, 97],
    [-17, 269, 63], [28, 269, 16], [5, 277, 72], [-8, 288, 48], [10, 299, 65],
    [-17, 310, 32], [11, 318, 40], [0, 330, 23], [-11, 342, 12]].entries()) {
    const light = board.rect(shine, x, y, width, 3, 1.5, "FFF5BD");
    pose(light.color, 37, [rgb("FFF5BD"), rgb("B3FFFDE8"), rgb("BCE8D4FF")]);
    wave(light.id, 18, .68, .31, 2, i * .9);
  }
  for (const [x, y, d] of [[-53, 261, 8], [22, 280, 15], [-31, 304, 11],
    [30, 320, 8], [-2, 350, 10]]) {
    const star = sparkle(shine, x, y, d, "FFF9CD");
    wave(star.id, 18, .55, .45, 3, x);
  }
  for (const [x, y, w] of [[109, 288, 77], [179, 304, 48], [214, 304, 10],
    [288, 320, 36], [238, 338, 71], [210, 357, 28], [165, 369, 43],
    [350, 361, 53], [415, 333, 27], [400, 274, 19], [549, 288, 32],
    [608, 304, 64], [655, 304, 16], [575, 343, 50], [543, 343, 7],
    [623, 323, 34], [586, 373, 35], [271, 286, 27], [192, 270, 34]]) {
    board.rect(scene, x, y, w, 2.5, 1.25, "66FFF9DD");
  }

  // Two headlands taper into the lake above their softer reflections.
  layer(distant, [[0, 205], [52, 220], [102, 219, 152, 250, 216, 255],
    [251, 258], [252, 260], [0, 260]]);
  layer(distant, [[800, 182], [736, 217, 654, 247, 578, 248],
    [527, 252], [525, 254], [800, 254]]);
  for (const [x, y, h] of [[95, 238, 65], [118, 243, 32], [134, 247, 50], [152, 249, 37],
    [164, 252, 24], [181, 255, 30], [197, 256, 16], [216, 258, 12],
    [584, 252, 15], [600, 252, 22], [609, 251, 13], [632, 247, 27],
    [644, 244, 36], [663, 240, 25], [677, 238, 52], [702, 227, 69],
    [719, 221, 48], [734, 214, 64]]) fir(x, y, h, distant);
  layer(distant, [[0, 258], [255, 258], [85, 283], [0, 314]], { 18: .34 });
  layer(distant, [[800, 252], [520, 252], [602, 268], [670, 272], [800, 305]], { 18: .35 });
  gradient(244, 334, [
    ["45D66B79", "00C57989"], ["423D81A1", "003F9EB4"], ["50484994", "00484994"],
  ], [[0, 243], [800, 243], [800, 308], [688, 296], [623, 323], [568, 288],
    [488, 285], [385, 248], [300, 277], [244, 286], [161, 323], [115, 294], [0, 312]]);
  gradient(244, 480, [
    ["FFBD87", "E8978D", "977499", "534978"],
    ["83ECDB", "50CCCA", "209BAF", "205C81"],
    ["8374BD", "464C99", "263070", "151942"],
  ], [[0, 243], [800, 243], [800, 480], [0, 480]]);

  // The left and right shoulders overlap the distant pass.
  gradient(153, 246, [
    ["875886", "B87888"], ["2788A1", "59B3B1"], ["29265C", "4E4B91"],
  ], [[0, 151], [84, 186], [117, 179], [181, 207], [204, 205], [255, 225],
    [320, 233], [378, 244], [0, 244]]);
  gradient(170, 246, [
    ["915F91", "BD8092"], ["2F829F", "61B1B3"], ["272961", "534A92"],
  ], [[800, 143], [731, 170], [670, 167], [619, 193], [566, 201], [516, 223],
    [456, 224], [382, 244], [800, 244]]);

  const snow = ["FFF2CF", "FFFEEF", "CDC6FF"];
  const ice = ["FFD0B1", "BDE5EA", "8787CE"];
  const slope = ["EB9391", "8CCED2", "7364AF"];
  layer(ice, [[91, 151], [161, 85], [152, 114], [159, 150], [145, 121], [122, 152], [125, 132]]);
  layer(snow, [[91, 151], [161, 85], [227, 146], [200, 135], [208, 152],
    [174, 136], [159, 150], [145, 121], [122, 152], [125, 132]]);
  layer(slope, [[161, 85], [265, 179], [289, 170], [369, 230], [250, 203],
    [195, 153], [199, 169], [160, 142], [172, 138]]);
  layer(ice, [[622, 99], [677, 158], [641, 141], [650, 160], [622, 131], [596, 151], [615, 126]]);
  layer(snow, [[555, 158], [622, 99], [677, 158], [641, 141], [650, 160],
    [622, 131], [596, 151], [602, 132]]);
  layer(slope, [[622, 99], [604, 140], [605, 165], [556, 194], [540, 188],
    [492, 211], [513, 186], [544, 170]]);
  gradient(104, 245, [
    ["976599", "DA8F9B"], ["459ABF", "8DD5D4"], ["403A83", "7262AD"],
  ], [[0, 127], [48, 169], [82, 158], [161, 85], [265, 179], [289, 170],
    [358, 218], [388, 228], [441, 196], [470, 199], [510, 170], [528, 181],
    [622, 99], [700, 167], [737, 131], [800, 171], [800, 245], [0, 245]]);
  gradient(132, 242, [
    ["FFAB8C", "FFCF96"], ["9CDAD9", "D2F3D4"], ["65579F", "AC89CE"],
  ], [[0, 93], [94, 148], [148, 131], [182, 151], [221, 119], [294, 187],
    [327, 174], [376, 195], [452, 141], [486, 156], [537, 127], [596, 154],
    [652, 139], [721, 95], [800, 154], [800, 245], [0, 245]]);

  function cloud(x, y, scale) {
    const group = board.group("Cloud", x, y, scene, { 16: scale, 17: scale });
    const body = board.path(group, "FFF2C8", [
      [-82, 0], [-76, -9, -67, -14, -49, -14], [-41, -32, -21, -35, -10, -28],
      [5, -60, 48, -51, 53, -20], [70, -23, 86, -13, 91, 0],
    ]);
    const wisp = board.rect(group, -24, 8, 90, 3, 2, "FFF2C8");
    for (const part of [body, wisp]) {
      pose(part.color, 37, [rgb("FFF2C8"), rgb("FFFFEF"), rgb("7779C5")]);
    }
    pose(group, 18, [.78, .93, .35]);
    wave(group, 13, x, 11 * scale, 1, x);
  }
  cloud(33, 94, 1.1);
  cloud(216, 60, .55);
  cloud(567, 78, .61);
  cloud(755, 93, 1.12);
  const flock = board.group("Swallows", 0, 0, scene);
  pose(flock, 18, [1, 1, 0]);
  for (const [x, y, scale] of [[286, 90, .65], [309, 72, 1], [340, 60, .55]]) {
    const bird = board.path(flock, "55436A", [
      [-11, -4], [-6, -4, -3, -2, 0, 2], [2, -3, 6, -6, 11, -6],
    ], 2.7, { 13: x, 14: y, 16: scale, 17: scale });
    wave(bird.id, 14, y, 3, 2, x);
  }
  wave(flock, 13, 0, 16);

  const stars = board.group("Constellation", 0, 0, scene, { 18: 0 });
  pose(stars, 18, [0, 0, 1]);
  for (const [x, y, size] of [[54, 27, 9], [98, 39, 3], [102, 103, 5], [157, 29, 3],
    [197, 71, 8], [220, 20, 4], [241, 101, 4], [260, 73, 2], [295, 38, 8], [307, 113, 14],
    [331, 82, 3], [358, 62, 5], [365, 135, 6], [380, 31, 3], [396, 111, 3], [401, 57, 10],
    [455, 22, 3], [473, 81, 7], [488, 63, 12], [529, 44, 5], [544, 113, 8], [579, 24, 11],
    [601, 41, 3], [642, 68, 8], [666, 34, 4], [684, 110, 5], [714, 26, 5], [769, 53, 12]]) {
    if (size < 6) board.oval(stars, x, y, size, size, "EEF1FF");
    else wave(sparkle(stars, x, y, size, "FFF7C8").id, 18, .72, .28, 2, x);
  }

  const sun = board.group("Sun", 338, 152, scene);
  pose(sun, 13, sunX);
  pose(sun, 14, [152, 83, 91]);
  pose(sun, 18, [1, 1, 0]);
  pose(sun, 16, [1, .71, .65]);
  pose(sun, 17, [1, .71, .65]);
  const disc = board.oval(sun, 0, 0, 123, 123, "FFF6BD");
  pose(disc.color, 37, [rgb("FFF6BD"), rgb("FFDE73"), rgb("FFF6BD")]);
  board.oval(sun, 0, 0, 166, 166, "44FFF6BD");
  board.oval(sun, 0, 0, 221, 221, "26FFF6BD");
  const moon = board.group("Moon", sunX[2], 90, scene, { 18: 0 });
  pose(moon, 18, [0, 0, 1]);
  board.path(moon, "FFF0BA", [
    [-3, -45], [-57, -42, -60, 44, 1, 44], [22, 44, 39, 29, 44, 9],
    [10, 22, -20, -14, -3, -45],
  ]);
  board.oval(moon, 0, 0, 121, 121, "1FA2C7FF");
  board.oval(moon, 0, 0, 168, 168, "11A2C7FF");
  gradient(0, 239, [
    ["DE738D", "FF9A7A", "FFCC88", "FFECB1"],
    ["3199DF", "60CBEE", "9CE7EA", "F7F2CA"],
    ["131342", "2F2C74", "6950A0", "DD86B2"],
  ], [[0, 0], [800, 0], [800, 245], [0, 245]]);
}

function machine(board, tabs) {
  board.add(53, { 55: "Sky" });
  board.add(57, { 138: "Breeze" });
  board.add(61, { 149: modes.length });
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);

  // Any state can jump to the pose matching the current Sky.mode enum.
  board.add(57, { 138: "Time of day" });
  for (const index of modes.keys()) board.add(61, { 149: index });
  board.add(63);
  board.add(62);
  for (const index of modes.keys()) {
    board.add(65, { 151: index });
    board.add(482);
    board.add(474);
    board.add(447, { 586: 637, 588: [0, 0] });
    board.add(479);
    board.add(485, { 653: index });
  }
  board.add(64);
  for (const [index, target] of tabs.entries()) {
    // Click and semantic tap share one listener and a single write to Sky.mode.
    board.add(654, { 138: modes[index], 224: target });
    board.add(658, { 965: 6 });
    board.add(669, { 965: 16 });
    board.add(670);
    board.add(474, { 637: index });
    board.add(447, { 586: 637, 587: 1, 588: [0, 0] });
    board.add(487);
  }
}

export function skyBytes() {
  const board = new Board("Alpine Lake", 800, 480, { 583: 0 });
  const poses = modes.map(() => []), breeze = [];
  function pose(id, property, values) {
    for (const [i, tracks] of poses.entries()) tracks.push([id, property, [[0, values[i]]]]);
  }
  function wave(id, property, center, amplitude, cycles = 1, phase = 0) {
    const frames = Array.from({ length: cycles * 8 + 1 }, (_, i) => [
      i * duration / (cycles * 8),
      center + amplitude * Math.sin(i * Math.PI / 4 + phase),
    ]);
    breeze.push([id, property, frames]);
  }
  const tabs = controls(board, pose);
  lake(board, pose, wave);
  for (const [i, tracks] of poses.entries()) board.clip(modes[i], 60, tracks, 0);
  board.clip("Breeze", duration, breeze);
  machine(board, tabs);

  // Add file-level definitions last so Board.add keeps returning artboard-local IDs.
  board.records.splice(1, 0,
    [438, { 572: "Time of day" }],
    ...modes.map(key => [445, { 578: key }]),
    [435, { 557: "Sky" }],
    [439, { 557: "mode", 574: 0 }],
    [437, { 4: "Default", 566: 0 }],
    [432, { 554: 0, 560: 0 }],
  );
  return board.bytes();
}
