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
  addClip(name, duration, tracks, loop, writeKey) {
    this.add(31, { 55: name, 56: 60, 57: duration, 59: loop });
    const grouped = new Map();
    for (const [id, prop, keys] of tracks) {
      if (!grouped.has(id)) grouped.set(id, []);
      grouped.get(id).push([prop, keys]);
    }
    for (const [id, entries] of grouped) {
      this.add(25, { 51: id });
      for (const [prop, keys] of entries) {
        this.add(26, { 53: prop });
        for (const [frame, value, mode = 1] of keys) writeKey(prop, frame, value, mode);
      }
    }
  }
  bytes() {
    return packRecords([this]);
  }
}
