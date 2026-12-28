// Pure, deterministic provider for the three original featured scenes.
// No Node or browser APIs: build scripts consume these bytes at build time.
import { auroraBytes } from "./aurora.mjs";
import { reefBytes } from "./reef.mjs";
import { foundryBytes } from "./foundry.mjs";

const SCENES = [
  { id: "aurora", name: "极光观测站", topic: "层叠光幕 · 状态切换", build: auroraBytes },
  { id: "reef", name: "珊瑚潮汐", topic: "骨骼游动 · 触发反馈", build: reefBytes },
  { id: "foundry", name: "铸造车间", topic: "数值控制 · 独立编译", build: foundryBytes },
];

export function featuredSamples() {
  return SCENES.map(({ id, name, topic, build }) => ({
    id,
    name,
    topic,
    bytes: build(),
  }));
}
