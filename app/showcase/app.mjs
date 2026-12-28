import { copy, applyLanguage } from "./copy.mjs";

const MODE_INDEX = { Dawn: 0, Day: 1, Night: 2 };
const MODE_ORDER = ["Dawn", "Day", "Night"];

export function modeIndex(value) {
  return Object.prototype.hasOwnProperty.call(MODE_INDEX, value) ? MODE_INDEX[value] : -1;
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

function initShowcase() {
  const params = new URLSearchParams(window.location.search);
  const data = JSON.parse(document.getElementById("showcase-data").textContent);
  const { sample, evidence, routes, radioBase64 } = data;
  const initialMode = sample.initialMode || "Dawn";
  const initialIndex = modeIndex(initialMode) >= 0 ? modeIndex(initialMode) : 0;
  const motionQuery = window.matchMedia("(prefers-reduced-motion: reduce)");
  const compactQuery = window.matchMedia("(max-width: 1020px)");

  const state = {
    lang: params.get("lang") === "en" ? "en" : "zh",
    forceCanvas: params.get("scene") === "canvas",
    systemReduced: motionQuery.matches,
    userReduced: false,
    userPaused: false,
    sceneVisible: true,
    heroVisible: true,
    tabVisible: !document.hidden,
    riveStage: null,
    riveReady: false,
    riveState: null,
    riveFatal: false,
    riveNotice: null,
    sceneView: null,
    sceneKind: "idle",
    sceneToken: 0,
    currentMode: initialMode,
    sceneMode: initialIndex,
    noteKey: "stage.note",
    pointer: { x: 0, y: 0 },
    copyFeedbackKey: null,
    radio: null,
    radioFailed: false,
    radioClosed: false,
    radioToken: 0,
  };

  const $ = id => document.getElementById(id);
  const els = {
    stage: $("stage"),
    sceneCanvas: $("scene-canvas"),
    fallbackNote: $("fallback-note"),
    rivePanel: $("rive-panel"),
    riveCanvas: $("rive-canvas"),
    riveStatus: $("rive-status"),
    riveAlert: $("rive-alert"),
    modeTabs: $("mode-tabs"),
    riveControls: document.querySelector("#rive-panel .rive-controls"),
    rivePlay: $("rive-play"),
    motionToggle: $("motion-toggle"),
    langToggle: $("lang-toggle"),
    heroModes: $("hero-modes"),
    hero: $("hero"),
    compareCommand: $("compare-command"),
    compareExit: $("compare-exit"),
    compareStep: $("compare-step"),
    compareLeft: $("compare-left"),
    compareRight: $("compare-right"),
    compareReduced: $("compare-reduced"),
    compareRepro: $("compare-repro"),
    compareOutput: $("compare-output"),
    regressionSteps: $("regression-steps"),
    regressionTimeline: $("regression-timeline"),
    regressionOutput: $("regression-output"),
    traceLink: $("trace-link"),
    replayLink: $("replay-link"),
    aotCommand: $("aot-command"),
    aotSource: $("aot-source"),
    aotModuleBytes: $("aot-module-bytes"),
    aotPageBytes: $("aot-page-bytes"),
    aotOpen: $("aot-open"),
    aotDownload: $("aot-download"),
    aotFrame: $("aot-frame"),
    installCommand: $("install-command"),
    copyInstall: $("copy-install"),
    copyFeedback: $("copy-feedback"),
    radioCanvas: $("radio-canvas"),
    radioInput: $("radio-frequency"),
    radioReadout: $("radio-readout"),
    radioCodeValue: $("radio-code-value"),
    radioFallback: $("radio-fallback"),
  };

  function t(key) {
    const table = copy[state.lang] || copy.zh;
    return Object.prototype.hasOwnProperty.call(table, key) ? table[key] : key;
  }

  function formatTemplate(key, values) {
    let text = t(key);
    for (const [name, value] of Object.entries(values)) {
      text = text.split(`{${name}}`).join(String(value));
    }
    return text;
  }

  function effectiveReduced() {
    return state.systemReduced || state.userReduced;
  }

  function modeLabel(value) {
    const mode = sample.modes.find(entry => entry.value === value);
    if (!mode) return String(value ?? "—");
    return mode.label[state.lang] || mode.label.zh;
  }

  function formatBytes(value) {
    const number = new Intl.NumberFormat(state.lang === "en" ? "en-US" : "zh-CN").format(value);
    return t("unit.bytes").split("{n}").join(number);
  }

  function formatCompareValue(value) {
    if (Array.isArray(value)) {
      return value.length ? value.join(", ") : t("evidence.compare.noEvents");
    }
    return String(value);
  }

  function setNote(key) {
    state.noteKey = key;
    els.fallbackNote.textContent = t(key);
  }

  function applyRoutes() {
    for (const link of document.querySelectorAll("[data-route]")) {
      const key = link.getAttribute("data-route");
      if (routes[key]) link.setAttribute("href", routes[key]);
    }
  }

  function renderEvidence() {
    const { comparison, regression, aot } = evidence;
    const report = comparison.report;
    const first = report.first;
    els.compareCommand.textContent = comparison.command;
    els.compareExit.textContent = String(comparison.exitCode);
    if (first) {
      els.compareStep.textContent = formatTemplate("evidence.compare.step", {
        index: first.index,
        op: first.op,
      });
      els.compareLeft.textContent = formatCompareValue(first.left);
      els.compareRight.textContent = formatCompareValue(first.right);
    } else {
      els.compareStep.textContent = "—";
      els.compareLeft.textContent = "—";
      els.compareRight.textContent = "—";
    }
    const reducedSteps = report.reduced && report.reduced.trace ? report.reduced.trace.steps : null;
    if (reducedSteps) {
      els.compareReduced.textContent = formatTemplate("evidence.compare.reduced", { n: reducedSteps.length });
      els.compareRepro.textContent = reducedSteps.map(step => JSON.stringify(step)).join("\n") || "—";
    } else {
      els.compareReduced.textContent = "";
      els.compareRepro.textContent = "—";
    }
    els.compareOutput.textContent = JSON.stringify(report, null, 2);

    const trace = regression.trace;
    els.traceLink.setAttribute("href", regression.traceUrl);
    els.replayLink.setAttribute("href", regression.replayUrl);
    els.regressionSteps.textContent = formatTemplate("evidence.regression.stepCount", { n: trace.steps.length });
    els.regressionTimeline.replaceChildren();
    for (const step of trace.steps) {
      const item = document.createElement("li");
      const code = document.createElement("code");
      code.textContent = String(step.op);
      item.append(code);
      els.regressionTimeline.append(item);
    }
    els.regressionOutput.textContent = JSON.stringify(trace, null, 2);

    const pageUrl = aot.pageUrl || routes.aot;
    els.aotCommand.textContent = aot.command;
    els.aotSource.textContent = aot.source;
    els.aotModuleBytes.textContent = formatBytes(aot.moduleBytes);
    els.aotPageBytes.textContent = formatBytes(aot.pageBytes);
    els.aotOpen.setAttribute("href", pageUrl);
    els.aotDownload.setAttribute("href", aot.moduleUrl);
    if (els.aotFrame.getAttribute("src") !== pageUrl) els.aotFrame.setAttribute("src", pageUrl);
  }

  function renderStatus() {
    if (state.riveFatal) {
      els.riveStatus.textContent = t("rive.status.failed");
      return;
    }
    if (!state.riveReady || !state.riveState) {
      els.riveStatus.textContent = t("rive.status.loading");
      return;
    }
    const observed = state.riveState;
    const mode = modeLabel(observed.mode);
    const key = effectiveReduced()
      ? "rive.status.reduced"
      : observed.playing
      ? "rive.status.playing"
      : "rive.status.paused";
    els.riveStatus.textContent = formatTemplate(key, { mode });
  }

  function renderAlerts() {
    if (state.riveFatal) {
      els.riveAlert.hidden = false;
      els.riveAlert.textContent = t("rive.alert.failed");
    } else if (state.riveNotice) {
      els.riveAlert.hidden = false;
      els.riveAlert.textContent = t(state.riveNotice);
    } else {
      els.riveAlert.hidden = true;
      els.riveAlert.textContent = "";
    }
  }

  function updateRiveControls() {
    for (const button of els.modeTabs.querySelectorAll("[data-mode-value]")) {
      button.disabled = !state.riveReady;
      button.setAttribute(
        "aria-pressed",
        String(state.riveReady && button.getAttribute("data-mode-value") === state.currentMode),
      );
    }
    els.heroModes.disabled = !state.riveReady;
    const reduced = effectiveReduced();
    els.rivePlay.disabled = !state.riveReady || reduced;
    els.rivePlay.setAttribute("aria-pressed", String(state.riveReady && !reduced && !state.userPaused));
    let key = "rive.play.loading";
    if (state.riveFatal) key = "rive.play.unavailable";
    else if (state.riveReady) {
      if (reduced) key = "rive.play.reduced";
      else key = state.userPaused ? "rive.resume" : "rive.pause";
    }
    els.rivePlay.textContent = t(key);
    els.rivePlay.setAttribute("aria-label", t(key));
  }

  function updateMotionControl() {
    els.motionToggle.setAttribute("aria-pressed", String(effectiveReduced()));
    els.motionToggle.disabled = state.systemReduced;
    els.motionToggle.title = state.systemReduced ? t("motion.system") : "";
  }

  function updateCopyFeedback() {
    els.copyFeedback.textContent = state.copyFeedbackKey ? t(state.copyFeedbackKey) : "";
  }

  function updateRadioReadout(value) {
    const text = Number(value).toFixed(1);
    els.radioReadout.textContent = `${text} MHz`;
    els.radioCodeValue.textContent = text;
  }

  function failRadio() {
    const radio = state.radio;
    state.radio = null;
    state.radioFailed = true;
    els.radioInput.disabled = true;
    els.radioCanvas.hidden = true;
    els.radioFallback.hidden = false;
    els.radioFallback.textContent = t("runtime.radio.failed");
    radio?.dispose();
  }

  async function mountRadio() {
    if (!radioBase64) {
      failRadio();
      return;
    }
    const token = ++state.radioToken;
    let radio = null;
    try {
      const { createRadio } = await import("./radio.mjs");
      if (state.radioClosed || token !== state.radioToken) return;
      radio = createRadio(els.radioCanvas, radioBase64);
      radio.tune(93);
      if (state.radioClosed || token !== state.radioToken) {
        radio.dispose();
        return;
      }
      state.radio = radio;
      els.radioInput.disabled = false;
      updateRadioReadout(93);
    } catch {
      failRadio();
      radio?.dispose();
    }
  }

  function renderRadioFallback() {
    if (state.radioFailed) els.radioFallback.textContent = t("runtime.radio.failed");
  }

  function renderAll() {
    applyLanguage(document.documentElement, state.lang);
    renderStatus();
    setNote(state.noteKey);
    renderAlerts();
    renderEvidence();
    updateRiveControls();
    updateMotionControl();
    updateCopyFeedback();
    renderRadioFallback();
  }

  function applyMotionState() {
    const reduced = effectiveReduced();
    if (state.sceneView) {
      state.sceneView.setReduced(reduced);
      state.sceneView.setPaused(!state.sceneVisible || !state.tabVisible);
    }
    if (state.riveStage) {
      state.riveStage.setReduced(reduced);
      state.riveStage.setPaused(state.userPaused);
      state.riveStage.setActive(state.heroVisible && state.tabVisible);
    }
    updateMotionControl();
    updateRiveControls();
    renderStatus();
  }

  function handleRiveState(next) {
    state.riveState = next;
    state.riveReady = Boolean(next.ready);
    if (next.mode) state.currentMode = String(next.mode);
    state.riveNotice = null;
    if (state.riveReady) state.riveFatal = false;
    const index = modeIndex(state.currentMode);
    if (index >= 0 && state.sceneMode !== index) {
      state.sceneMode = index;
      state.sceneView?.setMode(index, { immediate: effectiveReduced() });
    }
    renderAlerts();
    updateRiveControls();
    renderStatus();
  }

  function failRive() {
    state.riveReady = false;
    state.riveState = null;
    state.riveFatal = true;
    renderAlerts();
    updateRiveControls();
    renderStatus();
  }

  function handleRiveStatus(status) {
    if (status.state === "error") failRive();
  }

  async function mountRive() {
    try {
      const { createRiveStage } = await import("./rive-stage.mjs");
      const stage = await createRiveStage({
        canvas: els.riveCanvas,
        sample,
        initialMode: state.currentMode,
        reduced: effectiveReduced(),
        paused: state.userPaused,
        onState: handleRiveState,
        onStatus: handleRiveStatus,
      });
      if (state.riveFatal) {
        stage.dispose();
        return;
      }
      state.riveStage = stage;
      applyMotionState();
    } catch {
      failRive();
    }
  }

  async function requestMode(value) {
    if (!state.riveReady || !state.riveStage || !value) return;
    try {
      const changed = await state.riveStage.setMode(value);
      state.riveNotice = changed === false ? "rive.alert.action" : null;
    } catch {
      state.riveNotice = "rive.alert.action";
    }
    renderAlerts();
  }

  function replaceSceneCanvas() {
    const previous = els.sceneCanvas;
    const fresh = document.createElement("canvas");
    for (const name of ["id", "width", "height", "role", "aria-label", "data-copy-aria-label"]) {
      const value = previous.getAttribute(name);
      if (value !== null) fresh.setAttribute(name, value);
    }
    previous.replaceWith(fresh);
    els.sceneCanvas = fresh;
  }

  function failScene(token) {
    if (token !== state.sceneToken) return;
    state.sceneView?.dispose();
    state.sceneView = null;
    state.sceneKind = "failed";
    els.stage.classList.remove("is-live");
    els.stage.dataset.renderer = "poster";
    setNote("stage.note.failed");
  }

  function attachScene(view, kind, token, noteKey) {
    if (token !== state.sceneToken) {
      view.dispose();
      return;
    }
    const old = state.sceneView;
    state.sceneView = view;
    state.sceneKind = kind;
    if (old && old !== view) old.dispose();
    view.setReduced(effectiveReduced());
    view.setMode(state.sceneMode, { immediate: true });
    view.setPaused(!state.sceneVisible || !state.tabVisible);
    view.setPointer(state.pointer.x, state.pointer.y);
    view.resize();
    els.stage.classList.add("is-live");
    els.stage.dataset.renderer = kind;
    setNote(noteKey);
  }

  function onSceneStatus(token, status) {
    if (token !== state.sceneToken) return;
    if (status.state === "ready") {
      els.stage.classList.add("is-live");
      return;
    }
    if (status.state !== "lost" && status.state !== "error") return;
    if (state.sceneKind === "webgl2") {
      const old = state.sceneView;
      state.sceneView = null;
      state.sceneKind = "replacing";
      els.stage.classList.remove("is-live");
      old?.dispose();
      replaceSceneCanvas();
      startScene(true, "stage.note.lost");
    } else if (state.sceneKind === "canvas2d") {
      failScene(token);
    }
  }

  async function startScene(forceCanvas, canvasNoteKey) {
    const token = ++state.sceneToken;
    state.sceneKind = forceCanvas ? "pending-canvas" : "pending-webgl";
    const options = {
      canvas: els.sceneCanvas,
      mode: state.sceneMode,
      reduced: effectiveReduced(),
      onStatus: status => onSceneStatus(token, status),
    };
    if (!forceCanvas) {
      try {
        const { createWebGLScene } = await import("./scene-webgl.mjs");
        if (token !== state.sceneToken) return;
        const view = createWebGLScene(options);
        attachScene(view, "webgl2", token, "stage.note");
        return;
      } catch {
        if (token !== state.sceneToken) return;
        replaceSceneCanvas();
      }
    }
    try {
      const { createCanvasScene } = await import("./scene-canvas.mjs");
      if (token !== state.sceneToken) return;
      const view = createCanvasScene({
        canvas: els.sceneCanvas,
        mode: state.sceneMode,
        reduced: effectiveReduced(),
        onStatus: status => onSceneStatus(token, status),
      });
      attachScene(view, "canvas2d", token, canvasNoteKey);
    } catch {
      failScene(token);
    }
  }

  function updatePointer(x, y) {
    state.pointer.x = clamp(x, -1, 1);
    state.pointer.y = clamp(y, -1, 1);
    state.sceneView?.setPointer(state.pointer.x, state.pointer.y);
  }

  function setLanguage(lang) {
    state.lang = lang === "en" ? "en" : "zh";
    const url = new URL(window.location.href);
    if (state.lang === "en") url.searchParams.set("lang", "en");
    else url.searchParams.delete("lang");
    window.history.replaceState(null, "", url.pathname + url.search + url.hash);
    renderAll();
  }

  async function copyInstall() {
    const text = els.installCommand.textContent.trim();
    let ok = false;
    try {
      await navigator.clipboard.writeText(text);
      ok = true;
    } catch {
      const range = document.createRange();
      range.selectNodeContents(els.installCommand);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      ok = document.execCommand("copy");
      selection.removeAllRanges();
    }
    state.copyFeedbackKey = ok ? "install.copied" : "install.copyFail";
    updateCopyFeedback();
  }

  function handleHeroModes() {
    if (!state.riveReady || !state.riveStage) return;
    const index = MODE_ORDER.indexOf(state.currentMode);
    const next = MODE_ORDER[(index >= 0 ? index + 1 : 0) % MODE_ORDER.length];
    requestMode(next);
  }

  function layoutModeTabs() {
    if (compactQuery.matches) els.stage.append(els.modeTabs);
    else els.rivePanel.insertBefore(els.modeTabs, els.riveControls);
  }

  function bindEvents() {
    els.modeTabs.addEventListener("click", event => {
      const button = event.target.closest("button[data-mode-value]");
      if (!button || button.disabled) return;
      requestMode(button.getAttribute("data-mode-value"));
    });
    els.rivePlay.addEventListener("click", () => {
      if (!state.riveReady || !state.riveStage) return;
      state.userPaused = !state.userPaused;
      applyMotionState();
    });
    els.motionToggle.addEventListener("click", () => {
      if (state.systemReduced) return;
      state.userReduced = !state.userReduced;
      applyMotionState();
    });
    els.langToggle.addEventListener("click", () => {
      setLanguage(state.lang === "zh" ? "en" : "zh");
    });
    els.heroModes.addEventListener("click", handleHeroModes);
    els.copyInstall.addEventListener("click", copyInstall);
    els.radioInput.addEventListener("input", () => {
      if (!state.radio) return;
      const value = Number(els.radioInput.value);
      if (!Number.isFinite(value)) return;
      try {
        state.radio.tune(value);
        updateRadioReadout(value);
      } catch {
        failRadio();
      }
    });
    els.stage.addEventListener("pointermove", event => {
      if (event.pointerType === "touch") return;
      const rect = els.stage.getBoundingClientRect();
      if (!rect.width || !rect.height) return;
      updatePointer(
        ((event.clientX - rect.left) / rect.width) * 2 - 1,
        ((event.clientY - rect.top) / rect.height) * 2 - 1,
      );
    }, { passive: true });
    els.stage.addEventListener("pointerleave", () => updatePointer(0, 0));
    let resizeFrame = 0;
    window.addEventListener("resize", () => {
      cancelAnimationFrame(resizeFrame);
      resizeFrame = requestAnimationFrame(() => {
        resizeFrame = 0;
        state.sceneView?.resize();
      });
    }, { passive: true });
    window.addEventListener("pagehide", event => {
      if (event.persisted) return;
      state.sceneView?.dispose();
      state.riveStage?.dispose();
      state.radioClosed = true;
      state.radio?.dispose();
      state.sceneView = null;
      state.riveStage = null;
      state.radio = null;
    });
    window.addEventListener("pageshow", event => {
      if (!event.persisted) return;
      state.sceneVisible = true;
      state.heroVisible = true;
      state.tabVisible = !document.hidden;
      applyMotionState();
    });
  }

  function observeVisibility() {
    const heroObserver = new IntersectionObserver(entries => {
      state.heroVisible = Boolean(entries[entries.length - 1].isIntersecting);
      applyMotionState();
    }, { threshold: 0.01 });
    heroObserver.observe(els.hero);
    const sceneObserver = new IntersectionObserver(entries => {
      state.sceneVisible = Boolean(entries[entries.length - 1].isIntersecting);
      applyMotionState();
    }, { threshold: 0.01 });
    sceneObserver.observe(els.stage);
    document.addEventListener("visibilitychange", () => {
      state.tabVisible = !document.hidden;
      applyMotionState();
    });
  }

  applyRoutes();
  renderAll();
  bindEvents();
  layoutModeTabs();
  observeVisibility();
  document.documentElement.dataset.enhanced = "true";
  startScene(state.forceCanvas, state.forceCanvas ? "stage.note.canvas" : "stage.note.lost");
  mountRive();
  mountRadio();
  motionQuery.addEventListener("change", event => {
    state.systemReduced = event.matches;
    applyMotionState();
  });
  compactQuery.addEventListener("change", layoutModeTabs);
}

if (typeof document !== "undefined" && typeof window !== "undefined") {
  initShowcase();
}
