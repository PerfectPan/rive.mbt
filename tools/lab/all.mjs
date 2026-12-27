import { backend, captureFramePair, withFrames } from "./backend.mjs";
import { pixelDifference } from "../pixels.mjs";
import { search } from "../../packages/lab/search.mjs";
import { collectEdgeHints } from "../../packages/lab/edges.mjs";
import { assetDigest, parseTrace } from "../../packages/lab/trace.mjs";
import { limit } from "../../packages/lab/explore.mjs";
import { send } from "./io.mjs";

async function localizeFrame(left, right, canvas, result) {
  const endpoint = result.reduced?.first;
  const leftTrace = result.reduced?.trace;
  const rightTrace = result.peerTrace;
  if (!endpoint || endpoint.field !== "frame" || !leftTrace || !rightTrace) {
    throw Error("Reduced frame difference was not confirmed at the reported endpoint");
  }
  const captured = await captureFramePair(left, right, canvas, leftTrace, rightTrace);
  if (captured.left.frame !== result.first.left || captured.right.frame !== result.first.right ||
      captured.left.frame !== endpoint.left || captured.right.frame !== endpoint.right) {
    throw Error("Frame difference was not repeatable on fresh instances");
  }
  if (captured.left.width !== captured.right.width || captured.left.height !== captured.right.height) {
    throw Error("Frame dimensions differ");
  }
  const diff = pixelDifference(
    captured.left.rgba, captured.right.rgba, captured.left.width, captured.left.height,
  );
  if (!diff.changedPixels) throw Error("Frame hashes differ without a pixel difference");
  return {
    width: captured.left.width, height: captured.left.height,
    changedPixels: diff.changedPixels, maxChannelDelta: diff.maxChannelDelta, bounds: diff.bounds,
  };
}

export async function searchDiffPair({ flags, probe, left, trace, canvas, bytes, peerBytes, work }) {
  const rhs = peerBytes ? await backend(flags.against ?? left.runtime, peerBytes, trace) : undefined;
  const right = canvas && rhs ? withFrames(rhs, canvas) : rhs;
  const { hitEdges: requested, ...options } = probe;
  let hitEdges;
  if (requested && options.depth > 0) {
    const sources = [{ bytes, sha256: left.sha256 }];
    if (peerBytes) sources.push({ bytes: peerBytes, sha256: rhs.sha256 });
    hitEdges = await collectEdgeHints(sources, trace);
  }
  const result = await search(canvas ? withFrames(left, canvas) : left, trace, {
    ...options, right,
    ...(work ? { work } : {}),
    ...(hitEdges ? { hitEdges } : {}),
  });
  let pixels;
  if (flags.pixels && result.status === "different" && result.first?.field === "frame") {
    pixels = await localizeFrame(left, rhs, canvas, result);
  }
  return { rhs, result, pixels };
}

function boardSelections(board, boardIndex) {
  const make = (kind, index, name, machine, clip) => ({
    kind, index, name, machine, clip, board: boardIndex, boardName: board.name,
    machineName: kind === "machine" ? name : null,
    clipName: kind === "clip" ? name : null,
  });
  if (board.machines.length) {
    return board.machines.map((name, index) => make("machine", index, name, index, -1));
  }
  if (board.clips.length) {
    return board.clips.map((name, index) => make("clip", index, name, -1, index));
  }
  return [make("static", 0, null, -1, -1)];
}

function caseSelection(entry) {
  return {
    board: entry.board, boardName: entry.boardName,
    machine: entry.machine, machineName: entry.machineName,
    clip: entry.clip, clipName: entry.clipName,
  };
}

// Pair only identical structural slots. Different names or shapes are reported
// instead of being matched by position or reordering heuristics.
function planSelections(leftBoards, rightBoards) {
  const plans = [];
  const boardCount = Math.max(leftBoards.length, rightBoards.length);
  for (let board = 0; board < boardCount; board++) {
    const left = leftBoards[board], right = rightBoards[board];
    if (!left || !right) {
      for (const selection of boardSelections(left ?? right, board)) {
        plans.push({
          kind: "incomparable", selection,
          mismatch: {
            field: "board", reason: "missing", index: board,
            missing: left ? "right" : "left",
            left: left ? left.name : null, right: right ? right.name : null,
          },
        });
      }
      continue;
    }
    const leftEntries = boardSelections(left, board);
    const rightEntries = boardSelections(right, board);
    const leftByKey = new Map(leftEntries.map(e => [e.kind + ":" + e.index, e]));
    const rightByKey = new Map(rightEntries.map(e => [e.kind + ":" + e.index, e]));
    const keys = [], seen = new Set();
    for (const entry of [...leftEntries, ...rightEntries]) {
      const key = entry.kind + ":" + entry.index;
      if (!seen.has(key)) {
        seen.add(key);
        keys.push(key);
      }
    }
    for (const key of keys) {
      const pairedLeft = leftByKey.get(key), pairedRight = rightByKey.get(key);
      const selection = pairedLeft ?? pairedRight;
      if (left.name !== right.name) {
        plans.push({
          kind: "incomparable", selection,
          mismatch: {
            field: "board", reason: "renamed", index: board,
            left: left.name, right: right.name,
          },
        });
      } else if (!pairedLeft || !pairedRight) {
        plans.push({
          kind: "incomparable", selection,
          mismatch: {
            field: selection.kind, reason: "missing", index: selection.index,
            missing: pairedLeft ? "right" : "left",
            left: pairedLeft ? pairedLeft.name : null,
            right: pairedRight ? pairedRight.name : null,
          },
        });
      } else if (pairedLeft.name !== pairedRight.name) {
        plans.push({
          kind: "incomparable", selection: pairedLeft,
          mismatch: {
            field: pairedLeft.kind, reason: "renamed", index: pairedLeft.index,
            left: pairedLeft.name, right: pairedRight.name,
          },
        });
      } else {
        plans.push({ kind: "case", selection: pairedLeft });
      }
    }
  }
  return plans;
}

function compactResult(result) {
  const compact = { status: result.status };
  for (const key of ["first", "reduced", "peerTrace", "attempts", "limitedBy"]) {
    if (result[key] !== undefined) compact[key] = result[key];
  }
  if (Array.isArray(result.failures) && result.failures.length) {
    compact.failures = result.failures;
  }
  return compact;
}

export async function runAllDiff(request, { source, listBoards, canvasFactory }) {
  const { flags, probe } = request;
  const totalBudget = flags["total-budget"] ?? 512;
  limit("total-budget", totalBudget, 1, 4096);
  const { bytes, watch } = source(request.asset);
  const peerBytes = source(request.peer).bytes;
  const runtime = flags.runtime ?? "moonbit";
  const against = flags.against ?? runtime;
  if (runtime === "official" || against === "official") {
    const { checkedBytes } = await import("../../packages/lab/guard.mjs");
    if (runtime === "official") checkedBytes(bytes);
    if (against === "official") checkedBytes(peerBytes);
  }
  const leftSha = await assetDigest(bytes);
  const rightSha = await assetDigest(peerBytes);
  const leftBoards = await listBoards(bytes);
  const rightBoards = await listBoards(peerBytes);
  const plans = planSelections(leftBoards, rightBoards);
  const canvas = flags.pixels ? await canvasFactory() : undefined;
  // Why: every comparison probe, including failed opens and reduction checks,
  // debits one unit before opening drivers, so work cannot overrun the limit.
  const work = { remaining: totalBudget };
  const counts = {
    selections: plans.length, tested: 0, noDifference: 0, different: 0,
    inconclusive: 0, incomparable: 0, untested: 0, failed: 0, attempts: 0, reductions: 0,
  };
  const cases = [], limits = new Set();
  for (const plan of plans) {
    const selection = caseSelection(plan.selection);
    if (plan.kind === "incomparable") {
      counts.incomparable++;
      cases.push({ ...selection, status: "incomparable", mismatch: plan.mismatch });
      continue;
    }
    if (work.remaining < 1) {
      counts.untested++;
      limits.add("total-budget");
      cases.push({ ...selection, status: "untested", reason: "total-budget" });
      continue;
    }
    const trace = parseTrace({
      version: 1, board: selection.board, machine: selection.machine,
      clip: selection.clip, watch, steps: [], sha256: leftSha,
    });
    const before = work.remaining;
    let outcome;
    try {
      const left = await backend(runtime, bytes, trace);
      if (left.sha256 !== leftSha) throw Error("Backend digest does not match the left asset");
      outcome = await searchDiffPair({
        flags, probe, left, trace, canvas, bytes, peerBytes, work,
      });
      const { rhs, result } = outcome;
      if (rhs && rhs.sha256 !== rightSha) throw Error("Backend digest does not match the right asset");
      if (result.status === "different" && (result.reduced?.trace?.sha256 !== leftSha ||
        result.peerTrace?.sha256 !== rightSha)) {
        throw Error("Reduced witnesses do not match the compared asset digests");
      }
    } catch (error) {
      if (error?.code === "incompatible") {
        const detail = error.detail ?? {};
        counts.incomparable++;
        cases.push({
          ...selection,
          status: "incomparable",
          mismatch: {
            field: detail.field ?? "incompatible",
            reason: detail.reason ?? "incompatible",
            index: detail.index ?? null,
            left: detail.left ?? null,
            right: detail.right ?? null,
            ...(detail.missing ? { missing: detail.missing } : {}),
            message: error.message,
          },
        });
        continue;
      }
      if (work.remaining === before && work.remaining > 0) work.remaining--;
      counts.tested++;
      counts.failed++;
      cases.push({ ...selection, status: "failed", error: String(error?.message ?? error) });
      continue;
    }
    counts.tested++;
    const { rhs, result, pixels } = outcome;
    for (const reason of result.limitedBy ?? []) limits.add(reason);
    if (result.status === "different") counts.different++;
    else if (result.status === "no-difference") counts.noDifference++;
    else counts.inconclusive++;
    counts.attempts += result.attempts ?? 0;
    counts.reductions += result.reduced?.attempts ?? 0;
    cases.push({
      ...selection,
      ...compactResult(result),
      ...(pixels ? { pixels } : {}),
      runtime,
      against: rhs?.runtime,
      sha256: leftSha,
      candidateSha256: rhs?.sha256,
    });
  }
  const limitedBy = [...limits];
  const bad = counts.inconclusive > 0 || counts.incomparable > 0 ||
    counts.untested > 0 || counts.failed > 0;
  const status = bad ? "inconclusive" : counts.different > 0 ? "different" : "no-difference";
  await send({
    command: "diff", all: true, runtime, against,
    sha256: leftSha, candidateSha256: rightSha,
    status, counts,
    budget: { limit: totalBudget, used: totalBudget - work.remaining, remaining: work.remaining },
    cases, limitedBy,
  });
  if (status === "different") process.exitCode = 1;
  if (status === "inconclusive") process.exitCode = 2;
}
