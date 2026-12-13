// An original v7 board. The browser only drives an ordinary numeric input.
// Knob angle, display color and progress are authored on the three pose clips.
import { Board, rgb } from "./format.mjs";
const radio = new Board("Airwaves", 960, 600);
const dark = "142940", cream = "FFF1C8", red = "F55330", steel = "436175";
const rect = radio.rect.bind(radio), circle = (x, y, d, c, g = 0) => radio.oval(g, x, y, d, d, c);
const line = (color, w, ...points) => radio.path(0, color, points, w);
const pulse = [], low = [], middle = [], high = [];
function keyed(target, prop, a, b, c) {
  for (const [list, value] of [[low, a], [middle, b], [high, c]]) {
    list.push([target, prop, [[0, value]]]);
  }
}
function wave(target, prop, center, amount, cycles, phase = 0) {
  const points = Array.from({ length: cycles * 8 + 1 }, (_, i) => [
    Math.round(i * 360 / (cycles * 8)),
    center + amount * Math.sin(i * Math.PI / 4 + phase),
  ]);
  pulse.push([target, prop, points]);
}
function metal(x, y, w, h, r) {
  rect(0, x, y, w, h, r, [0, -h / 2, 0, h / 2, "FFFFEF", "FCE9BC", "D8AC81"]);
}
function knob(x, y, r) {
  const g = radio.group("Tuner", x, y);
  rect(g, 0, -r * .64, 5, r * .43, 2, dark);
  circle(x, y, 2 * r, [-r * .2, -r, r * .2, r, "FFFBDE", "E0B688", "FFF2BD"]);
  circle(x, y, 2 * r + 6, cream);
  circle(x, y + 4, 2 * r + 10, "111F35");
  circle(x, y + 8, 2 * r + 14, "55102539");
  return g;
}

// Antenna waves and sparkles.
for (let i = 0; i < 3; i++) {
  const d = 24 + i * 15;
  const w = line("FFF4CB", 6, [728 + d * .8, 73 - d * .55], [
    729 + d * 1.12,
    73 - d * .12,
    729 + d * 1.05,
    73 + d * .3,
    729 + d * .77,
    73 + d * .62,
  ]);
  wave(w.id, 18, .58, .4, 4, -i * .82);
}
for (
  const [x, y, scale] of [[138, 221, 1], [828, 177, .68], [843, 408, .89], [201, 91, .72], [
    95,
    377,
    .51,
  ]]
) {
  const k = radio.shape(0, x, y, cream, 52, { 20: scale * 27, 21: scale * 44, 125: 4, 127: .26 });
  wave(k.id, 18, .68, .31, 3, x * .015);
}

// The dial hand is visible above the three calibrated frequency marks.
const hand = radio.group("Frequency", 613, 282);
rect(hand, 0, 7, 5, 68, 2, red);
radio.path(hand, red, [[-8, -26], [0, -14], [8, -26]]);
keyed(hand, 13, 501, 613, 725);
for (let i = 0; i <= 32; i++) {
  const l = i % 8 === 0 ? 18 : i % 4 === 0 ? 12 : 7;
  rect(0, 501 + 7 * i, 260 + l * .5, i % 4 === 0 ? 2.4 : 1.5, l, 1, dark);
}
const tuning = radio.trim(line(red, 4, [501, 301], [725, 301]), 0, .5);
keyed(tuning, 115, 0, .5, 1);
line("B3A27B", 4, [501, 301], [725, 301]);
for (let i = 0; i < 9; i++) circle(501 + 28 * i, 312, 3.4, steel);
const screen = rect(0, 613, 286, 268, 76, 12, cream);
keyed(screen.color, 37, rgb("9AEFD2"), rgb("FFDF9E"), rgb("FFA97F"));
rect(0, 613, 287, 282, 91, 16, dark);
rect(0, 613, 290, 286, 94, 17, "77A5D7CD");

const dial = knob(690, 408, 50);
keyed(dial, 15, -2.29, 0, 2.29);
for (let i = -6; i <= 6; i++) {
  const theta = i * Math.PI / 8;
  rect(0, 690 + 69 * Math.sin(theta), 408 - 69 * Math.cos(theta), 3, i % 2 ? 6 : 10, 1, cream, {
    15: theta,
  });
}
const gain = knob(529, 416, 35);
wave(gain, 15, -.58, .11, 3);
const led = circle(529, 354, 9, "FF7756");
keyed(led.color, 37, rgb("57FFCE"), rgb("FFDE7A"), rgb("FF7359"));
circle(529, 354, 16, dark);
rect(0, 529, 361, 82, 3, 1, "20FFFFFF");

// Concentric loudspeaker with a moving diaphragm and a slatted grille.
for (let i = -5; i <= 5; i++) {
  const dy = 18 * i;
  const length = Math.sqrt(104 * 104 - dy * dy) * 2;
  rect(0, 329, 351 + dy, length, 5, 3, "627F83");
  rect(0, 329, 353 + dy, length + 1, 7, 3, "1E4857");
}
const cone = radio.group("Speaker", 329, 352);
circle(0, 0, 78, [-15, -48, 18, 44, "628C96", "23485B", dark], cone);
circle(0, 0, 105, "0D223A", cone);
circle(0, 0, 167, [-20, -66, 60, 80, "396171", "0C203A"], cone);
wave(cone, 16, 1, .094, 12);
wave(cone, 17, 1, .094, 12);
circle(329, 352, 211, "12283D");
circle(329, 352, 221, [-30, -110, 50, 105, "F6D9A9", "B8926A", "FFF6CB"]);
circle(329, 352, 232, "132D40");
circle(329, 358, 236, "304561");
for (const [x, y] of [[215, 239], [757, 239], [215, 472], [757, 472]]) {
  rect(0, x, y, 5, 1.6, .8, "B99E79", { 15: -.9 });
  circle(x, y, 8, "E3CA9B");
}
rect(0, 486, 355, 578, 268, 31, [0, -138, 0, 143, "34747A", "235768", "1E425C"]);
rect(0, 486, 355, 591, 281, 39, [0, -130, 0, 130, "FFF5D4", "C79568", "FFD899"]);
rect(0, 486, 355, 602, 293, 45, "142B42");
rect(0, 486, 355, 622, 306, 51, [0, -153, 0, 140, "FFAB54", "F67F39", "ED6230"]);
rect(0, 486, 356, 630, 314, 53, "FFBB65");
rect(0, 486, 368, 630, 316, 54, "B84232");
for (const x of [269, 705]) rect(0, x, 525, 94, 32, 12, dark);
for (let i = 0; i < 4; i++) metal(334 + i * 38, 198, 30, 29, 6);
rect(0, 493, 192, 410, 15, 4, "A94D30");
rect(0, 478, 151, 366, 87, 33, "FFC87E");
rect(0, 478, 154, 380, 116, 38, dark);
rect(0, 478, 155, 386, 126, 41, "3B6872");
rect(0, 478, 151, 343, 78, 26, "FBC06D");
rect(0, 695, 194, 59, 35, 8, dark);
rect(0, 721, 196, 41, 25, 5, dark);
circle(729, 73, 15, dark);
circle(727, 71, 7, cream);
line("FFF2C9", 4, [706, 181], [729, 73]);
line("24384E", 8, [706, 181], [729, 73]);
radio.oval(0, 490, 540, 717, 28, "4092382B");
radio.oval(0, 496, 545, 794, 41, "26C66036");
rect(0, 480, 550, 960, 130, 0, [0, -60, 0, 75, "F09556", "FFBD7E"]);
circle(482, 514, 930, "46FFF2AC");
circle(482, 514, 1110, "30FFF2AC");
rect(0, 480, 300, 960, 600, 0, [0, -300, 0, 300, "FBBB69", "FF9A6B", "FF806B"]);

radio.clip("On air", 360, pulse);
radio.clip("88 MHz", 60, low, 0);
radio.clip("98 MHz", 60, middle, 0);
radio.clip("108 MHz", 60, high, 0);
radio.add(53, { 55: "Receiver" });
radio.add(56, { 138: "MHz", 140: 98 });
radio.add(57, { 138: "Audio" });
radio.add(61, { 149: 0 });
radio.add(62);
radio.add(63);
radio.add(65, { 151: 0 });
radio.add(64);
radio.add(57, { 138: "Tuning" });
radio.add(76, { 167: 0 });
for (let i = 0; i < 3; i++) radio.add(75, { 165: i + 1, 166: 88 + i * 10 });
radio.add(62);
radio.add(63);
radio.add(65, { 151: 0 });
radio.add(64);
radio.save("radio");
