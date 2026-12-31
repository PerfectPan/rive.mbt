import { Board, stored, write } from "./format.mjs";

const pair = [[245, 180, 1.12], [596, 161, .92]];

function bell(board, x, y, scale) {
  const path = (points, paint, stroke = 0) => board.path(0, paint,
    points.map(point => point.map((v, i) => v * scale + (i % 2 ? y : x))), stroke * scale);
  const spot = (u, v, w, h, color) =>
    board.oval(0, x + u * scale, y + v * scale, w * scale, h * scale, color);

  for (const u of [-36, 36]) {
    spot(u, 4, 5.1, 6.2, "FAFFFFFF");
    spot(u - 2, 7, 12, 17, "12395A");
    spot(u, 19, 17, 7, "63FFC8C6");
  }
  path([[-7, 14], [-4, 21, 4, 21, 7, 14]], "25476B", 2.9);
  path([[-67, -24], [-54, -57, -21, -69, 4, -62]], "B6FFFFFF", 5);
  path([[17, -59], [22, -58, 26, -56, 30, -53]], "9AFFFFFF", 4);
  for (const [u, v, size] of [
    [-48, -17, 8], [-35, -31, 5], [-22, -38, 8], [51, -18, 8], [56, -5, 5],
    [43, -12, 4], [25, -34, 6], [13, -40, 4], [-57, -4, 4],
  ]) spot(u, v, size, size, "85DEFFFF");
  path([
    [-85, 24], [-71, 45, -56, 44, -43, 31], [-29, 48, -13, 47, 0, 32],
    [13, 47, 30, 48, 43, 31], [56, 44, 73, 44, 85, 24],
  ], "92C7FDF5", 3);
  const rim = [[-87, 20], [-87, -32, -52, -76, 0, -76], [53, -76, 87, -32, 87, 20]];
  path(rim, "9CC7FBFF", 2);
  path([
    ...rim, [84, 39, 60, 50, 43, 31], [29, 47, 15, 47, 0, 32],
    [-13, 47, -29, 47, -43, 31], [-62, 48, -85, 41, -87, 20],
  ], [-32 * scale, y - 71 * scale, -32 * scale, y + 45 * scale, "B69AF3FF", "4773E9EF", "7B55ADD2"]);
}

function tentacles(board, x, y, scale) {
  for (let i = -3; i <= 3; i++) {
    const long = i % 2 === 0;
    const u = x + i * scale * 17, v = y + 28 * scale;
    const length = ((long ? 130 : 85) - Math.abs(i) * 7) * scale;
    const bend = scale * (long ? 16 : -16);
    const points = [
      [u, v],
      [u + bend, v + .37 * length, u - bend * 1.8, v + .52 * length, u - 3, v + .71 * length],
      [u + bend, v + .81 * length, u + bend, v + .95 * length, u - 3, v + length],
    ];
    board.path(0, long ? "B8A6FBEE" : "83A1F6EC", points, (long ? 4 : 3) * scale);
    if (long) board.path(0, "306FDAD3", points, 13 * scale);
    board.oval(0, u - 3, v + length, 6 * scale, 6 * scale, "8DA5F6EC");
  }
  board.oval(0, x, y + 9 * scale, 129 * scale, 58 * scale, "4269BBE3");
  board.oval(0, x, y - 7 * scale, 134 * scale, 117 * scale, "8A2987AA");
  board.oval(0, x, y - 12 * scale, 175 * scale, 165 * scale, "125CDAC6");
  board.oval(0, x, y - 10 * scale, 191 * scale, 185 * scale, "0E72FFF3");
}

function bubbles(board) {
  for (const [x, y, r] of [
    [334, 117, 7], [278, 84, 4], [719, 128, 5], [493, 219, 7], [61, 115, 4],
    [566, 303, 5], [450, 70, 5], [136, 255, 4], [396, 315, 5],
  ]) {
    board.path(0, "AAAEFFF1", [
      [x - r, y], [x - r * .22, y - r * .18], [x, y - r * 1.42], [x + r * .22, y - r * .18],
      [x + r, y], [x + r * .22, y + r * .18], [x, y + r * 1.42], [x - r * .22, y + r * .18],
    ]);
  }
  for (const [x, y, r] of [
    [170, 80, 10], [152, 53, 6], [193, 46, 3], [340, 232, 8], [367, 187, 6], [352, 164, 3],
    [483, 116, 6], [498, 90, 3], [714, 247, 13], [744, 226, 7], [716, 206, 4], [90, 198, 7],
    [121, 131, 3], [574, 72, 9], [557, 46, 5], [591, 37, 3], [438, 277, 5],
  ]) {
    board.oval(0, x - r * .28, y - r * .37, r * .8, r * .53, "AAFFFFFF");
    board.oval(0, x, y, 1.67 * r, 1.67 * r, "BA17557B");
    board.oval(0, x, y, 2 * r, 2 * r, "7698FFFF");
  }
}

function seabed(board) {
  function leaf(x, y, length, lean, color) {
    board.path(0, color, [
      [x, y],
      [x + lean, y - length * .3, x - lean, y - length * .6, x + lean * .4, y - length],
      [x - 36, y - length * .84, x - 22, y - length * .3, x, y],
    ]);
  }
  for (const [x, y, height] of [
    [32, 397, 157], [87, 461, 149], [797, 411, 131], [757, 458, 101], [649, 467, 93], [188, 480, 114],
  ]) {
    leaf(x + 14, y, height * .9, 18, "236288");
    leaf(x, y, height, -20, "1C83A0");
    leaf(x + 28, y, height * .7, 26, "31A7AE");
  }
  for (const [x, y, w, h, color] of [
    [47, 433, 283, 105, "0C2B50"], [163, 443, 210, 83, "103655"], [795, 430, 343, 101, "0B2C51"],
    [567, 454, 301, 86, "113C61"], [304, 472, 336, 133, "0D2D54"],
  ]) board.oval(0, x, y, w, h, color);
  for (const [x, y, scale] of [[392, 347, 1.2], [43, 84, .88], [761, 170, 1]]) {
    for (const [dx, dy, factor] of [[2, 4, 1], [35, -5, .8], [19, -16, .58], [55, 8, .7], [47, -20, .4]]) {
      const u = x + dx * scale, v = y + dy * scale, s = factor * scale;
      board.path(0, "7654C3C4", [
        [u + 12 * s, v], [u + s, v - 8 * s, u - 4 * s, v - 4 * s, u - 10 * s, v],
        [u - 16 * s, v - 5 * s], [u - 16 * s, v + 5 * s], [u - 10 * s, v],
        [u - 4 * s, v + 4 * s, u + s, v + 8 * s, u + 12 * s, v],
      ]);
    }
  }
  board.path(0, "33218EB1", [
    [0, 330], [121, 411, 265, 343, 414, 375], [613, 408, 748, 292, 840, 336], [840, 432], [0, 432],
  ]);
  for (const [x, w, h] of [[257, 85, 154], [610, 116, 207], [405, 37, 264], [94, 28, 208], [792, 49, 172]]) {
    board.path(0, [x, 0, x, h, "207CF6F7", "007CF6F7"], [[x, 0], [x + w, 0], [x + w - 151, h], [x - 182, h]]);
  }
  for (let i = 0; i < 7; i++) {
    const x = i * 153 - 46;
    board.path(0, "387DF8EC", [[x, 12], [x + 38, 30, x + 101, 27, x + 147, 10]], 3);
  }
  board.rect(0, 420, 216, 842, 434, 0, [0, -216, 0, 216, "1DAAFFF9", "26062951", "EF082745"]);
  board.rect(0, 420, 216, 842, 434, 0, [0, -216, 0, 216, "14859B", "125D8A", "0A2445"]);
  board.rect(0, 420, 216, 842, 434, 0, "092A4A");
}

export function tideBytes() {
  const board = new Board("双生水母", 840, 432, { 196: false, 583: 0 });
  bubbles(board);
  for (const point of pair) bell(board, ...point);
  const solo = board.add(147, { 5: 0 });
  const lights = pair.map(([x, y, r]) => board.oval(solo, x, y - 9 * r, 116 * r, 97 * r, "FC8F89"));
  board.records[solo + 1][1][296] = lights[0].id;
  for (const point of pair) tentacles(board, ...point);
  seabed(board);
  board.clip("Idle", 60, [], 0);
  board.add(53, { 55: "View" });
  board.add(57, { 138: "Idle" });
  board.add(63);
  board.add(65, { 151: 3 });
  board.add(62);
  board.add(64);
  board.add(61, { 149: 0 });

  // Why: binding directives follow their targets but consume no component ID.
  // Insert them back to front so each earlier raw index remains valid.
  for (const light of lights.reverse()) {
    board.records.splice(light.color + 2, 0, [447, { 586: 37, 588: [0, 1] }]);
  }
  board.records.splice(solo + 2, 0, [447, { 586: 296, 588: [0, 0] }]);
  board.records.splice(1, 0,
    [435, { 557: "Properties" }], [431, { 557: "水母" }], [440, { 557: "荧光" }],
    [437, { 4: "浅海", 566: 0 }], [426, { 554: 1, 555: 0xffff818b }], [442, { 554: 0, 575: 0 }]);
  return write(board.records, key => key === 555 ? "color" : stored(key));
}
