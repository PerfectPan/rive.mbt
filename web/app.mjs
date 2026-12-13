import { MAX_FILE_BYTES, Movie, seekSeconds } from "./runtime.mjs";
import { drawBones, drawFrame, hit } from "./canvas.mjs";
import { prepareFonts } from "./text.mjs";
import koi from "../examples/koi.riv";
import airship from "../examples/airship.riv";
import orbit from "../examples/orbit.riv";
import radio from "../examples/radio.riv";
import signal from "../examples/signal.riv";

const examples = [
  { title: "锦鲤游弋", name: "koi.riv", bytes: koi },
  { title: "调频电台", name: "radio.riv", bytes: radio, auto: 8 },
  { title: "飞艇巡航", name: "airship.riv", bytes: airship, auto: 5 },
  { title: "环星轨道", name: "orbit.riv", bytes: orbit },
  { title: "脉冲开关", name: "signal.riv", bytes: signal, auto: 1.6 },
];
const get = (id) => document.getElementById(id);
const ui = Object.fromEntries(Array.from(document.querySelectorAll("[id]"), (e) => [e.id, e]));
const ctx = ui.canvas.getContext("2d");
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const choices = ui.samples.children;
let file, movie, board, track, mode, activePicture, activeFonts = null, playing = false, requestNumber = 0;
let lastTime = 0, autoClock = 0, selectedTrack = -2, trackRate = 0;
let showBones = false, hasBones = false;

function renderCanvas() {
  if (!board || !activePicture) return;
  drawFrame(ctx, board, activePicture, activeFonts);
  if (showBones && activePicture.bones?.length) {
    drawBones(ctx, board, activePicture.bones);
  }
}
function refreshNote() {
  if (!board || !activePicture) return;
  const picture = activePicture;
  const warnings = [
    ...new Set([...board.warnings, ...board.machines.map((m) => m.unsupported).filter(Boolean), ...(activeFonts?.warnings ?? [])]),
  ];
  const issues = movie?.imageIssues() ?? [];
  const missing = issues.filter((i) => i.state === "missing").length;
  const broken = issues.filter((i) => i.state === "error").length;
  const parts = [];
  if (!picture.draws.length) parts.push("这个画板没有可显示的图形。");
  if (warnings.length) {
    parts.push(
      "预览已跳过部分功能 · " + warnings.slice(0, 4).join("、") + (warnings.length > 4 ? " 等" : ""),
    );
  }
  if (missing || broken) {
    const detail = [];
    if (missing) detail.push("缺少 " + missing + " 张外置图片（离线不联网）");
    if (broken) detail.push(broken + " 张图片损坏或超限");
    parts.push("图片资源异常 · " + detail.join("，"));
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
function issue(error) {
  const raw = String(error.message || error).replace(/^Failure: .*FAILED: /, "");
  const text = raw.includes("header magic")
    ? "文件头不正确，请选择 Rive 导出的 .riv 文件。"
    : raw.includes("unsupported RIVE major")
    ? "仅支持 Rive 7.x 文件，请检查导出版本。"
    : raw.includes("unexpected EOF")
    ? "文件在读取时提前结束，请确认文件完整。"
    : raw;
  announce("无法预览 · " + text);
}
function guard(fn) {
  return (...args) => {
    try {
      fn(...args);
    } catch (e) {
      issue(e);
    }
  };
}
function option(text, value, disabled = false) {
  const o = new Option(text, String(value));
  o.disabled = disabled;
  return o;
}
function firstMode(b) {
  const preferred = b.machines[b.default_machine];
  const i = preferred && !preferred.unsupported
    ? b.default_machine
    : b.machines.findIndex((m) => !m.unsupported);
  return i >= 0 ? "m" + i : b.timelines.length ? "c0" : "static";
}
function select(doc, artboard, what) {
  const n = Number(what.slice(1));
  doc.select(artboard, what.startsWith("c") ? n : -1, what.startsWith("m") ? n : -1);
  return doc.picture();
}
function library() {
  examples.forEach((entry) => {
    const doc = new Movie(entry.bytes);
    const frame = select(doc, 0, firstMode(doc.info.boards[0]));
    const button = document.createElement("button");
    button.className = "example";
    button.title = entry.name;
    button.innerHTML =
      '<canvas aria-hidden="true" width="240" height="150"></canvas><span><strong></strong><small></small></span><svg aria-hidden="true"><use href="#tick"/></svg>';
    button.querySelector("strong").textContent = entry.title;
    button.querySelector("small").textContent = entry.name;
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
      }),
    );
    ui.samples.append(button);
  });
}
function open(entry) {
  // Validate a replacement first. A failed drop keeps the previous animation live.
  const next = new Movie(entry.bytes);
  const first = firstMode(next.info.boards[0]);
  const picture = select(next, 0, first);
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
  Array.from(choices).forEach((btn, i) =>
    btn.setAttribute("aria-pressed", String(examples[i] === entry))
  );
  applySelection(first, picture);
}
function buildTextRuns() {
  const runs = board?.text_runs ?? [];
  ui.textRuns.replaceChildren();
  ui.textRunsPanel.hidden = runs.length === 0;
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
    input.value = run.text;
    label.htmlFor = input.id;
    input.addEventListener(
      "input",
      guard(() => {
        if (movie.setTextRunById(run.id, input.value)) {
          show(movie.picture());
        }
      }),
    );
    row.append(label, input);
    ui.textRuns.append(row);
  });
}
function applySelection(what, picture) {
  mode = what;
  board = movie.board;
  selectedTrack = -2;
  ui.tracks.replaceChildren();
  board.machines.forEach((m, i) => {
    const label = (m.name || "状态机 " + (i + 1)) + " · 状态机";
    ui.tracks.append(option(label + (m.unsupported ? "（暂不支持）" : ""), "m" + i, !!m.unsupported));
  });
  board.timelines.forEach((t, i) =>
    ui.tracks.append(option((t.name || "动画 " + (i + 1)) + " · 时间线", "c" + i))
  );
  if (!board.timelines.length) {
    ui.tracks.append(option(board.nested_playing ? "嵌套画板" : "静态画板", "static"));
  }
  ui.tracks.value = what;
  ui.tracks.disabled = ui.tracks.length < 2;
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
  ui.canvas.title = movie.machine?.listeners.length ? "点击画面中的交互图形" : "";
  ui.canvas.style.cursor = "";
  ui.canvas.setAttribute("aria-label", board.name || file.name);
  ui.mix.dataset.clips = "";
  hasBones = !!picture.bones?.length;
  if (!hasBones) showBones = false;
  syncBonesButton();
  buildInputs();
  buildTextRuns();
  sizeCanvas();
  show(picture);
  refreshNote();
  setPlaying(!reduced && canPlay());
  announce("");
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
    label.textContent = input.name || "输入 " + (i + 1);
    const control = document.createElement(input.kind === "trigger" ? "button" : "input");
    control.id = "param-" + i;
    label.htmlFor = control.id;
    if (input.kind === "trigger") {
      control.textContent = "触发";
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
function targetAt(e) {
  if (!movie?.machine?.listeners.length) return -1;
  if (!(board?.width > 0 && board?.height > 0)) return -1;
  const bounds = ui.canvas.getBoundingClientRect();
  if (!(bounds.width > 0 && bounds.height > 0)) return -1;
  const k = Math.min(bounds.width / board.width, bounds.height / board.height);
  if (!Number.isFinite(k) || k <= 0) return -1;
  const x = (e.clientX - bounds.left - bounds.width * .5) / k + board.width * .5;
  const y = (e.clientY - bounds.top - bounds.height * .5) / k + board.height * .5;
  if (x < 0 || x > board.width || y < 0 || y > board.height) return -1;
  const targets = new Set(movie.machine.listeners.map((l) => l.target));
  return hit(ctx, activePicture, targets, x, y);
}
let pressed = -1;
function dispatch(target, event) {
  if (target < 0 || !movie.pointer(target, event)) return;
  ui.auto.checked = false;
  if (!playing && !reduced) setPlaying(true);
  show(reduced ? movie.picture(1) : movie.picture());
}
ui.canvas.onpointermove = (e) => {
  ui.canvas.style.cursor = targetAt(e) >= 0 ? "pointer" : "";
};
ui.canvas.onpointerdown = guard((e) => {
  if (e.button !== 0 || !e.isPrimary) return;
  pressed = targetAt(e);
  if (pressed >= 0) ui.canvas.setPointerCapture(e.pointerId);
  dispatch(pressed, 2);
});
ui.canvas.onpointerup = guard((e) => {
  if (!e.isPrimary || e.button !== 0) return;
  const target = targetAt(e);
  dispatch(target, 3);
  if (target === pressed) dispatch(target, 6);
  pressed = -1;
});
ui.canvas.onpointercancel = () => {
  pressed = -1;
};
function setPlaying(run) {
  playing = run && canPlay();
  lastTime = 0;
  ui.toggleIcon.setAttribute("href", playing ? "#pause" : "#play");
  ui.toggle.setAttribute("aria-label", playing ? "暂停" : "播放");
  ui.toggle.disabled = !canPlay();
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
  activePicture = picture;
  if (!hasBones && picture.bones?.length) {
    hasBones = true;
    syncBonesButton();
  }
  renderCanvas();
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
    show(movie.picture(elapsed));
    if (ended()) setPlaying(false);
  } catch (e) {
    setPlaying(false);
    issue(e);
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
ui.toggle.onclick = guard(toggle);
ui.time.oninput = guard(() => seek(Number(ui.time.value)));
ui.prev.onclick = guard(() => step(-1));
ui.next.onclick = guard(() => step(1));
ui.reset.onclick = guard(() => {
  const wasPlaying = playing;
  autoClock = 0;
  const first = select(movie, Number(ui.boards.value), mode);
  buildInputs();
  buildTextRuns();
  show(first);
  setPlaying(wasPlaying);
});
ui.boards.onchange = guard(() => {
  const index = Number(ui.boards.value), first = firstMode(movie.info.boards[index]);
  applySelection(first, select(movie, index, first));
});
ui.tracks.onchange = guard(() => {
  const what = ui.tracks.value;
  applySelection(what, select(movie, Number(ui.boards.value), what));
});
ui.enlarge.onclick = () => {
  const expanded = ui.viewer.classList.toggle("expanded");
  const label = expanded ? "退出放大" : "放大预览";
  ui.enlarge.setAttribute("aria-label", label);
  ui.enlarge.title = label;
  if (board && activePicture) {
    sizeCanvas();
    renderCanvas();
  }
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
ui.download.setAttribute("aria-label", "下载源文件");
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
    if (f.size > MAX_FILE_BYTES) throw Error("文件不能超过 16 MiB。");
    const bytes = new Uint8Array(await f.arrayBuffer());
    if (n === requestNumber) open({ bytes, name: f.name });
  } catch (e) {
    if (n === requestNumber) issue(e);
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
window.addEventListener(
  "keydown",
  guard((e) => {
    if (e.key === "Escape" && ui.viewer.classList.contains("expanded")) ui.enlarge.click();
    if (e.target.closest("input,select,button") || e.altKey || e.metaKey || e.ctrlKey) return;
    if (e.key === " ") {
      e.preventDefault();
      toggle();
    }
    if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
      e.preventDefault();
      step(e.key === "ArrowLeft" ? -1 : 1);
    }
  }),
);
new ResizeObserver(() => {
  if (board && activePicture) {
    sizeCanvas();
    renderCanvas();
  }
}).observe(ui.stage);
document.addEventListener("visibilitychange", () => {
  lastTime = 0;
});
guard(() => {
  library();
  open(examples[0]);
  requestAnimationFrame(loop);
})();
