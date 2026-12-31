import { Board, rgb } from "./format.mjs";

const sky = "222642", frame = "342A43", teal = "245D63", cream = "FFF1CB";
const coral = "EA725E", orange = "FEB571", rose = "FBA7B2", mint = "58CCAA";
const windows = [177, 299, 421, 543];

function flower(b, x, y, color, r) {
  b.oval(0, x, y, r, r, "874951");
  for (const [u, v] of [[0, -1], [1, 0], [0, 1], [-1, 0]]) {
    b.oval(0, x + u * r, y + v * r, 1.65 * r, 1.65 * r, color);
  }
}

function planter(b, x, y, index) {
  const color = [coral, cream, rose, orange][index];
  const height = [28, 45, 36, 53][index];
  for (const side of [-1, 1]) {
    b.oval(0, x + 10 * side, y - 32, 14, 32, side < 0 ? "32766E" : "319886", { 15: .8 * side });
    b.oval(0, x + 24 * side, y - 23, 15, 35, side < 0 ? mint : "246663", { 15: 1.12 * side });
  }
  if (index === 0 || index === 3) {
    flower(b, x + 23, y - 49, index ? cream : orange, 5);
    b.rect(0, x + 23, y - 36, 3, 23, 1, teal);
  }
  flower(b, x, y - 28 - height, color, index === 2 ? 11 : 9);
  b.rect(0, x, y - 32 - height / 2, 4, height + 5, 2, teal);
  b.rect(0, x - 11, y - 4, 6, 13, 3, "60FFCE83");
  b.rect(0, x, y - 10, 58, 7, 3, "E6965E");
  b.rect(0, x, y - 5, 48, 19, 4, "B76155");
}

function storefront(b) {
  const rect = (x, y, w, h, r, paint) => b.rect(0, x, y, w, h, r, paint);
  for (const [i, x] of windows.entries()) {
    rect(x - 10, 321, 65, 2, 1, "FFE1AC");
    rect(x, 324, 117, 9, 2, "FEBC78");
    rect(x, 334, 112, 16, 2, "733C4B");
    planter(b, x + (i % 2 ? 5 : -6), 321, i);
    for (const dx of [-36, -25]) {
      b.rect(0, x + dx, 238, dx === -36 ? 8 : 3, 26, 1, "4CFFF2BD", { 15: .48 });
    }
    rect(x, 215, 105, 4, 0, frame);
    rect(x + 20, 201, 4, 24, 0, frame);
    rect(x - 18, 201, 4, 24, 0, frame);
  }
  for (let i = 0; i < 12; i++) {
    const x = 118 + 44 * i;
    b.oval(0, x, 172, 44, 31, i % 2 ? cream : coral);
    b.oval(0, x, 176, 44, 31, i % 2 ? "E8AD7C" : "B54451");
    rect(x, 154, 44, 39, 0, i % 2 ? cream : coral);
  }
  rect(360, 139, 524, 5, 0, "60252840");
  rect(360, 134, 544, 8, 3, "9D5054");
  const lamp = b.oval(0, 360, 100, 21, 21, "FFBE74");
  for (const [u, v] of [[0, 1], [0, -1], [1, 0], [-1, 0]]) {
    b.oval(0, 360 + 13 * u, 100 + 13 * v, 20, 20, cream);
  }
  b.oval(0, 360, 100, 58, 58, teal);
  b.oval(0, 360, 100, 65, 65, "E99860");
  for (const sign of [-1, 1]) {
    for (let i = 0; i < 5; i++) {
      const x = 360 + (74 + 31 * i) * sign;
      b.oval(0, x, 101, 9, 9, cream);
      b.oval(0, x, 101, 17, 17, "4BFDA960");
    }
  }
  rect(360, 100, 514, 50, 18, "1E555F");
  rect(360, 104, 526, 62, 21, "CE805A");
  return lamp.color;
}

function street(b) {
  const rect = (x, y, w, h, r, paint) => b.rect(0, x, y, w, h, r, paint);
  for (const x of windows) {
    rect(x, 253, 108, 151, 3, [0, -75, 0, 75, "284460", "487D82"]);
    rect(x, 346, 106, 3, 1, "5E475A");
  }
  for (const x of [111, 609]) {
    rect(x, 257, 4, 113, 2, "945F59");
    rect(x, 257, 14, 133, 3, "6D444D");
  }
  rect(360, 352, 516, 10, 0, "3C7980");
  rect(360, 249, 508, 217, 2, frame);
  rect(360, 359, 548, 9, 3, "9F6557");
  rect(360, 365, 572, 6, 3, "CF8767");
  for (const x of [133, 262, 318, 409, 491, 570]) {
    rect(x, 396 + x % 17, 53, 3, 2, "885966");
    rect(x - 14, 405 + x % 13, 31, 3, 2, "58607A");
  }
  rect(360, 380, 721, 5, 1, "313956");
  rect(360, 405, 722, 82, 0, [0, -41, 0, 41, "333653", sky]);
  for (const side of [-1, 1]) {
    const x = 360 + 315 * side;
    for (let i = 0; i < 5; i++) {
      for (const dx of [-19, 19]) {
        rect(x + dx, 176 + i * 38, 14, 22, 2, (i + dx + 20 + side) % 3 ? "545681" : orange);
      }
    }
    rect(x, 243, 117, 242, 0, [0, -121, 0, 121, "393B60", sky]);
    rect(x, 127, 58, 28, 5, "36375B");
    rect(x + 7, 98, 3, 37, 1, frame);
  }
  b.oval(0, 608, 36, 40, 40, sky);
  b.oval(0, 598, 43, 45, 45, cream);
  for (let i = 0; i < 30; i++) {
    const x = 15 + i * 23 + (i * i * 7) % 13, y = 9 + (i * i * 9 + 47 * i) % 59;
    if (x > 565 && x < 635) continue;
    const size = 1 + i % 3;
    b.oval(0, x, y, size, size, cream);
    if (i % 7 === 2) {
      rect(x, y, 10, 1, 0, cream);
      rect(x, y, 1, 10, 0, cream);
    }
  }
  rect(360, 210, 722, 424, 0, sky);
}

export function floristBytes() {
  const b = new Board("深夜花店", 720, 420, { 196: true });
  const lamp = storefront(b);
  const group = b.group("橱窗", 0, 0);
  const pane = b.add(3, { 4: "窗光", 5: group });
  const solo = b.add(147, { 5: pane });
  const ids = windows.map((x, i) =>
    b.add(7, { 4: "橱窗 " + (i + 1), 5: solo, 13: x, 14: 249, 20: 104, 21: 145 }));
  b.records[solo + 1][1][296] = ids[0];
  const glow = b.paint(pane, "FFCC7D");
  street(b);

  b.clip("换窗", 360, []);
  b.add(25, { 51: solo });
  b.add(26, { 53: 296 });
  for (const [i, index] of [0, 2, 1, 3].entries()) b.add(50, { 67: i * 90, 122: ids[index] });
  for (const [name, glass, sign] of [["等待", "FFD794", "FFA952"], ["触及", "87F5CB", "42BE95"]]) {
    b.clip(name, 60, [[glow, 37, [[0, rgb(glass)]]], [lamp, 37, [[0, rgb(sign)]]]]);
  }
  b.add(53, { 55: "花店" });
  b.add(59, { 138: "触及" });
  b.add(57, { 138: "窗光" });
  b.add(63);
  b.add(62);
  b.add(65, { 151: 3 });
  b.add(71, { 155: 0 });
  b.add(65, { 151: 4, 158: 160 });
  b.add(71, { 155: 0, 156: 1 });
  b.add(64);
  b.add(61, { 149: 2 });
  b.add(61, { 149: 1 });
  b.add(57, { 138: "橱窗" });
  b.add(61, { 149: 0 });
  b.add(63);
  b.add(65, { 151: 0 });
  b.add(62);
  b.add(64);
  for (const [event, value] of [[1, 0], [0, 1]]) {
    b.add(114, { 224: group, 225: event });
    b.add(117, { 227: 0, 228: value });
  }
  return b.bytes();
}
