import { byId as $, format } from "./elements.mjs";
import { bindView } from "./view.mjs";
import { mountHistory, mountTransport } from "./ui/_build/js/release/build/lab.js";
import { fallbackMode, machineProblem } from "../../packages/host/mode-guidance.mjs";
import { MAX_STEPS } from "../../packages/lab/trace.mjs";

const EXPECT_LABELS = {
  value: "属性值", input: "输入值", selected: "选中", visible: "可见",
  focused: "聚焦", focus: "键盘焦点", event: "事件",
};

function label(step) {
  switch (step.op) {
    case "advance": return step.seconds === 0 ? "推进 0 ms" : "+" + format(step.seconds * 1000) + " ms";
    case "focus": return "聚焦 " + step.target.label;
    case "act": {
      const action = step.action === "tap" ? "点击" : step.action === "increase" ? "增加" :
        step.action === "decrease" ? "减少" : step.action;
      return action + " " + step.target.label;
    }
    case "input": return "输入项 " + step.index + " = " + step.value;
    case "set": return "写入 " + step.path;
    case "expect": return "检查 " + (EXPECT_LABELS[step.kind] || step.kind);
    case "text": return "输入文字";
    default: return step.op;
  }
}

function centerStep() {
  const list = $("steps");
  const here = list.querySelector("[aria-current]");
  if (here) list.scrollLeft = here.offsetLeft - list.offsetLeft - list.clientWidth * .5;
}

// Consume operations in order without charging a display frame for each
// read, pointer sample or zero-duration update. Yield on long bursts.
export function dueSteps(steps, position, balance) {
  let end = position;
  while (end < steps.length && end - position < 128) {
    const step = steps[end];
    const cost = step.op === "advance" ? step.seconds : 0;
    if (cost > balance) break;
    balance -= cost;
    end++;
  }
  return { batch: steps.slice(position, end), remaining: balance };
}

export function playbackFor(board) {
  // Why: default_machine can be 0 even when the file has no state machine;
  // only use it when that machine exists, otherwise pick the first available mode.
  const machine = board.default_machine >= 0 && board.default_machine < board.machines.length
    ? board.default_machine
    : board.machines.length ? 0 : -1;
  const clip = machine === -1 && board.timelines.length ? 0 : -1;
  return { machine, clip };
}

export function canAutoFallback({ runtime, pair, steps, backup }) {
  return runtime === "moonbit" && !pair && steps === 0 && !backup;
}

export function labMode(board, requested, automatic) {
  if (requested) return requested;
  return automatic ? fallbackMode(board) : playbackFor(board);
}

export function checkSelection(asset, trace, runtime = "moonbit") {
  const b = asset.boards[trace.board];
  if (!b) {
    throw Error("这份记录指定的画板在当前文件中不存在。请打开录制时使用的 .riv 文件，再导入记录。");
  }
  if (trace.machine >= b.machines.length) {
    throw Error("这份记录指定的状态机在当前文件中不存在。请打开录制时使用的 .riv 文件，再导入记录。");
  }
  if (trace.clip >= b.timelines.length) {
    throw Error("这份记录指定的时间线在当前文件中不存在。请打开录制时使用的 .riv 文件，再导入记录。");
  }
  if (trace.sha256 && trace.sha256 !== asset.sha256) {
    throw Error("这份记录与当前文件不匹配（SHA-256 不一致）。请打开录制时使用的 .riv 文件，再导入记录。");
  }
  trace.sha256 = asset.sha256;
  if (runtime === "moonbit") {
    const problem = trace.machine >= 0 ? machineProblem(b, trace.machine, trace.board) : "";
    if (problem) throw Error(problem);
  }
}

export function playback(current, go, send, error) {
  const presentHistory = bindView(subscribe => mountHistory(subscribe, go, centerStep));
  const presentTransport = bindView(mountTransport);
  let frame = 0, interactions = 0, clock = "0.000";
  function updateTransport() {
    const { log, position, pair } = current();
    presentTransport(log.steps.length, position, Boolean(frame), clock, pair, interactions);
  }
  function drawTimeline(markStep = false, count = interactions) {
    const { log: { steps }, position, backup } = current();
    presentHistory(steps.length, position, Boolean(backup), markStep, i => label(steps[i]));
    const step = steps[position - 1];
    $("phase").textContent = step?.op === "advance"
      ? step.seconds === 0 ? "推进 0 ms 后" : ""
      : step && steps[position]?.op === "advance" && steps[position].seconds === 0 ? "输入后 · 尚未推进" : "";
    let time = 0;
    for (let i = 0; i < position; i++) if (steps[i].op === "advance") time += steps[i].seconds;
    clock = time.toFixed(3);
    interactions = count;
    updateTransport();
  }
  function pause() {
    if (!frame) return;
    cancelAnimationFrame(frame);
    frame = 0;
    updateTransport();
  }
  function start(limit = Infinity) {
    if (frame) return pause();
    let last, balance = 0;
    const reviewing = current().position < current().log.steps.length;
    function tick(now) {
      try {
        const { position, log } = current();
        if (position >= MAX_STEPS) return pause();
        balance += (now - (last ?? now)) / 1000;
        last = now;
        if (reviewing) {
          if (position === log.steps.length) return pause();
          const { batch, remaining } = dueSteps(log.steps, position, balance);
          balance = remaining;
          if (batch.length) send(batch, true);
          if (current().position === log.steps.length) return pause();
        } else if (balance >= 1 / 40) {
          const seconds = Math.min(balance, .1, limit);
          send([{ op: "advance", seconds }], true);
          limit -= seconds;
          if (limit <= 0) return pause();
          balance = 0;
        }
        if (frame) frame = requestAnimationFrame(tick);
      } catch (e) {
        pause();
        error(e);
      }
    }
    frame = requestAnimationFrame(tick);
    updateTransport();
  }
  $("play").onclick = () => start();
  $("home").onclick = () => go(0);
  $("cursor").onchange = async ({ target }) => {
    // Why: a failed seek leaves the virtual value unchanged, but the native slider already moved.
    if (!await go(+target.value)) target.value = String(current().position);
  };
  $("back").onclick = () => go(current().position - 1);
  $("forward").onclick = () => {
    const { position, log } = current();
    pause();
    if (position < log.steps.length) go(position + 1);
    else send([{ op: "advance", seconds: 1 / 60 }]);
  };
  document.addEventListener("visibilitychange", () => { if (document.hidden) pause(); });
  return { pause, drawTimeline, animate() { if (!frame) start(.72); } };
}
