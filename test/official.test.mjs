import test from "node:test";
import { load } from "./upstream/snapshot.mjs";
import { verify as runtime } from "./upstream/runtime.mjs";
import { verify as graph, verifyUnassigned } from "./upstream/graph.mjs";
import { verify as events } from "./upstream/events.mjs";
import { verify as motion } from "./upstream/motion.mjs";
import { verify as text } from "./upstream/text.mjs";
import { verify as media } from "./upstream/media.mjs";
import { verify as paint } from "./upstream/paint.mjs";

test("official fixtures: nested opacity, IK endpoints and pointer toggling", () => runtime(load));
test("official fixtures: isolate cyclic edges while keeping valid nested artboards", () => graph(load));
test("official fixtures: pointer events, keyed callbacks and nested inputs", () => events(load));
test("official fixtures: transform, distance, rotation and IK constraints", () => motion(load));
test("official fixtures: font assets, text runs, alignment and runtime edits", () => text(load));
test("official fixtures: embedded images, external overrides and skinned meshes", () => media(load));
test("official fixtures: unassigned artboard slots preserve the containing file", () => verifyUnassigned(load));
test("official fixtures: draw rules, clipping and path effects", () => paint(load));
