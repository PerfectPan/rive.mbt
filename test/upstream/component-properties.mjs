import assert from "node:assert/strict";
import { compare } from "../reference.mjs";
import { assertStrictPixels } from "../layout-fixtures.mjs";

// The first layer keys the component enum. The second reads the model
// written by the first, including on the exact frame an option changes.
export async function verifyEnumProperty(load) {
  const bytes = load("custom_property_enum.riv");
  const steps = [{ dt: 0.016 }, ...Array(62).fill({ dt: 0.048 })];
  steps[0].inspect = ({ movie }) => {
    assert.ok(!movie.board.warnings.includes("CustomPropertyEnum"));
    assert.ok(!movie.board.warnings.includes("CustomPropertyColor"));
  };
  assertStrictPixels("custom enum", await compare(bytes, { machine: 0, bind: true, steps }));
}

// state_machine_test.cpp compares transforms on one board and a chain of
// boolean, string, color and enum conditions on the other.
export async function verifyComponentConditions(load) {
  const bytes = load("component_based_conditions.riv");
  const pose = await compare(bytes, {
    machine: 0,
    bind: true,
    steps: [
      { dt: 0.1 },
      { dt: 0.016, update(vm, m) {
        vm.number("numberProperty").value = 1.5;
        m.vmSetNumber("numberProperty", 1.5);
      } },
      ...Array(25).fill({ dt: 0.1 }),
    ],
  });
  assertStrictPixels("component transforms", pose);

  const stages = [];
  let previous;
  const steps = [0.1, 0.016, ...Array(25).fill(0.1)].map((dt, i) => ({
    dt,
    inspect({ movie, picture }) {
      const name = movie.board.timelines[picture.clips[0]]?.name ?? "";
      if (name === previous) return;
      previous = name;
      stages.push([
        i, name, movie.componentProp("BooleanProp", 245), movie.componentProp("StringProp", 246),
        movie.componentProp("ColorProp", 836), movie.componentProp("EnumProp", 872),
      ]);
    },
  }));
  steps[1].update = (vm, m) => {
    vm.boolean("vmBool").value = true;
    m.vmSetBoolean("vmBool", true);
  };
  const props = await compare(bytes, { board: 1, machine: 0, bind: true, steps });
  assertStrictPixels("component values", props);
  assert.deepEqual(stages, [
    [0, "", false, "", 0xff1d1d1d, 0],
    [1, "toRed", true, "", 0xff1d1d1d, 0],
    [6, "toYellow", true, "match", 0xff1d1d1d, 0],
    [11, "toGreen", true, "match", 0xff00ff00, 0],
    [16, "toBlue", true, "match", 0xff00ff00, 1],
  ]);
}
