import { lower } from "../../_build/js/release/build/aot/aot.js";
import { emit } from "./emit.mjs";
import { CompileError, plan } from "./plan.mjs";

export { CompileError };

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
    ? prelude.core + (program.points ? prelude.points : "") +
      (program.callbacks?.size ? prelude.callbacks ?? "" : "") +
      (program.reversals ? prelude.reversals ?? "" : "") +
      (program.info.boolean ? prelude.boolean ?? "" : "") +
      (program.scalar ? (program.timedScalar ? prelude.timed ?? "" : prelude.scalar ?? "") : "")
    : prelude;
  return { contents: emit(program, header), info: program.info };
}
