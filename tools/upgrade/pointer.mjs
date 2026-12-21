import { isDeepStrictEqual } from "node:util";
import { withOfficialFile } from "../../packages/lab/runtime/official.mjs";
import { compare, difference } from "../../packages/lab/compare.mjs";
import { applyStep, playPrefix } from "../../packages/lab/session.mjs";
import { assetDigest, parseTrace } from "../../packages/lab/trace.mjs";

// Older Web runtimes predate semantic nodes, keyboard focus and bindings.
// Compare the observations exposed by both SDKs for a pointer gesture.
function adapted(version, open) {
  return {
    runtime: version,
    open(trace) {
      const driver = open(trace);
      return {
        ...driver,
        read() {
          const { inputs, events, values } = driver.read();
          return { inputs, events, values, nodes: [], focus: false };
        },
      };
    },
  };
}

function gesture(x, y) {
  const wait = { op: "advance", seconds: .016 };
  return [
    { op: "pointerMove", x, y }, wait,
    { op: "pointerDown", x, y, button: 0 }, wait,
    { op: "pointerUp", x, y, button: 0 }, wait,
  ];
}

async function sample(engine, trace, actions) {
  const driver = await engine.open(trace);
  try {
    playPrefix(driver, trace.steps);
    const start = driver.read();
    const series = actions.map(step => {
      if (step) applyStep(driver, step);
      return driver.read();
    });
    return {
      width: driver.width, height: driver.height,
      inputs: driver.inputs.map(({ name, kind }) => ({ name, kind })),
      start, series,
    };
  } finally {
    driver.dispose();
  }
}

export async function probeGrid(base, candidate, trace, columns, rows) {
  const clock = gesture(0, 0).map(step => step.op === "advance" ? step : null);
  const ref = await sample(base, trace, clock);
  const peer = await sample(candidate, trace, clock);
  if (!isDeepStrictEqual(ref, peer)) return { status: "inconclusive", reason: "No-input controls differ" };
  if (!(ref.width > 0 && ref.height > 0)) throw Error("Missing visible artboard");
  const points = [];
  let baseActive = 0, candidateActive = 0, witness;
  for (let row = 0; row < rows; row++) {
    for (let col = 0; col < columns; col++) {
      const x = ref.width * (col + 0.5) / columns, y = ref.height * (row + 0.5) / rows;
      const actions = gesture(x, y);
      const a = await sample(base, trace, actions), b = await sample(candidate, trace, actions);
      const active = [a, b].map(s => !isDeepStrictEqual(s.series, ref.series));
      if (active[0]) baseActive++;
      if (active[1]) candidateActive++;
      const i = a.series.findIndex((frame, i) => difference(frame, b.series[i]));
      if (i < 0) continue;
      const change = difference(a.series[i], b.series[i]);
      const match = /^inputs\[(\d+)\]$/.exec(change.field);
      points.push({ x, y, active, step: i + 1, op: actions[i].op,
        input: match ? ref.inputs[+match[1]].name : undefined, ...change });
      if (!witness) {
        const steps = trace.steps.concat(actions);
        const result = await compare(base, candidate, { ...trace, steps }, { everyStep: true, shrink: true });
        if (!result.first || result.first.index !== trace.steps.length + i + 1 ||
          !isDeepStrictEqual(await sample(base, trace, actions), a) || !isDeepStrictEqual(await sample(candidate, trace, actions), b)) {
          return { status: "inconclusive", reason: "First changed point was not repeatable" };
        }
        witness = result.reduced;
      }
    }
  }
  if (!isDeepStrictEqual(ref, await sample(base, trace, clock)) || !isDeepStrictEqual(peer, await sample(candidate, trace, clock))) {
    return { status: "inconclusive", reason: "No-input control was not repeatable" };
  }
  const status = points.length ? "different" : baseActive ? "equal" : "inconclusive";
  return {
    status, reason: status === "inconclusive" ? "No observable response at the sampled points" : undefined,
    width: ref.width, height: ref.height, columns, rows, tested: columns * rows,
    baseActive, candidateActive, points, witness,
  };
}

export async function comparePointers(before, after, bytes, options, saved) {
  const sha256 = await assetDigest(bytes);
  return withOfficialFile(before.runtime, bytes, async first =>
    withOfficialFile(after.runtime, bytes, async second => {
      const base = adapted(before.version, first), next = adapted(after.version, second);
      if (saved) {
        if (saved.sha256 !== sha256) throw Error("Trace asset SHA-256 mismatch");
        const report = await compare(base, next, saved, { everyStep: true });
        return { status: report.equal ? "equal" : "different", sha256, first: report.first };
      }
      const { board, machine, steps, columns, rows } = options;
      const trace = parseTrace({
        version: 1, sha256, board, machine,
        steps: steps.map(seconds => ({ op: "advance", seconds })),
      });
      return { sha256, ...await probeGrid(base, next, trace, columns, rows) };
    }));
}
