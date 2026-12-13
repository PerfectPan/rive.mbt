import test from "node:test";
import { load } from "./upstream/snapshot.mjs";
import { verify as runtime } from "./upstream/runtime.mjs";
import { verify as graph } from "./upstream/graph.mjs";

test("official fixtures: nested opacity, IK endpoints and pointer toggling", () => runtime(load));
test("official fixtures: isolate cyclic edges while keeping valid nested artboards", () => graph(load));
