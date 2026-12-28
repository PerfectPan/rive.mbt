const SCRIPT_REASONS = {
  ScriptedTransitionCondition: { zh: "脚本切换条件", en: "scripted transition condition" },
  ScriptedInterpolator: { zh: "脚本插值", en: "scripted interpolation" },
};

export function scriptReason(reason) {
  return Object.hasOwn(SCRIPT_REASONS, reason) ? SCRIPT_REASONS[reason] : null;
}

function shortName(value, limit = 24) {
  const text = String(value ?? "").replace(/\s+/g, " ").trim();
  return text.length > limit ? text.slice(0, limit - 1) + "…" : text;
}

export function unsupportedLabel(reason) {
  const kind = scriptReason(reason);
  const raw = shortName(reason, 40);
  return kind ? kind.zh + "（" + raw + "）" : raw;
}

function machinesOf(board) {
  return Array.isArray(board?.machines) ? board.machines : [];
}

function timelinesOf(board) {
  return Array.isArray(board?.timelines) ? board.timelines : [];
}

function machineLabel(machine, index) {
  const name = shortName(machine?.name);
  return "状态机「" + (name || String(index + 1)) + "」";
}

function timelineLabel(timeline, index) {
  const name = shortName(timeline?.name);
  return "时间线「" + (name || String(index + 1)) + "」";
}

function boardLabel(board, index) {
  const name = shortName(board?.name);
  if (name) return "画板「" + name + "」";
  return Number.isInteger(index) && index >= 0
    ? "画板「" + (index + 1) + "」" : "未命名画板";
}

function availableModes(board) {
  const supportedMachines = machinesOf(board).filter(machine => !machine?.unsupported).length;
  const timelineCount = timelinesOf(board).length;
  const choices = [];
  if (supportedMachines) choices.push(supportedMachines + " 台受支持状态机");
  if (timelineCount) choices.push(timelineCount + " 条时间线");
  choices.push("静态画板");
  return "可选模式：" + choices.join("、") + "。";
}

export function modeValue(selection) {
  if (selection.machine >= 0) return "m" + selection.machine;
  if (selection.clip >= 0) return "c" + selection.clip;
  return "static";
}

export function modeFromValue(value) {
  const text = typeof value === "string" ? value : "";
  return {
    machine: text.startsWith("m") ? +text.slice(1) : -1,
    clip: text.startsWith("c") ? +text.slice(1) : -1,
  };
}

export function modeLabel(board, selection) {
  if (selection.machine >= 0) {
    const machines = machinesOf(board);
    return machineLabel(machines[selection.machine], selection.machine);
  }
  if (selection.clip >= 0) return timelineLabel(timelinesOf(board)[selection.clip], selection.clip);
  return "静态画板";
}

export function machineProblem(board, index, boardIndex) {
  if (index < 0) return "";
  const machine = machinesOf(board)[index];
  if (!machine?.unsupported) return "";
  const reason = machine.unsupported;
  const phrase = scriptReason(reason)
    ? "依赖" + unsupportedLabel(reason) + "，嵌入脚本不会执行"
    : "暂不可用（" + unsupportedLabel(reason) + "）";
  return boardLabel(board, boardIndex) + "的" + machineLabel(machine, index) +
    phrase + "。" + availableModes(board);
}

export function modeNotice(board, selection, boardIndex) {
  const machines = machinesOf(board);
  const unsupported = machines
    .map((machine, index) => ({ machine, index, reason: machine?.unsupported }))
    .filter(entry => entry.reason);
  if (!unsupported.length) return "";
  const defaultIndex = board.default_machine >= 0 && board.default_machine < machines.length
    ? board.default_machine : -1;
  const ordered = [...unsupported].sort((a, b) =>
    (Number(b.index === defaultIndex) - Number(a.index === defaultIndex)) || (a.index - b.index));
  const shown = ordered.slice(0, 3);
  const parts = shown.map(({ machine, index, reason }) =>
    (index === defaultIndex ? "默认" : "") + machineLabel(machine, index) +
    (scriptReason(reason)
      ? "依赖" + unsupportedLabel(reason)
      : "暂不可用（" + unsupportedLabel(reason) + "）"));
  const extra = unsupported.length - shown.length;
  const scripted = unsupported.some(entry => scriptReason(entry.reason));
  return boardLabel(board, boardIndex) + "的" + parts.join("、") +
    (extra > 0 ? "等共 " + unsupported.length + " 台不可用状态机" : "") + "。" +
    (scripted ? "嵌入脚本不会执行。" : "") +
    "当前播放：" + modeLabel(board, selection) + "。" + availableModes(board);
}

export function fallbackMode(board) {
  const machines = machinesOf(board);
  const preferred = board?.default_machine >= 0 && board.default_machine < machines.length
    ? board.default_machine : -1;
  if (preferred >= 0 && !machines[preferred].unsupported) {
    return { machine: preferred, clip: -1 };
  }
  const other = machines.findIndex(machine => !machine.unsupported);
  if (other >= 0) return { machine: other, clip: -1 };
  if (timelinesOf(board).length) return { machine: -1, clip: 0 };
  return { machine: -1, clip: -1 };
}
