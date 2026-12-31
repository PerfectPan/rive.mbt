import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Board } from "./artboards/format.mjs";
import { load } from "../test/upstream/snapshot.mjs";

// Why: the upstream trim scene embeds 10 MiB of fonts. A constructed text
// node keeps the external rendering checks independent of font loading.
function styledText() {
  const board = new Board("Text", 100, 80);
  const text = board.add(134, { 5: 0, 1026: 0x0102 });
  const style = board.add(137, { 5: text, 274: 20 });
  board.paint(style, "112233");
  const background = board.add(1069, { 5: style, 1071: 4 });
  board.paint(background, "ffd400");
  const strike = board.add(207, { 5: style, 1149: 1, 1150: 2 });
  board.paint(strike, "cd1033");
  const run = board.add(135, { 5: text, 268: "Hg", 272: style });
  const group = board.add(159, { 5: text, 335: 36, 322: 4, 324: 0.5 });
  board.add(158, { 5: group, 336: 0.5, 378: run });
  return Buffer.from(board.bytes());
}

// Use a separate workspace so the consumer cannot access private symbols.
// Inject verified inputs only into this disposable module. This also avoids
// target-specific filesystem bindings in the test source.
const root = fileURLToPath(new URL("../", import.meta.url));
const dir = mkdtempSync(join(tmpdir(), "rive-consumer-"));
const client = join(dir, "client");
const run = (cmd, args) => execFileSync(cmd, args, { cwd: dir, stdio: "inherit" });
try {
  symlinkSync(join(root, "rive"), join(dir, "rive.mbt"), process.platform === "win32" ? "junction" : "dir");
  mkdirSync(client);
  writeFileSync(join(dir, "moon.work"), 'members = ["./rive.mbt", "./client"]\n');
  writeFileSync(join(client, "moon.mod"), `name = "downstream/check"
version = "0.0.1"
import {
  "PerfectPan/rive@0.1.11",
}
`);
  writeFileSync(join(client, "moon.pkg"), `import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
  "PerfectPan/rive/tui",
  "moonbitlang/core/encoding/hex",
} for "test"
`);
  // Why: the tests call the functions defined by the published Markdown examples.
  for (const [guide, name] of [
    ["README.md", "README"],
    ["rive/README.md", "module"],
    ["docs/guides/host-input.md", "host-input"],
    ["docs/guides/terminal-binding.md", "terminal-binding"],
  ]) {
    copyFileSync(join(root, guide), join(client, name + ".mbt.md"));
  }
  copyFileSync(join(root, "test/consumer_test.mbt"), join(client, "consumer_test.mbt"));
  const files = {
    radio: readFileSync(join(root, "examples/radio.riv")),
    styled_text: styledText(),
    variable_text: load("text_variation_modifier_hug.riv"),
    bound_images: load("data_binding_images_test.riv"),
    path_text: load("text_follow_path_shape_length.riv"),
    fitted_title: load("fit_font_size_hug_test.riv"),
    global_style: load("text_style_global_binding.riv"),
    light_switch: load("light_switch.riv"),
    solo_nested_layout_switch: load("solo_nested_layout_switch.riv"),
    nested_mesh: load("nested_mesh_pointers.riv"),
    nested_stroke: load("nested_needs_advance.riv"),
    soft_strokes: load("ai_assitant.riv"),
    grid_placement: load("layout/grid_placement_bound.riv"),
    semantic_tabs: load("semantic/tabtest.riv"),
    semantic_rows: load("semantic/focus_nodes_list_order.riv"),
    key_events: load("text_input_event.riv"),
    text_tray: load("text_input_tray.riv"),
    scroll_view: load("layout/layout_scroll_vertical.riv"),
    list_changes: load("transition_self_comparator_test.riv"),
    list_path: load("list_to_path.riv"),
    row_focus: load("focus_traversal_test.riv"),
    window_focus: load("virtualized_focus_rows.riv"),
    row_exit: load("virtualized_row_hover_exit.riv"),
    row_click: load("component_list_row_click.riv"),
    row_path: load("component_list_follow_path_distance.riv"),
    keyed_enum: load("custom_property_enum.riv"),
    trigger_buttons: load("component_trigger_condition.riv"),
    listener_values: load("listener_input_values.riv"),
    stick_flags: load("joystick_flag_test.riv"),
    two_bone_ik: load("two_bone_ik.riv"),
    solar_system: load("solar-system.riv"),
  };
  // Why: font-bearing fixtures exceed the compiler's source column limit
  // when encoded as one hex literal. Join chunks without inserting newlines.
  const data = Object.entries(files).map(([id, bytes]) => {
    const chunks = bytes.toString("hex").match(/.{1,16384}/g) ?? [""];
    return `///|\nlet ${id} : String = [\n  ${chunks.map(c => `"${c}"`).join(",\n  ")},\n].join("")\n`;
  });
  writeFileSync(join(client, "data_test.mbt"), data.join("\n"));
  for (const target of ["js", "wasm-gc", "native"]) {
    console.log("Downstream package on", target);
    if (target === "native") run(process.execPath, [join(root, "tools/test-native.mjs"), "client"]);
    else run("moon", ["test", "client", "--target", target]);
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
