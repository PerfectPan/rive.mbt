import { Board } from "./format.mjs";

// A submit button opens only after progress reaches its authored threshold.
// The two revisions expose the same inputs and differ in one condition.
export function gateBoard(threshold, {
  name = "Checkout", width = 320, progress = "progress", machines = ["Checkout"],
} = {}) {
  const b = new Board(name, width, 160);
  const paid = b.add(128, { 4: "Success", 5: 0 });
  const light = b.oval(0, 116, 80, 36, 36, "FDCB68");
  const bar = b.rect(0, 160, 80, 180, 84, 42, "304154");
  b.rect(0, 160, 80, 320, 160, 10, "0E1A2A");
  for (const open of [false, true]) {
    b.clip(open ? "Paid" : "Pending", 60, [
      [light.id, 13, [[0, open ? 204 : 116]]],
      [bar.color, 37, [[0, open ? 0xff078773 : 0xff304154]]],
    ], 0);
  }
  for (const machine of machines) {
    b.add(53, { 55: machine });
    b.add(56, { 138: progress });
    b.add(58, { 138: "submit" });
    b.add(57);
    b.add(61, { 149: 0 });
    b.add(65, { 151: 1 });
    b.add(70, { 155: 0, 156: 3, 157: threshold });
    b.add(68, { 155: 1 });
    b.add(61, { 149: 1 });
    b.add(169, { 392: paid, 393: 0 });
    b.add(62);
    b.add(63);
    b.add(65, { 151: 0 });
    b.add(64);
    b.add(114, { 224: bar.id, 225: 6 });
    b.add(115, { 227: 1 });
  }
  return b;
}

export function gateBytes(threshold) {
  return gateBoard(threshold).bytes();
}
