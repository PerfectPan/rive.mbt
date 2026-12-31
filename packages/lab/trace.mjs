import * as v from "valibot";
import { argbToHexAndAlpha, hexAndAlphaToArgb } from "../host/preview-logic.mjs";

export const MAX_STEPS = 2048;
export const MAX_TRACE_BYTES = 1024 * 1024;
const index = v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(0x7fffffff));
const slot = v.union([v.literal(-1), index]);
const numeric = v.pipe(v.number(), v.finite(), v.check(x => Number.isFinite(Math.fround(x))));
const string = v.pipe(v.string(), v.maxLength(4096));
const colorPattern = /^#[0-9a-f]{8}$/;
const color = v.pipe(v.string(), v.regex(colorPattern));
const path = v.pipe(string, v.minLength(1));
const point = { x: numeric, y: numeric };
const button = v.optional(v.pipe(index, v.maxValue(4)), 0);
const identity = { label: string, role: v.optional(index) };
const target = v.strictObject({
  ...identity,
  ancestors: v.optional(v.pipe(v.array(v.strictObject(identity)), v.maxLength(64))),
  occurrence: v.optional(index),
});
const kinds = v.picklist(["boolean", "number", "string", "enum", "color"]);
const property = v.strictObject({ path, kind: kinds });
const primitive = v.union([numeric, v.boolean(), string]);
const step = (op, fields = {}) => v.strictObject({ op: v.literal(op), ...fields });
const schema = v.variant("op", [
  step("advance", { seconds: v.pipe(numeric, v.minValue(0), v.maxValue(86400)) }),
  step("observe"),
  step("act", { target, action: v.optional(v.picklist(["tap", "increase", "decrease"]), "tap") }),
  step("pointerMove", point),
  step("pointerDown", { ...point, button }),
  step("pointerUp", { ...point, button }),
  step("pointerExit", point),
  step("scroll", { ...point, dx: numeric, dy: numeric }),
  step("focus", { target }), step("focusNext"), step("focusPrevious"), step("clearFocus"),
  step("key", {
    key: v.pipe(index, v.minValue(1), v.maxValue(65535)),
    modifiers: v.optional(v.pipe(index, v.maxValue(15)), 0),
    down: v.optional(v.boolean(), true), repeat: v.optional(v.boolean(), false),
  }),
  step("text", { text: string }),
  step("input", { index, value: numeric }),
  v.variant("kind", [
    step("set", { kind: v.literal("number"), path, value: numeric }),
    step("set", { kind: v.literal("boolean"), path, value: v.boolean() }),
    step("set", { kind: v.literal("color"), path, value: color }),
    step("set", { kind: v.picklist(["enum", "string"]), path, value: string }),
  ]),
  v.variant("kind", [
    step("expect", { kind: v.literal("value"), path, equals: primitive }),
    step("expect", { kind: v.literal("input"), index, equals: numeric }),
    step("expect", { kind: v.picklist(["selected", "visible", "focused"]), target, equals: v.boolean() }),
    step("expect", { kind: v.literal("focus"), equals: v.boolean() }),
    step("expect", { kind: v.literal("event"), name: string, equals: v.optional(v.boolean(), true) }),
  ]),
]);
const trace = v.pipe(v.strictObject({
  version: v.literal(1),
  sha256: v.optional(v.pipe(v.string(), v.regex(/^[0-9a-f]{64}$/))),
  board: v.optional(index, 0), machine: v.optional(slot), clip: v.optional(slot, -1),
  watch: v.optional(v.pipe(v.array(property), v.maxLength(64)), () => []),
  steps: v.pipe(v.array(schema), v.maxLength(MAX_STEPS)),
}), v.check(x => !(x.machine >= 0 && x.clip >= 0), "Select either clip or machine"),
v.check(x => new Set(x.watch.map(w => w.path)).size === x.watch.length, "Duplicate watch path"),
v.check(x => x.steps.every(step => {
  if (step.op !== "expect" || step.kind !== "value") return true;
  const kind = x.watch.find(item => item.path === step.path)?.kind;
  return kind !== "color" || isColorCss(step.equals);
}), "Invalid color expectation"));

function parse(type, data) {
  const result = v.safeParse(type, data, { abortEarly: true });
  if (result.success) return result.output;
  const issue = result.issues[0];
  throw new TypeError([v.getDotPath(issue), issue.message].filter(Boolean).join(": "));
}

export function parseTrace(value) {
  const result = parse(trace, value);
  result.machine ??= result.clip >= 0 ? -1 : 0;
  return result;
}

export function parseStep(value) {
  return parse(schema, value);
}

export async function assetDigest(bytes) {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
}

export function isColorCss(value) {
  return typeof value === "string" && colorPattern.test(value);
}

export function argbToCss(argb) {
  if (typeof argb !== "number" || !Number.isInteger(argb) ||
    argb < 0 || argb > 0xffffffff) {
    throw new RangeError("Invalid ARGB color");
  }
  const { hex, alpha } = argbToHexAndAlpha(argb);
  return hex + alpha.toString(16).padStart(2, "0");
}

export function cssToArgb(value) {
  if (!isColorCss(value)) throw new RangeError("Invalid CSS color " + JSON.stringify(value));
  return hexAndAlphaToArgb(value.slice(0, 7), Number.parseInt(value.slice(7), 16));
}

// The Web SDK stores Rive numbers as Float32. Round both operands at that
// boundary rather than erasing small but representable values near zero.
// Color observations use CSS strings so this rounding cannot merge adjacent bytes.
export function sameValue(a, b) {
  return a === b || (typeof a === "number" && typeof b === "number" && Math.fround(a) === Math.fround(b));
}
