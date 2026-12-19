import { Board } from "./format.mjs";

export function pulseBytes() {
  const board = new Board("Pulse", 800, 460, { 583: 0 });
  const coral = "FF755F", mint = "66F4BF", ice = "B3E6F7";
  function ring(parent, radius, width, paint) {
    const id = board.add(3, { 5: parent });
    board.add(4, { 5: id, 20: radius * 2, 21: radius * 2 });
    return { color: board.paint(id, paint, width) };
  }

  const scale = board.group("Scale", 340, 200);
  board.path(scale, "FFF8DA", [[24, 32], [41, 32], [49, 18], [60, 45],
    [70, 11], [80, 32], [96, 32]], 4);
  const target = board.add(3, { 5: scale, 13: 60, 14: 30 });
  // In the Web SDK, putting the rectangle first can leave stale semantic
  // bounds even when the shape and its hit region have both scaled down.
  board.add(668, { 5: target, 982: 1, 983: "Pulse" });
  board.add(7, { 5: target, 20: 120, 21: 60, 31: 12 });
  board.paint(target, [0, -30, 0, 30, "FF9475", "FF574D"]);
  board.rect(scale, 60, 30, 134, 74, 19, "35FF6756");
  board.rect(scale, 60, 30, 153, 93, 28, "16FF6756");

  // Keep the reticle visible at zero area. None of the guide marks are targets.
  const reticle = board.group("Reticle", 400, 230);
  const solo = board.add(147, { 5: reticle });
  const idle = board.group("none", 0, 0, solo);
  board.records[solo + 1][1][296] = idle;
  const pressed = board.group("pulse", 0, 0, solo);
  for (const [parent, color] of [[idle, coral], [pressed, mint]]) {
    for (let i = 0; i < 4; i++) board.trim(ring(parent, 99, 4, color), i / 4 + .082, i / 4 + .168);
  }
  board.path(pressed, mint, [[-14, -69], [-4, -59], [14, -77]], 5);
  board.path(idle, coral, [[-7, -73], [7, -73], [0, -63]]);
  board.oval(pressed, 0, 0, 198, 198, "1766F4BF");
  ring(reticle, 99, 1.5, "5263ACCD");
  ring(reticle, 85, 1, "4563ACCD");
  for (let i = 0; i < 4; i++) {
    const axis = board.group("Crosshair", 0, 0, reticle, { 15: i * Math.PI / 2 });
    board.rect(axis, 0, 114, 2, 16, 1, ice);
    board.rect(axis, 0, 28, 1.5, 38, 1, "8763ACCD");
  }
  const bezel = board.group("Dial", 400, 230);
  const needle = board.group("Sweep", 0, 0, bezel);
  board.oval(needle, 0, -182, 13, 13, "FFF6DA");
  board.oval(needle, 0, -182, 26, 26, "34FFEFCE");
  board.trim(ring(needle, 182, 4, ice), .83, 1);
  board.trim(ring(needle, 182, 3, "559EDBF8"), .35, .51);
  for (let i = 0; i < 48; i++) {
    const a = i * Math.PI / 24;
    const major = i % 4 === 0;
    board.rect(bezel, 166 * Math.sin(a), -166 * Math.cos(a), major ? 3 : 2, major ? 14 : 7,
      1, major ? ice : "5B7D9C", { 15: a });
  }
  ring(bezel, 182, 1.5, "4363ACCD");
  ring(bezel, 148, 1.5, "5263ACCD");
  board.oval(bezel, 0, 0, 398, 398, "26183252");
  for (const x of [80, 720]) for (const y of [70, 390]) {
    board.rect(0, x, y, 17, 2, 1, "6196B2");
    board.rect(0, x, y, 2, 17, 1, "6196B2");
  }
  for (let x = 80; x <= 720; x += 80) board.rect(0, x, 230, 1, 360, 0, "1F80B1DB");
  for (let y = 70; y <= 390; y += 80) board.rect(0, 400, y, 680, 1, 0, "1F80B1DB");
  board.rect(0, 400, 230, 800, 460, 32, [-390, -210, 390, 210, "1E3A56", "102440", "0E162F"]);

  const pulse = [[0, 1], [90, 0], [180, 1]];
  const guide = [[0, 1], [90, .64], [180, 1]];
  board.clip("Pulse", 180, [
    [scale, 16, pulse], [scale, 17, pulse],
    [reticle, 13, [[0, 400], [90, 340], [180, 400]]],
    [reticle, 14, [[0, 230], [90, 200], [180, 230]]],
    [reticle, 16, guide], [reticle, 17, guide],
    [needle, 15, [[0, 0], [180, 2 * Math.PI]]],
  ]);
  board.add(53, { 55: "Pulse" });
  board.add(57);
  board.add(61, { 149: 0 });
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
  board.add(654, { 138: "Pulse", 224: target });
  board.add(658, { 965: 6 });
  board.add(669, { 965: 16 });
  board.add(670);
  board.add(471, { 635: "pulse" });
  board.add(447, { 586: 635, 587: 1, 588: [0, 0] });
  board.add(487);
  // Bind records do not consume component IDs.
  board.records.splice(solo + 2, 0, [447, { 586: 296, 588: [0, 0] }]);
  board.records.splice(1, 0,
    [435, { 557: "Beacon" }],
    [443, { 557: "lastPressed" }],
    [437, { 4: "Default", 566: 0 }],
    [433, { 554: 0, 561: "none" }],
  );
  return board.bytes();
}
