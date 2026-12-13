import test from "node:test";
import { load } from "./upstream/snapshot.mjs";
import { verify as runtime } from "./upstream/runtime.mjs";

test("official fixtures: nested opacity, IK endpoints and pointer toggling", () => runtime(load));
