// Shared record layout for test boards authored as raw [kind, props] pairs.
import { packRecords } from "./riv-writer.mjs";

export class RecordBoard {
  records = [];
  constructor(name, width, height, props = {}) {
    this.add(1, { 4: name, 7: width, 8: height, ...props });
  }
  add(kind, props = {}) {
    this.records.push([kind, props]);
    return this.records.length - 1;
  }
  rect(parent, x, y, w, h, argb, stroke = 0, extra = {}) {
    const id = this.add(3, { 5: parent, 13: x, 14: y, ...extra });
    this.add(7, { 5: id, 20: w, 21: h });
    const paint = stroke
      ? this.add(24, { 5: id, 47: stroke, 48: 0, 49: 0 })
      : this.add(20, { 5: id });
    const color = this.add(18, { 5: paint, 37: argb });
    return { id, paint, color };
  }
  bytes() {
    return packRecords([this]);
  }
}

// Keep each target's properties in encounter order and write its target record once.
const boolProps = new Set([32, 94, 164, 201, 691, 693, 770]);

export function addClip(board, name, duration, tracks, loop) {
  board.add(31, { 55: name, 56: 60, 57: duration, 59: loop });
  const grouped = new Map();
  for (const [id, prop, keys] of tracks) {
    if (!grouped.has(id)) grouped.set(id, []);
    grouped.get(id).push([prop, keys]);
  }
  for (const [id, entries] of grouped) {
    board.add(25, { 51: id });
    for (const [prop, keys] of entries) {
      board.add(26, { 53: prop });
      for (const [frame, value, mode = 1] of keys) {
        if (prop === 121 || prop === 296) board.add(50, { 67: frame, 122: prop === 121 ? value >>> 0 : value });
        else if (prop === 37) board.add(37, { 67: frame, 68: mode, 88: value });
        else if (boolProps.has(prop)) board.add(84, { 67: frame, 181: value ? 1 : 0 });
        else board.add(30, { 67: frame, 68: mode, 70: value });
      }
    }
  }
}

// One layer starting at Entry. An absent Boolean default stays absent on the wire.
export function beginMachine(board, name, flags = [], initial) {
  board.add(53, { 55: name });
  for (const flag of flags) {
    board.add(59, initial === undefined ? { 138: flag } : { 138: flag, 141: initial });
  }
  board.add(57);
  board.add(63);
}

// Any, Entry and Exit follow the authored states. Entry selects state zero.
export function finishLayer(board) {
  board.add(62);
  board.add(63);
  board.add(65, { 151: 0 });
  board.add(64);
}
