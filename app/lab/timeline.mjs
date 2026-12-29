import { byId as $, button, format, tag } from "./elements.mjs";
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

export function historyNote({ log, position, backup }) {
  const total = log.steps.length;
  if (!total) {
    return backup
      ? "当前记录为空，可点「切回原分支」恢复上一条记录。"
      : "还没有操作记录。点击画面里的控件、输入文字或按「播放」，操作会出现在这里。";
  }
  if (position < total) {
    return "当前位置在较早步骤。继续操作会创建新分支，之后可点「切回原分支」恢复上一条记录。";
  }
  if (backup) {
    return "已停在最新一步。可拖动进度条回到任意一步，或点「切回原分支」查看另一条记录。";
  }
  return "拖动进度条回到任意一步。导出只包含到当前位置为止的操作。";
}

export function drawTimeline({ log, position, backup }, seek, markStep = false) {
  const steps = log.steps;
  const list = $("steps");
  const first = Math.max(0, position - 14);
  const items = [];
  const stepButton = (index, title) => {
    const b = button(title, () => seek(index),
      "max-w-[230px] shrink-0 truncate font-medium enabled:hover:bg-accent-soft " +
      "aria-[current=step]:border-accent aria-[current=step]:bg-accent-soft aria-[current=step]:text-accent-text " +
      (index > position ? "border-dashed border-[#c7c0b2] bg-transparent text-muted" : "border-transparent bg-paper"));
    if (index === position) b.setAttribute("aria-current", "step");
    return b;
  };
  items.push(stepButton(0, "起点"));
  if (first) items.push(stepButton(first, "… " + first));
  for (let i = first; i < Math.min(steps.length, position + 6); i++) {
    const b = stepButton(i + 1, label(steps[i]));
    b.prepend(tag("small", i + 1, "mr-[5px] font-mono"));
    items.push(b);
  }
  list.replaceChildren(...items);
  const here = list.querySelector("[aria-current]");
  if (markStep) here.classList.add("motion-safe:animate-step");
  list.scrollLeft = here.offsetLeft - list.offsetLeft - list.clientWidth * .5;
  $("position").textContent = position + " / " + steps.length;
  $("cursor").value = 0;
  $("cursor").max = Math.max(1, steps.length);
  $("cursor").value = position;
  $("cursor").disabled = !steps.length;
  $("back").disabled = $("home").disabled = position === 0;
  const forward = $("forward");
  forward.title = position === steps.length ? "推进一帧并记录" : "下一步";
  forward.setAttribute("aria-label", forward.title);
  const step = steps[position - 1];
  const phase = $("phase");
  phase.textContent = step?.op === "advance"
    ? step.seconds === 0 ? "推进 0 ms 后" : ""
    : step && steps[position]?.op === "advance" && steps[position].seconds === 0 ? "输入后 · 尚未推进" : "";
  phase.hidden = !phase.textContent;
  $("clear").disabled = !steps.length;
  $("undo").hidden = !backup;
  let time = 0;
  for (let i = 0; i < position; i++) if (steps[i].op === "advance") time += steps[i].seconds;
  $("clock").textContent = time.toFixed(3) + " s";
  $("historyNote").textContent = historyNote({ log, position, backup });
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
  let frame = 0;
  const toggle = $("play");
  const toggleLabel = $("playLabel");
  function pause() {
    if (frame) cancelAnimationFrame(frame);
    frame = 0;
    toggle.title = "播放";
    toggle.setAttribute("aria-label", "播放");
    toggleLabel.textContent = "播放";
    toggle.firstElementChild.firstElementChild.setAttribute("d", "M8 5l11 7-11 7Z");
  }
  function start(limit = Infinity) {
    if (frame) return pause();
    let last, balance = 0;
    const reviewing = current().position < current().log.steps.length;
    toggle.title = "暂停";
    toggle.setAttribute("aria-label", "暂停");
    toggleLabel.textContent = "暂停";
    toggle.firstElementChild.firstElementChild.setAttribute("d", "M7 5h3v14H7zM14 5h3v14h-3z");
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
  }
  toggle.onclick = () => start();
  $("home").onclick = () => go(0);
  $("cursor").onchange = e => go(+e.target.value);
  $("back").onclick = () => go(current().position - 1);
  $("forward").onclick = () => {
    const { position, log } = current();
    pause();
    if (position < log.steps.length) go(position + 1);
    else send([{ op: "advance", seconds: 1 / 60 }]);
  };
  document.addEventListener("visibilitychange", () => { if (document.hidden) pause(); });
  return { pause, animate() { if (!frame) start(.72); } };
}
