import { lower } from "../../_build/js/release/build/aot/aot.js";
import { emit } from "./emit.mjs";
import { CompileError, plan } from "./plan.mjs";

export { CompileError };

function legacyHeader(program, prelude) {
  return prelude.core + (program.points ? prelude.points : "") +
    (program.callbacks?.size ? prelude.callbacks ?? "" : "") +
    (program.reversals ? prelude.reversals ?? "" : "") +
    (program.info.boolean ? prelude.boolean ?? "" : "") +
    (program.scalar ? (program.timedScalar ? prelude.timed ?? "" : prelude.scalar ?? "") : "");
}

function planBoards(program) {
  return program.nested?.boards ?? [program];
}

function hasCurvedKeys(program) {
  return planBoards(program).some(board =>
    (board.clips ?? []).some(clip =>
      (clip.tracks ?? []).some(track => track.keys?.length > 1 &&
        track.keys.some(key => typeof key[2] !== "number"))));
}

function hasRigDraws(program) {
  return planBoards(program).some(board => (board.rig?.draws?.size ?? 0) > 0);
}

// Why: a split prelude is selected from compiler-plan fields, never from asset
// names or generated strings. Nested scenes keep motion conservatively, while
// curve and rig inspect every nested board; controls belong to the root plan.
// The reversals bundle already supplies motion and curve.
function splitHeader(program, prelude) {
  const nested = Boolean(program.nested);
  const reversals = Boolean(program.reversals);
  const motion = Boolean(nested || reversals || program.clips?.length ||
    program.layers?.length || program.info?.clip !== undefined ||
    program.callbacks?.size);
  const curve = hasCurvedKeys(program);
  const rig = hasRigDraws(program);
  const pointer = Boolean(program.info?.pointer);
  const model = Boolean(program.string || program.info?.string ||
    program.info?.enum || program.controls);
  const keys = ["core"];
  if (reversals) keys.push("reversals");
  else {
    if (motion) keys.push("motion");
    if (curve) keys.push("curve");
  }
  if (rig) keys.push("rig");
  if (pointer) keys.push("pointer");
  if (model) keys.push("model");
  if (program.points) keys.push("points");
  if (program.callbacks?.size) keys.push("callbacks");
  if (program.info?.boolean) keys.push("boolean");
  if (program.scalar) keys.push(program.timedScalar ? "timed" : "scalar");
  return keys.map(key => {
    const part = prelude[key];
    if (!Object.hasOwn(prelude, key) || typeof part !== "string" || part.length === 0) {
      throw new CompileError(`missing split prelude group ${key}`);
    }
    return part;
  }).join("");
}

// Why: asset strings occur only inside serialized metadata. The source template
// imports a fixed set of local helpers. Compilation never imports its output.
export function generate(bytes, options = {}, prelude) {
  if (!(bytes instanceof Uint8Array)) throw new TypeError("expected .riv bytes");
  const { board = 0, clip, machine, static: still = false } = options;
  if (typeof still !== "boolean" || (still && (clip !== undefined || machine !== undefined))) {
    throw new CompileError("static mode cannot select a clip or machine");
  }
  if (clip !== undefined && machine !== undefined) throw new CompileError("choose either clip or machine");
  for (const key of Object.keys(options)) {
    if (!["board", "clip", "machine", "static"].includes(key)) throw new CompileError(`unknown option ${key}`);
  }
  for (const [key, index] of Object.entries({ board, clip, machine })) {
    if (index !== undefined && (!Number.isInteger(index) || index < 0 || index > 0x7fffffff)) {
      throw new CompileError(`invalid ${key} index`);
    }
  }
  const scene = JSON.parse(lower(bytes, board));
  if (scene.error) throw new CompileError(scene.error.replace(/^Failure: .*? FAILED: /, ""));
  const program = plan(scene, { board, clip, machine, still });
  const header = prelude && typeof prelude === "object"
    ? (prelude.split === true ? splitHeader(program, prelude) : legacyHeader(program, prelude))
    : prelude;
  return { contents: emit(program, header), info: program.info };
}
