// Writer for the v7 records that JS tests author by hand. It stores keys as
// the sample writer does, except for the test-only keys below.
import { stored as sample, write } from "../tools/artboards/format.mjs";

const strings = new Set([248, 579, 654, 744, 766]);
const bytesProps = new Set([359]);
const lists = new Set([582, 588, 711, 868, 871, 920, 963]);
const colors = new Set([555, 638, 651]);
// Flags stay plain uints, also where the sample writer normalizes a boolean.
const unsigned = new Set([
  119, 120, 121, 122, 128, 178, 179, 180, 188, 189, 190, 191, 192, 193, 194, 195, 196, 201,
  238, 245, 249, 349, 350, 364, 365, 400, 408, 593, 634, 647, 669, 672, 673, 687, 689,
  691, 693, 713, 714, 715, 743, 745, 746, 765, 770, 895, 962, 980, 1073, 1074, 1075,
  1076, 1077, 1078,
]);

const stored = (id) =>
  strings.has(id) ? "string"
  : lists.has(id) ? "list"
  : bytesProps.has(id) ? "bytes"
  : unsigned.has(id) ? "uint"
  : colors.has(id) ? "color"
  : sample(id);

export function encode(records) {
  return write(records.map(([kind, props]) => [kind, props ?? {}]), stored);
}

export const bytesOf = (board) => encode(board.records);

export const packBytes = (boards) => encode([[23, {}], ...boards.flatMap((b) => b.records.slice(1))]);

export const packRecords = (boards, assets = []) =>
  encode([[23, {}], ...boards.flatMap((b) => b.records), ...assets]);
