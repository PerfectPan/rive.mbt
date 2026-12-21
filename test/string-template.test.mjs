import assert from "node:assert/strict";
import test from "node:test";
import { Movie } from "../packages/host/runtime.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { addLayoutBox } from "./layout-fixtures.mjs";

const bind = (property, path, flags = 0, converter) =>
  [447, { 586: property, 587: flags, 588: path, 660: converter }];
const template = (open = "{", close = "}") => [177, { 485: open, 486: close }];
const argument = (kind, name, value, property, path, flags = 0, converter) => [
  [kind, { 481: name, [property]: value }], bind(property, path, flags, converter),
];
const number = (name, path, flags, converter) => argument(176, name, 0, 483, path, flags, converter);
const string = (name, path, flags, converter) => argument(157, name, "", 482, path, flags, converter);

// `message`, `score`, `player`, then a string per `extra` entry.
function model(message, score, player, extra = []) {
  return [
    [435, { 557: "VM" }], [443, { 557: "message" }], [431, { 557: "score" }],
    [443, { 557: "player" }], ...extra.map(([name]) => [443, { 557: name }]),
    [437, { 4: "Default", 566: 0 }],
    [442, { 554: 1, 575: score }],
    [433, { 554: 2, 561: player }],
    [433, { 554: 0, 561: message }],
    ...extra.map(([_, value], i) => [433, { 554: 3 + i, 561: value }]),
  ];
}

// A text run and a string custom property that both read `message` through
// converter 0. The text and its paint come before any bind record: the
// writer numbers components by records, and binds take none.
function board() {
  const b = new Board("Main", 200, 60, { 583: 0 });
  b.add(2, { 5: 0 });
  b.add(134, { 5: 0 });
  const style = b.add(137, { 5: 2, 274: 20 });
  b.paint(style, "333333");
  b.add(135, { 5: 2, 268: "Initial", 272: style });
  b.add(...bind(268, [0, 0], 0, 0));
  b.add(130, { 4: "result", 5: 1, 246: "-" });
  b.add(...bind(246, [0, 0], 0, 0));
  return b;
}

const sample = (tokens, vm) => packBoards([board()], [...tokens, ...vm]);
// Bindings apply when the frame advances, as in the host.
const read = (m) => {
  const labels = m.picture(0).draws.filter((d) => d.text).map((d) =>
    d.text.paragraphs.flatMap((p) => p.lines).flatMap((l) => l.segments).map((s) => s.text).join(""));
  return [m.componentProp("result", 246), labels.join("")];
};

test("delimiters and arguments bind to view model strings and keep UTF-8 text", () => {
  const m = new Movie(sample([
    template("{{", "}}"), bind(485, [0, 3]), bind(486, [0, 4]),
    ...number("score", [0, 1]),
    ...string("player", [0, 2]),
  ], model("中文{{player}}☃️🌏🥕{{0:+.2E}}", 8.6, "李⚡️", [["open", "{{"], ["close", "}}"]])));
  try {
    m.select(0);
    assert.deepEqual(read(m), ["中文李⚡️☃️🌏🥕+8.60E+00", "中文李⚡️☃️🌏🥕+8.60E+00"]);
    // Only the opening delimiter changed: nothing is a placeholder any more.
    m.vmSetString("open", "[");
    assert.deepEqual(read(m), ["中文{{player}}☃️🌏🥕{{0:+.2E}}", "中文{{player}}☃️🌏🥕{{0:+.2E}}"]);
    m.vmSetString("close", "]]");
    m.vmSetString("message", "[player]] [score:%.1f]] {{score}}");
    assert.deepEqual(read(m), ["李⚡️ 8.6 {{score}}", "李⚡️ 8.6 {{score}}"]);
  } finally {
    m.dispose();
  }
});

test("long output stops at the output cap on a whole character", () => {
  const m = new Movie(sample([template(), ...string("u", [0, 2])], model("{}", 0, "")));
  try {
    m.select(0);
    const dolphins = "🐬".repeat(40000);
    for (const [text, units] of [[dolphins, 65536], ["a" + dolphins, 65535], ["🐬" + "a".repeat(80000), 65536]]) {
      m.vmSetString("player", text);
      const result = read(m)[0];
      assert.equal(result.length, units);
      assert.ok(result.isWellFormed());
    }
  } finally {
    m.dispose();
  }
});

function labelList() {
  const host = new Board("Host", 200, 200, { 583: 1 });
  host.add(420, { 5: 0 });
  const group = addLayoutBox(host, 0, "Rows", { width: 200, height: 200, style: { 598: 0 } });
  host.add(559, { 5: group.id });
  host.add(447, { 586: 800, 588: [1, 0] });

  const row = new Board("Row", 200, 45, { 583: 0 });
  row.add(420, { 5: 0 });
  const text = row.add(134, { 5: 0 });
  const style = row.add(137, { 5: text, 274: 20 });
  row.paint(style, "333333");
  row.add(135, { 5: text, 268: "Initial", 272: style });
  row.add(447, { 586: 268, 660: 0, 588: [0, 0] });
  for (const b of [host, row]) {
    b.add(53, { 55: "SM" });
    b.add(57);
    b.add(63);
  }
  return packBoards([host, row], [
    [177, { 485: "{" }], [157, { 481: "name" }],
    [447, { 586: 482, 587: 4, 588: [0, 1] }],
    [435, { 557: "Row" }], [443, { 557: "message" }], [443, { 557: "name" }],
    ...["Red", "Blue"].flatMap(name => [
      [437, { 4: name, 566: 0 }], [433, { 554: 0, 561: "#{name}" }], [433, { 554: 1, 561: name }],
    ]),
    [435, { 557: "Host" }], [434, { 557: "rows" }],
    [437, { 4: "Default", 566: 1 }], [441, { 554: 0 }],
  ]);
}

test("a one-time template argument follows its row without leaking to a replacement", () => {
  const m = new Movie(labelList());
  try {
    m.select(0, -1, 0);
    const labels = () => m.picture(0.016).draws
      .filter(d => d.text).sort((a, b) => a.transform.y - b.transform.y)
      .map(d => d.text.paragraphs[0].lines[0].segments[0].text);
    assert.ok(m.vmListInsert("rows", 0, "Row", "Red"));
    assert.deepEqual(labels(), ["#Red"]);
    m.vmSetString("rows/0/name", "later");
    m.vmSetString("rows/0/message", "<{name}>");
    assert.deepEqual(labels(), ["<Red>"]);
    assert.ok(m.vmListRemove("rows", 0));
    assert.deepEqual(labels(), []);
    assert.ok(m.vmListInsert("rows", 0, "Row", "Blue"));
    assert.deepEqual(labels(), ["#Blue"]);
    assert.ok(m.vmListInsert("rows", 1, "Row", "Red"));
    assert.deepEqual(labels(), ["#Blue", "#Red"]);
    m.vmSetString("rows/1/name", "later");
    assert.ok(m.vmListSwap("rows", 0, 1));
    assert.deepEqual(labels(), ["#Red", "#Blue"]);
  } finally {
    m.dispose();
  }
});
