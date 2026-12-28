import { MAX_FILE_BYTES, Movie, seekSeconds } from "../../packages/host/runtime.mjs";
import { decodeBase64 } from "../../packages/host/asset.mjs";
import { drawBones, drawFrame, hit } from "../../packages/host/canvas.mjs";
import { supportsFeather } from "../../packages/host/feather.mjs";
import { prepareFonts } from "../../packages/host/text.mjs";
import {
  EventLog,
  applyViewModelEdit,
  argbToHexAndAlpha,
  collectViewModelFields,
  createPointerBridge,
  dropdownChoices,
  dropdownEditValue,
  dropdownValue,
  formatDisplayNumber,
  hexAndAlphaToArgb,
  previewHasStaticOption,
  sameFeatheredVectors,
  syncDropdownControl,
  syncTextRunControls,
  usesFeather,
  wheelToBoardScroll,
} from "../../packages/host/preview-logic.mjs";
import {
  boardBoundsToStageRect,
  createSceneInputController,
  resolveGlobalShortcut,
} from "./preview-input.mjs";
import { fallbackMode, modeFromValue, modeNotice, modeValue, unsupportedLabel } from "../../packages/host/mode-guidance.mjs";
import { createSemanticPanel } from "./semantic-panel.mjs";
import { previewSamples } from "./catalog.mjs";
import {
  allowsBoardWheel,
  touchIntent,
  touchReleaseIsTap,
} from "./gesture.mjs";
import { enhanceSelect } from "../shared/picker.mjs";
import koi from "../../examples/koi.riv";
import airship from "../../examples/airship.riv";
import orbit from "../../examples/orbit.riv";
import radio from "../../examples/radio.riv";
import signal from "../../examples/signal.riv";

const legacySamples = [
  { id: "koi", title: "锦鲤游弋", name: "koi.riv", bytes: koi },
  { id: "radio", title: "调频电台", name: "radio.riv", bytes: radio, auto: 8 },
  { id: "airship", title: "飞艇巡航", name: "airship.riv", bytes: airship, auto: 5 },
  { id: "orbit", title: "环星轨道", name: "orbit.riv", bytes: orbit },
  { id: "signal", title: "脉冲开关", name: "signal.riv", bytes: signal, auto: 1.6 },
];
const embeddedFeatured = (typeof PREVIEW_FEATURED === "undefined"
  ? []
  : PREVIEW_FEATURED).map((sample) => ({
  ...sample,
  bytes: decodeBase64(sample.data),
}));
const { featured: featuredExamples, legacy: legacyExamples, all: examples } =
  previewSamples(embeddedFeatured, legacySamples);
const get = (id) => document.getElementById(id);
const ui = Object.fromEntries(Array.from(document.querySelectorAll("[id]"), (e) => [e.id, e]));
const ctx = ui.canvas.getContext("2d");
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const exampleButtons = new Map();
enhanceSelect(ui.speed);
const boardsPicker = enhanceSelect(ui.boards);
const tracksPicker = enhanceSelect(ui.tracks);
let file, movie, board, track, mode, activePicture, activeFonts = null, playing = false, requestNumber = 0;
let lastTime = 0, autoClock = 0, selectedTrack = -2, trackRate = 0;
let showBones = false, hasBones = false;
let vmControls = [];
let textRunControls = [], textRunIds = [];
let enteringCanvasByPointer = false;
let lastTabNav = { reverse: false, at: 0 };
let inAnimationFrame = false;
const eventLog = new EventLog({ limit: 12 });
let featherUnavailable = false;

function renderCanvas() {
  if (!board || !activePicture) return;
  drawFrame(ctx, board, activePicture, activeFonts);
  const unavailable = !supportsFeather(ctx) && usesFeather(activePicture.draws);
  if (featherUnavailable !== unavailable) {
    featherUnavailable = unavailable;
    refreshNote();
  }
  if (showBones && activePicture.bones?.length) {
    drawBones(ctx, board, activePicture.bones);
  }
}
function refreshNote() {
  if (!board || !activePicture) return;
  const picture = activePicture;
  const reasons = new Set(board.machines.map((m) => m.unsupported).filter(Boolean));
  const warnings = [
    ...new Set([...board.warnings, ...(activeFonts?.warnings ?? [])]),
  ].filter((warning) => !reasons.has(warning));
  const issues = movie?.imageIssues() ?? [];
  const missingIssues = issues.filter((i) => i.state === "missing");
  const brokenIssues = issues.filter((i) => i.state === "error");
  const missing = missingIssues.length;
  const broken = brokenIssues.length;
  const namesOf = (list) => {
    const names = list.slice(0, 3).map((item) => item.name || "图片 " + item.id);
    return names.length ? "（" + names.join("、") + (list.length > 3 ? " 等" : "") + "）" : "";
  };
  const parts = [];
  if (!picture.draws.length) {
    parts.push("当前帧没有可显示的图形。可播放或拖动时间轴查看其他帧，也可在“播放设置”里切换画板、播放模式。");
  }
  const guidance = modeNotice(board, modeFromValue(mode), movie.info.boards.indexOf(board));
  if (guidance) parts.push(guidance);
  if (reduced) {
    parts.push("系统已开启减少动效，打开样本时不会自动播放。点击播放按钮仍可手动播放。");
  }
  if (warnings.length) {
    parts.push(
      "预览已跳过部分功能：" + warnings.slice(0, 4).join("、") + (warnings.length > 4 ? " 等" : "") + "。其余内容仍可查看。",
    );
  }
  if (featherUnavailable) {
    parts.push("当前浏览器不支持画布滤镜，羽化部分会按普通画笔显示。可换用支持画布滤镜的浏览器查看完整效果。");
  }
  if (missing || broken) {
    const detail = [];
    if (missing) {
      detail.push(
        "缺少 " + missing + " 张外置图片" + namesOf(missingIssues) +
        "，离线预览不联网，无法加载。请改用内嵌图片的 .riv 文件",
      );
    }
    if (broken) {
      detail.push(
        broken + " 张图片损坏、格式不支持或超出大小限制" + namesOf(brokenIssues) +
        "。请重新导出或换用更小的图片",
      );
    }
    parts.push("图片资源异常。" + detail.join("。") + "。");
  }
  ui.note.hidden = !parts.length;
  ui.note.textContent = parts.join(" ");
}
function syncBonesButton() {
  ui.bonesToggle.hidden = !hasBones;
  ui.bonesToggle.setAttribute("aria-pressed", String(showBones));
  ui.bonesToggle.lastElementChild.textContent = showBones ? "隐藏骨骼" : "显示骨骼";
}

function announce(message) {
  ui.message.textContent = message;
  ui.alert.hidden = !message;
}
function issue(error, context = "operation") {
  const raw = String(error?.message || error).replace(/^Failure: .*FAILED: /, "").trim();
  const detail = raw ? "（原始错误：" + raw + "）" : "";
  let fileText = null;
  if (raw.includes("header magic")) {
    fileText = "文件头不正确，请选择由 Rive 导出的 .riv 文件。";
  } else if (raw.includes("unsupported RIVE major")) {
    fileText = "仅支持 Rive 7.x 文件，请检查导出版本后重新导出。";
  } else if (raw.includes("unexpected EOF")) {
    fileText = "文件在读取时提前结束，请确认文件完整后重新导出或重新下载。";
  } else if (raw.includes("16 MiB")) {
    fileText = "文件超过 16 MiB 上限，请导出或压缩到 16 MiB 以内再试。";
  }
  if (fileText) {
    announce("无法预览 · " + fileText);
  } else if (context === "load") {
    announce("无法预览 · 文件未能读取，请确认文件完整后重试，或换一个 .riv 文件。" + detail);
  } else if (context === "playback") {
    announce("播放出错，已暂停。请重试或重新打开 .riv 文件。" + detail);
  } else {
    announce("操作未能完成，请重试。" + detail);
  }
}
function guard(fn, context = "operation") {
  return (...args) => {
    try {
      fn(...args);
    } catch (e) {
      issue(e, context);
    }
  };
}
function option(text, value, disabled = false) {
  const o = new Option(text, String(value));
  o.disabled = disabled;
  return o;
}
function firstMode(b) {
  return modeValue(fallbackMode(b));
}
function select(doc, artboard, what) {
  if (what === "static") {
    doc.selectStatic(artboard);
    return doc.picture();
  }
  const n = Number(what.slice(1));
  doc.select(artboard, what.startsWith("c") ? n : -1, what.startsWith("m") ? n : -1);
  return doc.picture();
}
function library() {
  const add = (entry, parent) => {
    const doc = new Movie(entry.bytes);
    const frame = select(doc, 0, firstMode(doc.info.boards[0]));
    const button = document.createElement("button");
    button.type = "button";
    button.className = "example" + (entry.featured ? " featured" : "");
    button.dataset.id = entry.id || entry.name;
    button.title = entry.title;
    button.setAttribute("aria-label", entry.title);
    button.innerHTML =
      '<canvas aria-hidden="true" width="240" height="150"></canvas><span><strong></strong><small></small></span><svg aria-hidden="true"><use href="#tick"/></svg>';
    button.querySelector("strong").textContent = entry.title;
    button.querySelector("small").textContent = entry.topic || entry.name;
    drawFrame(button.firstChild.getContext("2d"), doc.board, frame);
    doc.ready().then(() => {
      if (doc.info.assets?.some((a) => a.image)) {
        drawFrame(button.firstChild.getContext("2d"), doc.board, frame);
      }
      doc.dispose();
    });
    button.addEventListener(
      "click",
      guard(() => {
        requestNumber++;
        open(entry);
      }, "load"),
    );
    parent.append(button);
    exampleButtons.set(entry, button);
  };
  for (const entry of featuredExamples) add(entry, ui.featured);
  for (const entry of legacyExamples) add(entry, ui.samples);
  if (!featuredExamples.length) ui.featured.hidden = true;
  if (!legacyExamples.length) ui.classicSamples.hidden = true;
}
function open(entry) {
  // Validate a replacement first. A failed drop keeps the previous animation live.
  const next = new Movie(entry.bytes);
  const first = firstMode(next.info.boards[0]);
  let picture;
  try {
    picture = select(next, 0, first);
  } catch (error) {
    next.dispose();
    throw error;
  }
  // Clear leaving scene focus and pending keys before switching to the new file,
  // so the incoming file's default focus is preserved intact.
  leaveScene();
  activeFonts?.dispose();
  movie?.dispose();
  movie = next;
  next.onImageUpdate(() => {
    if (movie !== next || !board || !activePicture) return;
    renderCanvas();
    refreshNote();
  });
  file = entry;
  showBones = false;
  activeFonts = prepareFonts(next, {
    onReady: () => {
      if (movie !== next) return;
      refreshNote();
      renderCanvas();
    },
  });
  ui.fileName.textContent = entry.name;
  ui.version.textContent = "v" + movie.info.version;
  ui.boards.replaceChildren(...movie.info.boards.map((b, i) => option(b.name || "画板 " + (i + 1), i)));
  ui.boards.disabled = movie.info.boards.length < 2;
  boardsPicker.sync();
  for (const [sample, button] of exampleButtons) {
    button.setAttribute("aria-pressed", String(sample === entry));
  }
  applySelection(first, picture);
}
function clearEventLog() {
  eventLog.clear();
  renderEvents();
}
function discardEvents() {
  eventLog.clear();
  try {
    movie?.takeEvents();
  } catch {
    // ignore if no active artboard yet
  }
  renderEvents();
}
function drainEvents() {
  if (!movie) return;
  let batch;
  try {
    batch = movie.takeEvents();
  } catch {
    return;
  }
  if (eventLog.push(batch)) {
    renderEvents();
  }
}
function renderEvents() {
  const entries = eventLog.entries();
  ui.eventsPanel.hidden = entries.length === 0;
  ui.eventList.replaceChildren();
  const make = (tag, className, text) => {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (text !== undefined) el.textContent = text;
    return el;
  };
  for (const item of entries) {
    const li = make("li", "event-item");
    const head = make("div", "event-head");
    const title = make("div", "event-title");
    const badge = make("span", "event-badge", item.badge);
    const name = make("span", undefined, item.source ? item.source + " · " + item.name : item.name);
    name.title = name.textContent;
    title.append(badge, name);
    head.append(title);
    if (item.count > 1) head.append(make("span", "event-count", "×" + item.count));
    li.append(head);
    if (item.detail) li.append(make("div", "event-detail", item.detail));
    ui.eventList.append(li);
  }
}
function applyBindingChange(kind, path, value) {
  ui.auto.checked = false;
  autoClock = 0;
  const applied = applyViewModelEdit(movie, kind, path, value);
  // Refresh via picture(0) even when paused so bindings & listeners take effect,
  // while preserving the current play/pause state.
  if (applied) show(movie.picture(0));
  return applied;
}
function buildBindings() {
  for (const item of vmControls) item.picker?.destroy();
  vmControls = [];
  ui.bindings.replaceChildren();
  const fields = collectViewModelFields(movie);
  const hasFields = fields.length > 0;
  ui.bindingsPanel.hidden = !hasFields;
  ui.vmPrivacyNote.hidden = !(hasFields && movie?.hasFocusNodes?.());
  fields.forEach((field, idx) => {
    const row = document.createElement("div");
    row.className = "vm-row";
    const label = document.createElement("label");
    label.textContent = field.label;
    label.title = field.path;
    const cid = "vm-field-" + idx;
    label.htmlFor = cid;
    const makeInput = (type) => {
      const el = document.createElement("input");
      el.type = type;
      el.id = cid;
      return el;
    };
    const finish = (control, node = control, extra = {}) => {
      row.append(label, node);
      vmControls.push({ field, control, ...extra });
    };

    if (field.kind === "number") {
      const input = document.createElement("input");
      input.type = "number";
      input.step = "any";
      input.id = cid;
      input.value = formatDisplayNumber(field.value?.number ?? 0);
      input.addEventListener("input", guard(() => {
        if (input.value === "" || !Number.isFinite(input.valueAsNumber)) return;
        applyBindingChange("number", field.path, input.valueAsNumber);
      }));
      input.addEventListener("change", guard(() => {
        if (!Number.isFinite(input.valueAsNumber)) syncBindings(true);
      }));
      finish(input);
    } else if (field.kind === "string") {
      const input = makeInput("text");
      input.value = String(field.value?.text ?? "");
      input.addEventListener("input", guard(() => {
        applyBindingChange("string", field.path, input.value);
      }));
      finish(input);
    } else if (field.kind === "boolean") {
      const input = document.createElement("input");
      input.type = "checkbox";
      input.setAttribute("role", "switch");
      input.id = cid;
      input.checked = Boolean(field.value?.boolean);
      input.addEventListener("change", guard(() => {
        applyBindingChange("boolean", field.path, input.checked);
      }));
      finish(input);
    } else if (field.kind === "color") {
      const wrap = document.createElement("div");
      wrap.className = "vm-color";
      const { hex, alpha } = argbToHexAndAlpha(field.value?.color ?? 0xff000000);
      const picker = makeInput("color");
      picker.value = hex;
      picker.setAttribute("aria-label", field.label + " 颜色");
      const alphaSlider = document.createElement("input");
      alphaSlider.type = "range";
      alphaSlider.min = "0";
      alphaSlider.max = "255";
      alphaSlider.step = "1";
      alphaSlider.value = String(alpha);
      alphaSlider.setAttribute("aria-label", field.label + " 不透明度");
      const readout = document.createElement("output");
      readout.textContent = Math.round((alpha / 255) * 100) + "%";
      const commitColor = guard(() => {
        const a = Number(alphaSlider.value);
        readout.textContent = Math.round((a / 255) * 100) + "%";
        applyBindingChange("color", field.path, hexAndAlphaToArgb(picker.value, a));
      });
      picker.addEventListener("input", commitColor);
      alphaSlider.addEventListener("input", commitColor);
      wrap.append(picker, alphaSlider, readout);
      finish(picker, wrap, { alphaInput: alphaSlider, alphaReadout: readout });
    } else if (field.kind === "enum" || field.kind === "artboard" || field.kind === "image") {
      const box = document.createElement("div");
      box.className = "dropdown";
      const sel = document.createElement("select");
      sel.id = cid;
      for (const choice of dropdownChoices(field)) {
        sel.append(option(choice.label, choice.value));
      }
      sel.value = dropdownValue(field.kind, field.value);
      sel.addEventListener("change", guard(() => {
        // Ignore a queued change after a scene switch replaced this control.
        if (!ui.bindings.contains(sel)) return;
        // A rejected choice goes back to the value in effect.
        if (!applyBindingChange(field.kind, field.path, dropdownEditValue(field.kind, sel.value))) {
          syncBindings(true);
        }
      }));
      box.append(sel);
      finish(sel, box);
    } else if (field.kind === "trigger") {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.id = cid;
      btn.textContent = "触发";
      btn.setAttribute("aria-label", "触发 " + (field.label || "绑定"));
      btn.addEventListener("click", guard(() => {
        applyBindingChange("trigger", field.path, 1);
      }));
      finish(btn);
    }
    ui.bindings.append(row);
    if (field.kind === "enum" || field.kind === "artboard" || field.kind === "image") {
      const item = vmControls[vmControls.length - 1];
      item.picker = enhanceSelect(item.control);
    }
  });
}
function syncBindings(force = false) {
  if (!movie || vmControls.length === 0) return;
  const active = document.activeElement;
  for (const item of vmControls) {
    const { field, control, alphaInput, alphaReadout, picker } = item;
    if (field.kind === "trigger") continue;
    if (!force && (active === control || (alphaInput && active === alphaInput) ||
        (picker && (picker.isOpen || active === picker.trigger)))) {
      continue;
    }
    let val;
    try {
      val = movie.vmGet(field.path);
    } catch {
      continue;
    }
    if (!val) continue;
    if (field.kind === "number") {
      const next = formatDisplayNumber(val.number ?? 0);
      if (control.value !== next) control.value = next;
    } else if (field.kind === "string") {
      const next = String(val.text ?? "");
      if (control.value !== next) control.value = next;
    } else if (field.kind === "boolean") {
      control.checked = Boolean(val.boolean);
    } else if (field.kind === "color") {
      const { hex, alpha } = argbToHexAndAlpha(val.color ?? 0xff000000);
      if (control.value !== hex) control.value = hex;
      if (alphaInput && alphaInput.value !== String(alpha)) {
        alphaInput.value = String(alpha);
      }
      if (alphaReadout) {
        alphaReadout.textContent = Math.round((alpha / 255) * 100) + "%";
      }
    } else if (field.kind === "enum" || field.kind === "artboard" || field.kind === "image") {
      if (syncDropdownControl(control, field, val, option)) picker?.sync();
    }
  }
}
function commitTextRun(item) {
  if (!movie) return;
  const value = item.control.value;
  if (movie.setTextRunById(item.id, value)) {
    item.text = value;
    show(movie.picture());
  }
}
function syncTextRuns() {
  if (!movie || textRunControls.length === 0) return;
  let texts;
  try {
    texts = movie.textRunsByIds(textRunIds);
  } catch {
    return;
  }
  syncTextRunControls(textRunControls, texts, document.activeElement);
}
function buildTextRuns() {
  const runs = board?.text_runs ?? [];
  textRunControls = [];
  textRunIds = runs.map((run) => run.id);
  ui.textRuns.replaceChildren();
  ui.textRunsPanel.hidden = runs.length === 0;
  let initialTexts = null;
  if (movie && textRunIds.length > 0) {
    try {
      initialTexts = movie.textRunsByIds(textRunIds);
    } catch {
      initialTexts = null;
    }
  }
  runs.forEach((run, i) => {
    const row = document.createElement("div");
    row.className = "row";
    const label = document.createElement("label");
    const labelText = run.name || "文本 " + (i + 1);
    label.textContent = labelText;
    label.title = labelText;
    const input = document.createElement("input");
    input.type = "text";
    input.id = "text-run-" + run.id;
    const initial = typeof initialTexts?.[i] === "string" ? initialTexts[i] : run.text;
    input.value = initial;
    label.htmlFor = input.id;
    const item = { id: run.id, control: input, composing: false, composeStart: "", text: initial };
    input.addEventListener("compositionstart", () => {
      item.composing = true;
      item.composeStart = input.value;
    });
    input.addEventListener(
      "compositionend",
      guard(() => {
        item.composing = false;
        if (input.value !== item.composeStart) {
          commitTextRun(item);
        }
      }),
    );
    input.addEventListener(
      "input",
      guard((e) => {
        if (e.isComposing || item.composing) return;
        commitTextRun(item);
      }),
    );
    input.addEventListener(
      "blur",
      guard(() => {
        if (!item.composing) syncTextRuns();
      }),
    );
    row.append(label, input);
    ui.textRuns.append(row);
    textRunControls.push(item);
  });
}
function applySelection(what, picture) {
  mode = what;
  board = movie.board;
  selectedTrack = -2;
  ui.tracks.replaceChildren();
  board.machines.forEach((m, i) => {
    const label = m.name ? m.name + " · 状态机" : "状态机 " + (i + 1);
    const detail = m.unsupported ? "（" + unsupportedLabel(m.unsupported) + "，暂不可用）" : "";
    ui.tracks.append(option(label + detail, "m" + i, !!m.unsupported));
  });
  board.timelines.forEach((t, i) =>
    ui.tracks.append(option(t.name ? t.name + " · 时间线" : "时间线 " + (i + 1), "c" + i))
  );
  if (previewHasStaticOption(board)) {
    ui.tracks.append(option(board.nested_playing ? "嵌套画板" : "静态画板", "static"));
  }
  ui.tracks.value = what;
  ui.tracks.disabled = ui.tracks.length < 2;
  tracksPicker.sync();
  ui.size.textContent = Math.round(board.width) + " × " + Math.round(board.height);
  ui.shapes.textContent = board.shapes;
  ui.clips.textContent = board.timelines.length;
  ui.machines.textContent = board.machines.length;
  ui.autoRow.hidden = !(file.auto && movie.machine?.inputs.length);
  ui.automateLabel.textContent = movie.machine?.inputs[0]?.kind === "number"
    ? "自动扫频"
    : "自动触发输入";
  ui.auto.checked = !reduced && !ui.autoRow.hidden;
  autoClock = 0;
  ui.canvas.title = movie.machine?.listeners.length ? "点击画面中的交互控件" : "";
  ui.canvas.style.cursor = "";
  ui.canvas.setAttribute("aria-label", board.name || file.name);
  ui.mix.dataset.clips = "";
  hasBones = !!picture.bones?.length;
  if (!hasBones) showBones = false;
  syncBonesButton();
  pointerBridge.reset();
  clearEventLog();
  rebuildPanels();
  sizeCanvas();
  show(picture);
  refreshNote();
  setPlaying(!reduced && canPlay());
  announce("");
}
function rebuildPanels() {
  buildInputs();
  buildTextRuns();
  buildBindings();
  semanticPanel.reset();
}
function canPlay() {
  return mode !== "static" || !!board?.nested_playing;
}
function buildInputs() {
  ui.inputs.replaceChildren();
  movie.machine?.inputs.forEach((input, i) => {
    const row = document.createElement("div");
    row.className = "row";
    const label = document.createElement("label");
    const labelText = input.name || "输入 " + (i + 1);
    label.textContent = labelText;
    const control = document.createElement(input.kind === "trigger" ? "button" : "input");
    control.id = "param-" + i;
    label.htmlFor = control.id;
    if (input.kind === "trigger") {
      control.textContent = "触发";
      control.setAttribute("aria-label", "触发 " + labelText);
      control.addEventListener("click", guard(() => setInput(i, 1)));
    } else if (input.kind === "number" && input.range?.length === 2 && input.range[1] > input.range[0]) {
      const [min, max] = input.range;
      row.classList.add("slider");
      control.type = "range";
      control.min = String(min);
      control.max = String(max);
      control.step = "any";
      control.value = String(input.initial);
      const readout = document.createElement("output");
      readout.id = "readout-" + i;
      readout.setAttribute("for", control.id);
      row.append(label, readout, control);
      control.addEventListener("pointerdown", () => {
        ui.auto.checked = false;
      });
      control.addEventListener("input", guard(() => setInput(i, control.valueAsNumber)));
      ui.inputs.append(row);
      return;
    } else if (input.kind === "number") {
      control.type = "number";
      control.step = "any";
      control.value = String(input.initial);
      control.addEventListener(
        "change",
        guard(() => {
          if (!Number.isFinite(control.valueAsNumber)) {
            control.value = String(activePicture.inputs[i]);
            return;
          }
          setInput(i, control.valueAsNumber);
        }),
      );
    } else {
      control.type = "checkbox";
      control.setAttribute("role", "switch");
      control.addEventListener("change", guard(() => setInput(i, Number(control.checked))));
    }
    row.append(label, control);
    ui.inputs.append(row);
  });
}
function setInput(i, value) {
  ui.auto.checked = false;
  autoClock = 0;
  movie.input(i, value);
  const continuous = movie.machine?.inputs[i]?.kind === "number";
  if (!playing && !reduced && !continuous) setPlaying(true);
  show(reduced && !continuous ? movie.picture(1) : movie.picture());
}
const sceneInput = createSceneInputController({
  getMovie: () => movie,
  getProxy: () => ui.textProxy,
  onActiveChange(isActive) {
    ui.stage.classList.toggle("stage-focused", isActive);
    if (!isActive) ui.focusRing.hidden = true;
  },
  onRefresh({ kind, handled }) {
    if (!movie || !board) return;
    if (handled && (kind === "key" || kind === "text" || kind === "focus")) {
      ui.auto.checked = false;
      autoClock = 0;
    }
    show(movie.picture());
  },
});
const semanticPanel = createSemanticPanel({
  panel: ui.semanticsPanel,
  list: ui.semanticsList,
  getMovie: () => movie,
  guard,
  onAction() {
    if (!movie || !board) return;
    ui.auto.checked = false;
    autoClock = 0;
    show(movie.picture());
  },
});
function leaveScene() {
  sceneInput.reset({ clearSceneFocus: true });
  if (document.activeElement === ui.textProxy) {
    ui.textProxy.blur();
  }
}
function syncFocusRing() {
  if (!movie || !board || !sceneInput.isActive()) {
    ui.focusRing.hidden = true;
    return;
  }
  const bounds = movie.hasFocus() ? movie.focusBounds() : null;
  const rect = boardBoundsToStageRect(
    bounds,
    ui.stage.getBoundingClientRect(),
    board.width,
    board.height,
  );
  if (!rect) {
    ui.focusRing.hidden = true;
    return;
  }
  ui.focusRing.hidden = false;
  ui.focusRing.style.left = rect.left + "px";
  ui.focusRing.style.top = rect.top + "px";
  ui.focusRing.style.width = rect.width + "px";
  ui.focusRing.style.height = rect.height + "px";
}
function focusCanvasByPointer() {
  if (document.activeElement === ui.textProxy) return;
  enteringCanvasByPointer = true;
  try {
    ui.textProxy.focus({ preventScroll: true });
  } finally {
    enteringCanvasByPointer = false;
  }
}
function snapshotSceneFocus() {
  if (!movie || !board) return "";
  if (!movie.hasFocus()) return "none";
  const bounds = movie.focusBounds();
  return bounds ? bounds.join(",") : "focused";
}
ui.textProxy.addEventListener(
  "focus",
  guard(() => {
    const reverse = !enteringCanvasByPointer && lastTabNav.reverse && Date.now() - lastTabNav.at < 500;
    sceneInput.focus({ byPointer: enteringCanvasByPointer, reverse });
  }),
);
ui.textProxy.addEventListener("blur", guard(() => sceneInput.blur()));
ui.textProxy.addEventListener("keydown", guard((e) => { sceneInput.keydown(e); }));
ui.textProxy.addEventListener("keyup", guard((e) => { sceneInput.keyup(e); }));
ui.textProxy.addEventListener("compositionstart", guard(() => sceneInput.compositionstart()));
ui.textProxy.addEventListener("compositionend", guard((e) => { sceneInput.compositionend(e); }));
ui.textProxy.addEventListener("beforeinput", guard((e) => { sceneInput.beforeinput(e); }));
ui.textProxy.addEventListener("input", guard((e) => { sceneInput.input(e); }));
ui.canvas.addEventListener("mousedown", (e) => {
  if (e.button !== 0) return;
  // Why: <canvas> itself is non-focusable, so default mousedown would blur
  // #textProxy back to <body> right after pointerdown focuses it.
  e.preventDefault();
  focusCanvasByPointer();
});
const pointerBridge = createPointerBridge({
  getMovie: () => movie,
  getBoard: () => board,
  getRect: () => ui.canvas.getBoundingClientRect(),
  capture: (id) => ui.canvas.setPointerCapture(id),
  release: (id) => {
    if (ui.canvas.hasPointerCapture?.(id)) ui.canvas.releasePointerCapture(id);
  },
  onCursor(changed, pt) {
    if (changed) {
      ui.canvas.style.cursor = "pointer";
      return;
    }
    if (pt?.inside && movie?.machine?.listeners?.length && activePicture) {
      const targets = new Set(movie.machine.listeners.map((l) => l.target));
      ui.canvas.style.cursor = hit(ctx, activePicture, targets, pt.x, pt.y) >= 0 ? "pointer" : "";
    } else {
      ui.canvas.style.cursor = "";
    }
  },
  onAction(kind) {
    if (kind === "down" || kind === "up") {
      ui.auto.checked = false;
      if (!playing && !reduced) setPlaying(true);
    }
    show(reduced && kind === "up" ? movie.picture(1) : movie.picture());
  },
});
let pendingTouch = null;
function ownsTouch(event) {
  return Boolean(
    pendingTouch &&
    (event?.pointerId ?? 0) === pendingTouch.pointerId
  );
}
function focusTouchPointer(touch) {
  if (touch.primary) focusCanvasByPointer();
}
function touchMove(e) {
  const touch = pendingTouch;
  if (!touch || e.pointerId !== touch.pointerId) return;
  if (touch.committed) {
    pointerBridge.move(e);
    return;
  }
  const intent = touchIntent(touch.start, e);
  if (intent === "pending") return;
  if (intent === "vertical") {
    pendingTouch = null;
    return;
  }
  touch.committed = true;
  focusTouchPointer(touch);
  const before = snapshotSceneFocus();
  pointerBridge.down(touch.start);
  pointerBridge.move(e);
  if (movie && board && snapshotSceneFocus() !== before) show(movie.picture());
}
function touchUp(e) {
  const touch = pendingTouch;
  if (!touch || e.pointerId !== touch.pointerId) return;
  pendingTouch = null;
  if (!touch.committed) {
    if (!touchReleaseIsTap(touch.start, e)) {
      // A quick horizontal drag without an intermediate move still belongs to
      // the scene; a vertical pan stays native and unrecorded.
      if (touchIntent(touch.start, e) !== "horizontal") return;
      focusTouchPointer(touch);
      const before = snapshotSceneFocus();
      pointerBridge.down(touch.start);
      pointerBridge.move(e);
      pointerBridge.up(e);
      if (movie && board && snapshotSceneFocus() !== before) show(movie.picture());
      return;
    }
    focusTouchPointer(touch);
    const before = snapshotSceneFocus();
    pointerBridge.down(touch.start);
    pointerBridge.up(e);
    if (movie && board && snapshotSceneFocus() !== before) show(movie.picture());
    return;
  }
  const before = snapshotSceneFocus();
  pointerBridge.up(e);
  if (movie && board && snapshotSceneFocus() !== before) show(movie.picture());
}
ui.canvas.onpointermove = guard((e) => {
  if (e.pointerType === "touch") {
    touchMove(e);
    return;
  }
  pointerBridge.move(e);
});
ui.canvas.onpointerdown = guard((e) => {
  if (e.pointerType === "touch") {
    if (e.isPrimary !== false && (e.button === 0 || e.button === undefined)) {
      pendingTouch = {
        pointerId: e.pointerId ?? 0,
        start: e,
        committed: false,
        primary: e.isPrimary !== false,
      };
    }
    return;
  }
  if (e.isPrimary !== false && e.button === 0) focusCanvasByPointer();
  const before = snapshotSceneFocus();
  pointerBridge.down(e);
  if (movie && board && snapshotSceneFocus() !== before) {
    show(movie.picture());
  }
});
ui.canvas.onpointerup = guard((e) => {
  if (e.pointerType === "touch") {
    touchUp(e);
    return;
  }
  const before = snapshotSceneFocus();
  pointerBridge.up(e);
  if (movie && board && snapshotSceneFocus() !== before) {
    show(movie.picture());
  }
});
ui.canvas.onpointercancel = guard((e) => {
  if (e.pointerType === "touch") {
    if (!ownsTouch(e)) return;
    const touch = pendingTouch;
    pendingTouch = null;
    if (touch.committed) pointerBridge.cancel(e);
    return;
  }
  pointerBridge.cancel(e);
});
ui.canvas.onpointerleave = guard((e) => {
  if (e.pointerType === "touch") return;
  pointerBridge.leave();
});
ui.canvas.onlostpointercapture = guard((e) => {
  if (e.pointerType === "touch") {
    if (!ownsTouch(e)) return;
    const touch = pendingTouch;
    pendingTouch = null;
    if (touch.committed) pointerBridge.cancel(e);
    return;
  }
  if (e.buttons === 0) pointerBridge.reset();
});
ui.canvas.addEventListener(
  "wheel",
  guard((e) => {
    // Ordinary wheel/trackpad scrolls the page. Only the explicit modifier
    // gesture reaches a Rive board that actually accepts the scroll.
    if (!allowsBoardWheel(e) || !movie || !board) return;
    const mapped = wheelToBoardScroll(
      e,
      ui.canvas.getBoundingClientRect(),
      board.width,
      board.height,
    );
    if (!mapped) return;
    if (!movie.scroll(mapped.x, mapped.y, mapped.dx, mapped.dy)) return;
    e.preventDefault();
    // Preserve manual pause state and queued events: only redraw current pose.
    show(movie.picture());
  }),
  { passive: false },
);
function setPlaying(run) {
  playing = run && canPlay();
  lastTime = 0;
  ui.toggleIcon.setAttribute("href", playing ? "#pause" : "#play");
  ui.toggle.setAttribute("aria-label", playing ? "暂停" : "播放");
  ui.toggle.disabled = !canPlay();
}
function refreshView() {
  if (!board || !activePicture) return;
  sizeCanvas();
  renderCanvas();
  syncFocusRing();
}
function sizeCanvas() {
  const { width, height } = ui.stage.getBoundingClientRect();
  if (!(board?.width > 0 && board?.height > 0) || !(width > 0 && height > 0)) {
    ui.canvas.width = Math.max(1, Math.min(2800, Math.round(width || 300)));
    ui.canvas.height = Math.max(1, Math.min(2800, Math.round(height || 150)));
    return;
  }
  const ratio = Math.min(width / board.width, height / board.height);
  const scale = Math.min(
    ratio * Math.min(devicePixelRatio, 2),
    2800 / Math.max(board.width, board.height),
  );
  ui.canvas.width = Math.max(1, Math.round(board.width * scale));
  ui.canvas.height = Math.max(1, Math.round(board.height * scale));
}
function updateTimeline(index, rate) {
  if (selectedTrack === index && trackRate === rate) return;
  selectedTrack = index;
  trackRate = rate;
  track = board.timelines[index];
  const duration = track ? track.end_frame - track.start_frame : 0;
  ui.time.min = String(track?.start_frame ?? 0);
  ui.time.max = String(track?.end_frame ?? 1);
  for (const e of [ui.time, ui.prev, ui.next]) e.disabled = !duration || rate === 0;
  ui.diamonds.replaceChildren();
  const first = track?.tracks.find((x) => x.frames.length > 1);
  if (first && first.frames.length <= 45) {
    for (const t of first.frames) {
      if (t <= track.start_frame || t >= track.end_frame) continue;
      const dot = document.createElement("i");
      dot.style.left = (100 * (t - track.start_frame) / duration) + "%";
      ui.diamonds.append(dot);
    }
  }
}
function show(picture) {
  const reuse = inAnimationFrame && !showBones && sameFeatheredVectors(activePicture, picture);
  activePicture = picture;
  if (!hasBones && picture.bones?.length) {
    hasBones = true;
    syncBonesButton();
  }
  if (!reuse) renderCanvas();
  const lane = picture.clips.findIndex((i) => i >= 0);
  const at = picture.frames[lane] || 0;
  updateTimeline(picture.clips[lane] ?? -1, picture.rates[lane] ?? 0);
  const secs = track ? (at - track.start_frame) / track.fps : 0;
  const total = track ? (track.end_frame - track.start_frame) / track.fps : 0;
  const visibleFrame = Math.floor(at + 1e-5);
  ui.time.value = String(visibleFrame);
  ui.played.style.width = total ? (secs / total * 100) + "%" : "0";
  ui.stamp.innerHTML = secs.toFixed(2) + " <span>/ " + total.toFixed(2) + " s</span>";
  ui.frame.textContent = track
    ? visibleFrame + " / " + track.end_frame + " 帧"
    : board.nested_playing
    ? "嵌套"
    : "静态";
  picture.inputs.forEach((n, i) => {
    const ctl = get("param-" + i);
    if (ctl?.type === "checkbox") ctl.checked = !!n;
    if (ctl?.type === "number" && document.activeElement !== ctl) ctl.value = String(n);
    if (ctl?.type === "range") {
      ctl.value = String(n);
      get("readout-" + i).textContent = String(+n.toFixed(2));
    }
  });
  updateMix(picture.contributions);
  syncTextRuns();
  syncBindings();
  drainEvents();
  syncFocusRing();
  semanticPanel.sync({ inAnimationFrame });
}
function updateMix(sources) {
  ui.mixPanel.hidden = !sources.length;
  if (!sources.length) return;
  const signature = sources.map((s) => s.layer + "-" + s.clip).join(",");
  if (ui.mix.dataset.clips !== signature) {
    ui.mix.dataset.clips = signature;
    ui.mix.replaceChildren(...sources.map((source) => {
      const row = document.createElement("div");
      const name = board.timelines[source.clip].name || ("动画 " + (source.clip + 1));
      row.innerHTML = "<span></span><i></i><b></b>";
      row.firstChild.textContent = name;
      row.title = name;
      return row;
    }));
  }
  for (const [i, source] of sources.entries()) {
    const row = ui.mix.children[i], percent = Math.round(100 * source.weight);
    row.lastChild.textContent = percent + "%";
    row.children[1].style.setProperty("--amount", percent + "%");
  }
}
function seek(frame) {
  const seconds = seekSeconds(track, trackRate, frame);
  if (seconds === null) return;
  setPlaying(false);
  show(movie.picture(seconds, true));
}
function step(delta) {
  seek(Number(ui.time.value) + delta);
}
function loop(now) {
  requestAnimationFrame(loop);
  if (!playing || document.hidden) return;
  const elapsed = lastTime ? Math.min((now - lastTime) * .001, .15) * Number(ui.speed.value) : 0;
  lastTime = now;
  try {
    if (ui.auto.checked && !ui.autoRow.hidden) {
      autoClock += elapsed;
      const param = movie.machine.inputs[0];
      if (param.kind === "number" && param.range?.length === 2) {
        autoClock %= file.auto;
        const [lo, hi] = param.range;
        movie.input(0, (lo + hi) / 2 + (hi - lo) / 2 * Math.sin(Math.PI * 2 * autoClock / file.auto));
      } else if (autoClock >= file.auto) {
        autoClock %= file.auto;
        movie.input(0, param.kind === "trigger" ? 1 : 1 - activePicture.inputs[0]);
      }
    }
    inAnimationFrame = true;
    try {
      show(movie.picture(elapsed));
    } finally {
      inAnimationFrame = false;
    }
    if (ended()) setPlaying(false);
  } catch (e) {
    setPlaying(false);
    issue(e, "playback");
  }
}
function ended() {
  return !movie.machine && !board?.nested_playing && track?.loop_mode === 0 &&
    (track.speed < 0
      ? activePicture.frames[0] <= track.start_frame
      : activePicture.frames[0] >= track.end_frame);
}
function toggle() {
  if (!playing && ended()) seek(track.speed < 0 ? track.end_frame : track.start_frame);
  setPlaying(!playing);
}
ui.canvas.addEventListener("contextrestored", guard(renderCanvas));
ui.toggle.onclick = guard(toggle);
ui.time.oninput = guard(() => seek(Number(ui.time.value)));
ui.prev.onclick = guard(() => step(-1));
ui.next.onclick = guard(() => step(1));
ui.reset.onclick = guard(() => {
  const wasPlaying = playing;
  autoClock = 0;
  leaveScene();
  pointerBridge.reset();
  discardEvents();
  const first = select(movie, Number(ui.boards.value), mode);
  rebuildPanels();
  show(first);
  setPlaying(wasPlaying);
});
ui.vmReset.onclick = guard(() => {
  if (!movie) return;
  ui.auto.checked = false;
  autoClock = 0;
  movie.resetViewModel();
  show(movie.picture(0));
  syncBindings(true);
});
ui.eventsClear.onclick = clearEventLog;
ui.boards.onchange = guard(() => {
  leaveScene();
  discardEvents();
  const index = Number(ui.boards.value), first = firstMode(movie.info.boards[index]);
  applySelection(first, select(movie, index, first));
});
ui.tracks.onchange = guard(() => {
  leaveScene();
  discardEvents();
  const what = ui.tracks.value;
  applySelection(what, select(movie, Number(ui.boards.value), what));
});
ui.enlarge.onclick = () => {
  const expanded = ui.viewer.classList.toggle("expanded");
  const label = expanded ? "退出放大" : "放大预览";
  ui.enlarge.setAttribute("aria-label", label);
  ui.enlarge.title = label;
  refreshView();
};
ui.bonesToggle.onclick = () => {
  if (!hasBones) return;
  showBones = !showBones;
  syncBonesButton();
  if (board && activePicture) renderCanvas();
};
ui.dismiss.onclick = () => announce("");
ui.auto.onchange = () => {
  autoClock = 0;
  if (ui.auto.checked) setPlaying(true);
};
ui.download.setAttribute("aria-label", "下载 .riv 原文件");
ui.download.onclick = () => {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(new Blob([file.bytes], { type: "application/octet-stream" }));
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 5000);
};
async function pick(f) {
  if (!f) return;
  const n = ++requestNumber;
  try {
    if (f.size > MAX_FILE_BYTES) throw Error("文件超过 16 MiB 上限。");
    const bytes = new Uint8Array(await f.arrayBuffer());
    if (n === requestNumber) open({ bytes, name: f.name });
  } catch (e) {
    if (n === requestNumber) issue(e, "load");
  }
}
ui.upload.onclick = () => ui.picker.click();
ui.picker.onchange = () => {
  pick(ui.picker.files[0]);
  ui.picker.value = "";
};
window.addEventListener("dragover", (e) => {
  e.preventDefault();
  if (e.dataTransfer.types.includes("Files")) ui.drop.hidden = false;
});
window.addEventListener("dragleave", (e) => {
  if (!e.relatedTarget) ui.drop.hidden = true;
});
window.addEventListener("drop", (e) => {
  e.preventDefault();
  ui.drop.hidden = true;
  pick(e.dataTransfer.files[0]);
});
window.addEventListener("pagehide", (event) => {
  if (event.persisted) return;
  activeFonts?.dispose();
  movie?.dispose();
});
window.addEventListener("blur", guard(() => {
  if (sceneInput.isActive()) sceneInput.blur();
}));
window.addEventListener(
  "keydown",
  (e) => {
    if (e.key === "Tab") {
      lastTabNav = { reverse: Boolean(e.shiftKey), at: Date.now() };
    }
  },
  true,
);
window.addEventListener(
  "keydown",
  guard((e) => {
    const action = resolveGlobalShortcut(e, {
      sceneProxy: ui.textProxy,
      sceneFocused: sceneInput.hasSceneFocus(),
      isExpanded: ui.viewer.classList.contains("expanded"),
      isComposing: sceneInput.isComposing(),
    });
    if (action === "exit-expand") {
      e.preventDefault();
      ui.enlarge.click();
    } else if (action === "toggle-play") {
      e.preventDefault();
      toggle();
    } else if (action === "step-prev") {
      e.preventDefault();
      step(-1);
    } else if (action === "step-next") {
      e.preventDefault();
      step(1);
    }
  }),
);
new ResizeObserver(refreshView).observe(ui.stage);
document.addEventListener("visibilitychange", () => {
  lastTime = 0;
});
guard(() => {
  library();
  open(examples[0]);
  requestAnimationFrame(loop);
}, "load")();
