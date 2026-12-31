import { Board } from "./format.mjs";

const sun = "FFEAAD", ink = "112A49", cloud = "FFF6D7", gold = "EBB854", red = "E1583C";
const pine = "134946", sea = "276B95", foam = "B1EADB";
const cards = [
  ["日出", "FFA271"], ["帆影", "77CECE"], ["沙丘", "FFE4AA"],
  ["雨林", "288778"], ["山巅", "88BAD3"], ["星河", "183163"],
];
const units = {
  613: 1, 614: 1, 615: 1, 616: 1, 617: 1, 618: 1, 619: 1, 620: 1, 625: 1, 626: 1,
};

function postcard(board, cell, index) {
  const path = (color, points, stroke = 0) => board.path(cell, color, points, stroke);
  const rect = (color, x, y, w, h) => path(color, [[x, y], [x + w, y], [x + w, y + h], [x, y + h]]);
  function disk(color, x, y, rx, ry = rx) {
    const dx = .55228475 * rx, dy = .55228475 * ry;
    path(color, [
      [x - rx, y], [x - rx, y - dy, x - dx, y - ry, x, y - ry],
      [x + dx, y - ry, x + rx, y - dy, x + rx, y],
      [x + rx, y + dy, x + dx, y + ry, x, y + ry], [x - dx, y + ry, x - rx, y + dy, x - rx, y],
    ]);
  }
  function wave(color, y, rise) {
    path(color, [
      [-19, 220], [-19, y], [36, y - 22 * rise, 99, y + 23 * rise, 151, y],
      [222, y - 26 * rise, 242, y + 25 * rise, 277, y], [285, 220],
    ]);
  }
  const bird = (x, y, r, color = ink) => path(color, [[x - r, y - .4 * r], [x, y], [x + r, y - .4 * r]], 2);
  switch (index) {
    case 0:
      bird(44, 52, 9);
      bird(66, 42, 6);
      bird(198, 81, 8);
      for (const [x, y, w] of [[88, 162, 38], [113, 170, 47], [53, 186, 51], [135, 198, 41]]) {
        rect(gold, x, y, w, 3);
      }
      wave(pine, 191, .55);
      wave("11685E", 163, .4);
      path("764963", [[-50, 170], [-2, 80], [60, 118], [95, 162], [142, 170]]);
      path("B04D47", [[-10, 170], [67, 129], [89, 144], [158, 96], [173, 115], [242, 30], [260, 196]]);
      disk(sun, 125, 107, 76);
      break;
    case 1:
      path(cloud, [[108, 67], [106, 128], [49, 128]]);
      path(red, [[116, 28], [118, 126], [178, 121]]);
      path(ink, [[42, 135], [191, 128], [153, 153], [64, 153]]);
      rect(ink, 110, 26, 4, 110);
      bird(43, 78, 9);
      for (let i = 0; i < 3; i++) {
        rect(foam, 100 - 11 * i, 166 + 9 * i, 47 + 20 * i, 2.6);
        rect("55A0BD", 20, 150 + 9 * i, 17, 3);
      }
      wave("114A71", 184, .63);
      wave(sea, 145, .45);
      disk(cloud, 207, 43, 50, 11);
      disk(cloud, 200, 31, 21, 13);
      disk(sun, 68, 40, 23);
      break;
    case 2:
      for (const [x, y, k] of [[127, 144, 1], [145, 145, .75], [111, 144, .64]]) {
        disk(ink, x, y - 4 * k, 6 * k, 3.8 * k);
        rect(ink, x - 4 * k, y - 2 * k, 2 * k, 7 * k);
        rect(ink, x + 2 * k, y, 2 * k, 6 * k);
      }
      path("CF593B", [[-22, 225], [-15, 196], [68, 136, 213, 123, 260, 104], [259, 222]]);
      path("F48B49", [[-5, 145], [78, 93, 167, 99, 246, 132], [256, 225], [-10, 225]]);
      path(gold, [[-16, 136], [58, 102], [97, 87], [147, 126], [219, 92], [256, 106], [260, 188], [-8, 187]]);
      disk(red, 141, 76, 43);
      break;
    case 3:
      for (const [x, y, h, color] of [
        [34, 226, 99, pine], [102, 221, 63, ink], [184, 225, 91, pine],
        [262, 211, 100, "218353"], [-9, 210, 104, "11685E"], [183, 225, 140, "11685E"],
      ]) {
        path(color, [[x, y], [x - 44, y - h * .48, x - 53, y - h * .69, x - 39, y - h],
          [x - 13, y - h * .88, x + 12, y - h * .25, x, y]]);
        path("4DC3B7CA", [[x, y], [x - 25, y - h * .6, x - 26, y - h * .66, x - 39, y - h]], 2);
      }
      bird(80, 76, 23, pine);
      bird(56, 97, 14, pine);
      bird(103, 45, 11, pine);
      disk("80D9D8", -26, 23, 110, 40);
      disk("C6EFC4", 111, 92, 65);
      for (let i = 0; i < 5; i++) disk(pine, i * 60 + 10, -24, 65, 54 + Math.cos(i * 3) * 18);
      break;
    case 4:
      for (const [x, y, h] of [
        [-12, 185, 113], [23, 208, 95], [75, 197, 62], [166, 196, 70], [215, 200, 121], [248, 196, 85],
      ]) path(pine, [[x - h * .26, 225], [x, y - h * .73], [x + h * .3, 225]]);
      path("386883", [[-20, 170], [46, 76], [93, 133], [180, 88], [276, 144], [270, 235], [-50, 226]]);
      path(cloud, [[44, 115], [113, 21], [176, 112], [136, 86], [118, 103], [93, 69], [80, 97]]);
      path("537A9A", [[-20, 202], [113, 21], [256, 205]]);
      disk(sun, 185, 46, 21);
      break;
    case 5:
      for (const [x, y, r] of [
        [40, 54, 8], [146, 70, 5], [181, 115, 6], [141, 92, 4], [206, 30, 7], [98, 38, 3], [24, 151, 4],
        [212, 173, 6], [158, 18, 3],
      ]) {
        path(sun, [[x - r, y], [x - .2 * r, y - .2 * r], [x, y - r * 1.6], [x + .2 * r, y - .2 * r],
          [x + r, y], [x + .2 * r, y + .2 * r], [x, y + r * 1.6], [x - .2 * r, y + .2 * r]]);
      }
      path(foam, [[18, 151], [12, 202, 98, 170, 145, 141], [200, 110, 254, 55, 225, 59]], 3);
      disk("DA6E65", 109, 123, 55);
      path(gold, [[18, 151], [15, 173, 106, 144, 143, 122], [220, 74, 245, 43, 225, 59]], 4);
      disk(sun, 166, 47, 13);
      disk("203E6D", -16, 220, 135, 84);
  }
}

export function atlasBytes() {
  const b = new Board("旅行图鉴", 720, 420);
  const grid = b.add(409, { 4: "图集", 5: 0, 7: 720, 8: 420, 196: true });
  for (let i = 0; i < 3; i++) b.add(1058, { 5: grid, 1062: 1, 1063: 240 });
  for (let i = 0; i < 2; i++) b.add(1058, { 5: grid, 1061: 1, 1062: 1, 1063: 210 });
  // Why: each cell owns a contiguous group of drawables. Artwork extends
  // across the cell edges to make any missing or misplaced clip visible.
  for (const [i, [name, paint]] of cards.entries()) {
    const cell = b.add(409, { 4: name, 5: grid, 196: true });
    b.records[cell + 1][1][494] = b.add(420, { 5: cell, ...units, 655: 1, 656: 1 });
    b.paint(cell, paint);
    postcard(b, cell, i);
  }
  b.records[grid + 1][1][494] = b.add(420, { 5: grid, ...units, 1059: 1 });
  b.paint(0, "0D3351");
  return b.bytes();
}
