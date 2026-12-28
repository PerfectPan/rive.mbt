import assert from "node:assert/strict";
import test from "node:test";
import { previewSamples } from "../app/preview/catalog.mjs";

test("preview catalog leads with featured samples and keeps legacy samples secondary", () => {
  const featured = [
    { id: "aurora", name: "极光观测站", topic: "层叠光幕 · 状态切换", bytes: new Uint8Array([1]) },
    { id: "reef", name: "珊瑚潮汐", topic: "骨骼游动 · 触发反馈", bytes: new Uint8Array([2]) },
    { id: "foundry", name: "铸造车间", topic: "数值控制 · 独立编译", bytes: new Uint8Array([3]) },
  ];
  const legacy = [
    { id: "koi", title: "锦鲤游弋", name: "koi.riv", bytes: new Uint8Array([4]) },
    { id: "radio", title: "调频电台", name: "radio.riv", bytes: new Uint8Array([5]), auto: 8 },
    { id: "airship", title: "飞艇巡航", name: "airship.riv", bytes: new Uint8Array([6]), auto: 5 },
    { id: "orbit", title: "环星轨道", name: "orbit.riv", bytes: new Uint8Array([7]) },
    { id: "signal", title: "脉冲开关", name: "signal.riv", bytes: new Uint8Array([8]), auto: 1.6 },
  ];
  const catalog = previewSamples(featured, legacy);
  assert.deepEqual(catalog.featured.map((entry) => entry.id), ["aurora", "reef", "foundry"]);
  assert.deepEqual(catalog.featured.map((entry) => entry.title), ["极光观测站", "珊瑚潮汐", "铸造车间"]);
  assert.deepEqual(catalog.all.map((entry) => entry.id), [
    "aurora", "reef", "foundry", "koi", "radio", "airship", "orbit", "signal",
  ]);
  assert.equal(catalog.all[0].name, "aurora.riv");
  assert.equal(catalog.all[0].featured, true);
  assert.equal(catalog.all[3].featured, undefined);
  assert.equal(catalog.all[4].auto, 8);
  assert.equal(catalog.all[6].auto, undefined);
  assert.equal(catalog.legacy.length, 5);
  legacy.pop();
  assert.equal(catalog.legacy.length, 5, "callers cannot mutate the catalog snapshot");
});
