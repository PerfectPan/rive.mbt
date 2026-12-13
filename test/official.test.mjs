import test from "node:test";
import { load } from "./upstream/snapshot.mjs";
import { verify as runtime } from "./upstream/runtime.mjs";
import { verify as graph } from "./upstream/graph.mjs";
import { verify as events } from "./upstream/events.mjs";

test("official fixtures: nested opacity, IK endpoints and pointer toggling", () => runtime(load));
test("official fixtures: isolate cyclic edges while keeping valid nested artboards", () => graph(load));
test("official fixtures: pointer events, keyed callbacks and nested inputs", () => events(load));
