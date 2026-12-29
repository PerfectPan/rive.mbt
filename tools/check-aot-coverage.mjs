// Repeatable AOT generation coverage over the pinned upstream corpus.
// This tool measures generation only: it does not run interactions, render
// pixels or load the official SDK. It never executes file scripts or assets.
import { mkdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { CompileError, generate } from "../packages/aot/source.mjs";
import { fallbackMode } from "../packages/host/mode-guidance.mjs";
import { Movie } from "../packages/host/runtime.mjs";
import { compileTarget } from "../packages/lab/runtime/compiled.mjs";
import { corpus, revision } from "../test/upstream/snapshot.mjs";

const CATEGORIES = [
  "load-failure", "unsupported-feature", "resource-limit", "compiler-error", "success",
];
const ALTERNATE_LIMIT = 32;

const LIMIT_PATTERN = /limit exceeded|budget exceeded|^file exceeds /;

function messageOf(error) {
  return error && typeof error.message === "string" ? error.message : String(error);
}

export function parseFailure(message) {
  const detail = { message };
  let match;
  if ((match = /^unsupported record (\d+)(?: (\w+))?$/.exec(message))) {
    detail.record = { id: Number(match[1]) };
    if (match[2]) detail.record.name = match[2];
  } else if ((match = /^unsupported property (\d+) on (\w+)$/.exec(message))) {
    detail.property = { key: Number(match[1]), owner: match[2] };
  } else if ((match = /^unsupported animated property (\d+) on component (\d+)$/.exec(message))) {
    detail.property = { key: Number(match[1]), owner: `component ${Number(match[2])}` };
  } else if ((match = /^unsupported animated target property (\d+)$/.exec(message))) {
    detail.property = { key: Number(match[1]), owner: "control target" };
  } else if ((match = /^unsupported parent of component (\d+)$/.exec(message))) {
    detail.owner = { component: Number(match[1]) };
  } else if ((match = /^unsupported Solo child (\d+)$/.exec(message))) {
    detail.record = { id: Number(match[1]) };
  } else if ((match = /^unsupported string control component (\d+)$/.exec(message))) {
    detail.record = { id: Number(match[1]) };
  } else if ((match = /^unsupported binding record (\d+)$/.exec(message))) {
    detail.record = { id: Number(match[1]) };
  } else if ((match = /^unsupported (?:Solo option opacity|hidden Solo option)$/.exec(message))) {
    detail.property = { key: 18, owner: "Solo option" };
  } else if ((match = /^unsupported ([A-Z][A-Za-z0-9_]*)$/.exec(message))) {
    detail.record = { name: match[1] };
  }
  return detail;
}

// Deliberate compiler rejections (unsupported or invalid authored records) are
// not compiler faults. Only a non-CompileError exception is unexpected.
export function classificationOf(error) {
  const message = messageOf(error);
  const firstFailure = parseFailure(message);
  if (!(error instanceof CompileError)) {
    return { category: "compiler-error", unexpected: true, firstFailure };
  }
  if (LIMIT_PATTERN.test(message)) {
    return { category: "resource-limit", unexpected: false, firstFailure };
  }
  return { category: "unsupported-feature", unexpected: false, firstFailure };
}

export function reasonOf(firstFailure) {
  if (firstFailure.record?.name) return firstFailure.record.name;
  if (firstFailure.record?.id !== undefined) return `record ${firstFailure.record.id}`;
  if (firstFailure.property) {
    return `${firstFailure.property.owner} property ${firstFailure.property.key}`;
  }
  if (firstFailure.owner?.component !== undefined) {
    return `component ${firstFailure.owner.component}`;
  }
  return firstFailure.message;
}

function keyOf(target) {
  return JSON.stringify(target);
}

function alternateTargets(board, primary) {
  const targets = [], seen = new Set([keyOf(primary)]);
  const add = target => {
    const key = keyOf(target);
    if (!seen.has(key)) {
      seen.add(key);
      targets.push(target);
    }
  };
  for (let i = 0; i < (board.machines?.length ?? 0); i++) {
    if (!board.machines[i]?.unsupported) add(compileTarget({ board: 0, machine: i }));
  }
  for (let i = 0; i < (board.timelines?.length ?? 0); i++) {
    add(compileTarget({ board: 0, clip: i }));
  }
  add(compileTarget({ board: 0, machine: -1, clip: -1 }));
  return targets;
}

function probeAlternates(fixture, board, primary, generateFn, limit) {
  const all = alternateTargets(board, primary);
  const selected = all.slice(0, limit);
  const truncated = all.length > selected.length;
  let checked = 0;
  for (const target of selected) {
    checked++;
    try {
      generateFn(fixture.bytes, target);
      return {
        status: "compiled", mode: target,
        checked, available: all.length, truncated,
      };
    } catch (error) {
      if (!(error instanceof CompileError)) {
        return {
          status: "unknown", checked, available: all.length, truncated,
          unexpected: true, error: messageOf(error),
        };
      }
    }
  }
  if (truncated) {
    return { status: "unknown", checked, available: all.length, truncated };
  }
  return { status: "rejected", checked, available: all.length, truncated: false };
}

export function coverageReport({
  suiteList = corpus(),
  revisionId = revision,
  generateFn = generate,
  alternateLimit = ALTERNATE_LIMIT,
} = {}) {
  if (!Number.isInteger(alternateLimit) || alternateLimit < 0) {
    throw RangeError("alternateLimit must be a non-negative integer");
  }
  const files = [];
  const counts = Object.fromEntries(CATEGORIES.map(category => [category, 0]));
  const reasons = new Map();
  const totals = {
    files: 0, loadFailures: 0, loaded: 0, success: 0, rejected: 0, unexpectedErrors: 0,
  };
  for (const suite of suiteList) {
    for (const file of suite.files) {
      totals.files++;
      const bytes = suite.read(file);
      const row = {
        suite: suite.name, file, status: "rejected", category: "load-failure",
        unexpected: false, firstFailure: null, mode: null, alternateMode: null,
      };
      let movie, board;
      try {
        movie = new Movie(bytes);
        if (!movie.info.boards?.length) throw Error("no artboards");
        board = movie.info.boards[0];
      } catch (error) {
        const message = messageOf(error);
        movie?.dispose();
        row.status = "load-failure";
        row.category = "load-failure";
        row.firstFailure = { message };
        totals.loadFailures++;
        counts["load-failure"]++;
        files.push(row);
        continue;
      }
      // Board info is an immutable snapshot; release the movie before running
      // the compiler so disposal cannot be confused with a generation failure.
      movie.dispose();
      totals.loaded++;
      const mode = fallbackMode(board);
      const primary = compileTarget({ board: 0, ...mode });
      row.mode = primary;
      try {
        generateFn(bytes, primary);
        row.status = "success";
        row.category = "success";
        totals.success++;
        counts.success++;
        files.push(row);
        continue;
      } catch (error) {
        const classification = classificationOf(error);
        row.status = "rejected";
        row.category = classification.category;
        row.unexpected = classification.unexpected;
        row.firstFailure = classification.firstFailure;
        totals.rejected++;
        counts[classification.category]++;
        if (classification.unexpected) {
          totals.unexpectedErrors++;
          row.alternateMode = { status: "not-checked" };
        } else {
          const alternate = probeAlternates({ bytes }, board, primary, generateFn, alternateLimit);
          row.alternateMode = alternate;
          if (alternate.unexpected) {
            totals.unexpectedErrors++;
            row.unexpected = true;
          }
        }
        const reason = reasonOf(row.firstFailure);
        const key = `${classification.category}\u0000${reason}`;
        const entry = reasons.get(key) ?? {
          reason, category: classification.category, count: 0,
        };
        entry.count++;
        reasons.set(key, entry);
      }
      files.push(row);
    }
  }
  const firstReasons = [...reasons.values()].sort((a, b) =>
    b.count - a.count || (a.reason < b.reason ? -1 : a.reason > b.reason ? 1 : 0) ||
    (a.category < b.category ? -1 : a.category > b.category ? 1 : 0));
  return {
    schema: 1,
    revision: revisionId,
    selection: {
      board: 0,
      rule: "Movie board 0 fallbackMode -> compileTarget -> generate",
      alternateProbeLimit: alternateLimit,
    },
    totals,
    counts,
    firstReasons,
    files,
  };
}

export function exitCodeFor(report) {
  return report.totals.unexpectedErrors > 0 ? 1 : 0;
}

function main() {
  const report = coverageReport();
  const directory = new URL("../_build/reports/", import.meta.url);
  mkdirSync(directory, { recursive: true });
  writeFileSync(new URL("aot-coverage.json", directory), JSON.stringify(report, null, 2) + "\n");
  console.log(
    `Wrote _build/reports/aot-coverage.json: files=${report.totals.files} ` +
    `loadFailures=${report.totals.loadFailures} generated=${report.totals.success} ` +
    `rejected=${report.totals.rejected}`,
  );
  if (exitCodeFor(report) !== 0) {
    console.error("Unexpected compiler errors were recorded; inspect _build/reports/aot-coverage.json");
    process.exitCode = 1;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
