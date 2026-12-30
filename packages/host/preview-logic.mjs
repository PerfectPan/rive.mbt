export function previewHasStaticOption(board) {
  return !board.timelines.length || board.machines.some((machine) => machine.unsupported);
}

const EDITABLE_VM_KINDS = new Set([
  "number",
  "string",
  "boolean",
  "color",
  "enum",
  "trigger",
  "artboard",
  "image",
]);

// Only file references need a bounded menu. Keep the current selection
// visible even when it falls outside the regular choices.
export const MAX_ARTBOARD_CHOICES = 64;
const MAX_IMAGE_CHOICES = MAX_ARTBOARD_CHOICES;
const CLEAR_ARTBOARD = { value: -1, label: "清空" };
const CLEAR_IMAGE = { value: -1, label: "无图片" };

function imageChoice(assets, index) {
  return { value: index, label: `${assets[index].name || "图片"} #${index}` };
}

function unlistedImage(assets, choices, index) {
  // The first 64 images need not occupy the first 64 asset slots.
  return Number.isInteger(index) && choices.length > MAX_IMAGE_CHOICES &&
    index > choices[MAX_IMAGE_CHOICES].value && assets[index]?.image === true;
}

function artboardChoice(boards, index) {
  return { value: index, label: boards[index]?.name || "画板 " + (index + 1) };
}

// Show a compact decimal only if a float32 read recovers the same stored value.
export function formatDisplayNumber(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return String(value);
  if (n === 0) return "0";
  const raw = String(n);
  if (Math.fround(n) !== n) return raw;
  for (let p = 1; p <= 9; p++) {
    const candidate = String(Number(n.toPrecision(p)));
    if (Math.fround(Number(candidate)) === n) {
      return candidate.length < raw.length ? candidate : raw;
    }
  }
  return raw;
}

// Keep the runtime string for comparison. Single-line inputs strip line breaks.
export function syncTextRunControls(controls, texts, activeElement = null) {
  if (!Array.isArray(controls) || !Array.isArray(texts)) return;
  for (let i = 0; i < controls.length; i++) {
    const item = controls[i];
    const next = texts[i];
    if (typeof next !== "string") continue;
    if (item.composing || activeElement === item.control) continue;
    if (item.text === next) continue;
    item.text = next;
    if (item.control.value !== next) {
      item.control.value = next;
    }
  }
}

export function argbToHexAndAlpha(argb) {
  const u = (Number(argb) >>> 0);
  const alpha = (u >>> 24) & 0xff;
  const rgb = u & 0xffffff;
  return {
    hex: "#" + rgb.toString(16).padStart(6, "0"),
    alpha,
  };
}

export function hexAndAlphaToArgb(hex, alpha = 255) {
  const a = Math.max(0, Math.min(255, Math.round(Number(alpha) || 0))) & 0xff;
  const raw = String(hex ?? "").trim().replace(/^#/, "");
  let rgb = 0;
  if (/^[0-9a-fA-F]{6}$/.test(raw)) {
    rgb = Number.parseInt(raw, 16);
  } else if (/^[0-9a-fA-F]{3}$/.test(raw)) {
    const [r, g, b] = raw;
    rgb = Number.parseInt(r + r + g + g + b + b, 16);
  }
  return (((a << 24) | (rgb & 0xffffff)) >>> 0);
}

/**
 * Walk bound ViewModel properties starting from the active artboard's root VM.
 * Bounded by `maxDepth` and `maxFields`; filters out unsupported kinds so the
 * preview never renders broken controls.
 */
export function collectViewModelFields(
  movie,
  { maxDepth = 4, maxFields = 64 } = {},
) {
  if (!movie || typeof movie.vmProperties !== "function") return [];
  const schemas = movie.info?.view_models ?? [];
  const rootVmId = movie.board?.view_model_id ?? -1;
  const rootSchema = rootVmId >= 0 ? schemas[rootVmId] ?? null : null;
  const fields = [];
  const boards = Array.isArray(movie.info?.boards) ? movie.info.boards : [];
  const assets = Array.isArray(movie.info?.assets) ? movie.info.assets : [];
  let artboardList = null;
  let imageList = null;

  function artboardChoices(current) {
    if (!artboardList) {
      artboardList = [CLEAR_ARTBOARD];
      for (let i = 0; i < Math.min(boards.length, MAX_ARTBOARD_CHOICES); i++) {
        artboardList.push(artboardChoice(boards, i));
      }
    }
    return Number.isInteger(current) && current >= MAX_ARTBOARD_CHOICES && current < boards.length
      ? [...artboardList, artboardChoice(boards, current)]
      : artboardList;
  }

  function imageChoices(current) {
    if (!imageList) {
      imageList = [CLEAR_IMAGE];
      for (let i = 0; i < assets.length && imageList.length <= MAX_IMAGE_CHOICES; i++) {
        if (assets[i]?.image === true) imageList.push(imageChoice(assets, i));
      }
    }
    return unlistedImage(assets, imageList, current)
      ? [...imageList, imageChoice(assets, current)]
      : imageList;
  }

  // Shared or cyclic models can have many paths and no editable leaves at all.
  // A limit on field count alone would fail to bound these expansions.
  let modelsLeft = 64;

  function walk(prefix, schema, depth) {
    if (depth > maxDepth || fields.length >= maxFields || !modelsLeft) return;
    modelsLeft--;
    let props;
    try {
      props = movie.vmProperties(prefix);
    } catch {
      return;
    }
    if (!Array.isArray(props) || props.length === 0) return;

    const schemaByName = new Map();
    if (schema?.properties) {
      for (const sp of schema.properties) {
        if (sp?.name) schemaByName.set(sp.name, sp);
      }
    }

    for (const item of props) {
      if (fields.length >= maxFields) break;
      if (!item || typeof item.name !== "string" || !item.name) continue;
      const path = prefix ? prefix + "/" + item.name : item.name;
      const meta = schemaByName.get(item.name) ?? null;

      if (item.kind === "viewModel") {
        if (depth < maxDepth && modelsLeft) {
          const childSchema =
            meta && meta.ref_view_model >= 0
              ? schemas[meta.ref_view_model] ?? null
              : null;
          walk(path, childSchema, depth + 1);
        }
        continue;
      }

      if (!EDITABLE_VM_KINDS.has(item.kind)) continue;

      const enumValues = Array.isArray(meta?.enum_values)
        ? meta.enum_values.slice()
        : [];
      if (item.kind === "enum" && enumValues.length === 0) {
        // Without declared options we cannot build a valid selector; skip.
        continue;
      }

      const field = {
        path,
        name: item.name,
        label: prefix ? prefix.replaceAll("/", " / ") + " / " + item.name : item.name,
        kind: item.kind,
        enumValues,
        value: item.value ?? null,
      };
      if (item.kind === "artboard") {
        field.boards = boards;
        field.choices = artboardChoices(item.value?.number);
      } else if (item.kind === "image") {
        field.assets = assets;
        field.choices = imageChoices(item.value?.image);
      }
      fields.push(field);
    }
  }

  walk("", rootSchema, 0);
  return fields;
}

/**
 * What a dropdown field offers: an enum's members, or a choice that clears the
 * property followed by the file's artboards or image assets.
 */
export function dropdownChoices(field) {
  if (field?.kind === "artboard" || field?.kind === "image") {
    return Array.isArray(field.choices) ? field.choices : [];
  }
  return (Array.isArray(field?.enumValues) ? field.enumValues : [])
    .map((name, index) => ({ value: index, label: name || "选项 " + (index + 1) }));
}

/**
 * The choice a dropdown field's current value selects, or "" when the value
 * names none of them. An image property without a selection takes the choice
 * that clears it; index 0 is an image like any other.
 */
export function dropdownValue(kind, value) {
  if (kind === "artboard") {
    const index = value?.number;
    return Number.isInteger(index) && index >= -1 ? String(index) : "";
  }
  if (kind === "image") {
    const index = value?.image;
    if (index === undefined) return value ? String(CLEAR_IMAGE.value) : "";
    return Number.isInteger(index) && index >= 0 ? String(index) : "";
  }
  return String(value?.enum_index ?? 0);
}

// A select with no matching option reports "". Coercing it to zero
// would select the first asset without an explicit choice.
export function dropdownEditValue(kind, option) {
  const index = Number(option);
  if (!Number.isInteger(index) || String(index) !== option) return undefined;
  if (kind === "image" && index === CLEAR_IMAGE.value) return null;
  return index;
}

/**
 * Label of an artboard a dropdown does not list, for a value that reached it
 * from elsewhere than the dropdown.
 */
export function artboardChoiceLabel(field, index) {
  return field?.boards?.[index]?.name || "画板 " + (index + 1);
}

/** Synchronize a select and at most one extra file reference. */
export function syncDropdownControl(control, field, value, makeOption) {
  let next = dropdownValue(field.kind, value);
  const index = Number(next);
  let regular = field.enumValues?.length ?? 0;
  let beyond = false;
  if (field.kind === "artboard") {
    const size = field.boards?.length ?? 0;
    regular = Math.min(size, MAX_ARTBOARD_CHOICES) + 1;
    beyond = index >= MAX_ARTBOARD_CHOICES && index < size;
  } else if (field.kind === "image") {
    const choices = field.choices ?? [];
    regular = Math.min(choices.length, MAX_IMAGE_CHOICES + 1);
    if (next && index >= 0 && field.assets?.[index]?.image !== true) next = "";
    beyond = next !== "" && unlistedImage(field.assets, choices, index);
  }
  if (control.value === next && control.options.length === regular + Number(beyond)) return false;
  while (control.options.length > regular) {
    control.options[control.options.length - 1].remove();
  }
  if (beyond) {
    const label = field.kind === "image"
      ? imageChoice(field.assets, index).label
      : artboardChoiceLabel(field, index);
    control.append(makeOption(label, next));
  }
  control.value = next;
  return true;
}

/**
 * Apply a single user edit to a bound ViewModel property.
 * Returns true if the write succeeded, false if invalid or unsupported.
 */
export function applyViewModelEdit(movie, kind, path, rawValue) {
  if (!movie || !path) return false;
  const tryApply = (fn) => {
    try {
      fn();
      return true;
    } catch {
      return false;
    }
  };
  switch (kind) {
    case "number": {
      const n = Number(rawValue);
      if (!Number.isFinite(n)) return false;
      movie.vmSetNumber(path, n);
      return true;
    }
    case "string":
      movie.vmSetString(path, String(rawValue ?? ""));
      return true;
    case "boolean":
      movie.vmSetBoolean(path, Boolean(rawValue));
      return true;
    case "color":
      movie.vmSetColor(path, (Number(rawValue) >>> 0));
      return true;
    case "enum": {
      if (typeof rawValue === "string") {
        movie.vmSetEnum(path, rawValue);
      } else {
        const idx = Math.trunc(Number(rawValue));
        if (!Number.isFinite(idx) || idx < 0) return false;
        movie.vmSetEnum(path, idx);
      }
      return true;
    }
    case "artboard": {
      // An artboard of this file, or -1 to clear the property. Anything else
      // is rejected here, and the runtime rejects what it cannot resolve,
      // before either writes a value.
      if (typeof rawValue !== "number" || !Number.isInteger(rawValue) || rawValue < -1) {
        return false;
      }
      return tryApply(() => movie.vmSetArtboard(path, rawValue));
    }
    case "image": {
      if (rawValue !== null &&
          (!Number.isInteger(rawValue) || rawValue < 0 || rawValue > 0x7fffffff)) return false;
      return tryApply(() => movie.vmSetImage(path, rawValue));
    }
    case "trigger":
      movie.vmTrigger(path);
      return true;
    default:
      return false;
  }
}

/**
 * Map client coordinates inside a letterboxed `contain` canvas rectangle back
 * to artboard space. Returns null if the board or rect has non-positive size.
 */
export function clientToBoard(clientX, clientY, rect, boardWidth, boardHeight) {
  if (
    !rect ||
    !(rect.width > 0 && rect.height > 0) ||
    !(boardWidth > 0 && boardHeight > 0) ||
    !Number.isFinite(clientX) ||
    !Number.isFinite(clientY)
  ) {
    return null;
  }
  const scale = Math.min(rect.width / boardWidth, rect.height / boardHeight);
  if (!Number.isFinite(scale) || scale <= 0) return null;
  const x = (clientX - rect.left - rect.width * 0.5) / scale + boardWidth * 0.5;
  const y = (clientY - rect.top - rect.height * 0.5) / scale + boardHeight * 0.5;
  if (!Number.isFinite(x) || !Number.isFinite(y)) return null;
  return {
    x,
    y,
    inside: x >= 0 && x <= boardWidth && y >= 0 && y <= boardHeight,
  };
}

/**
 * Map a DOM WheelEvent inside a letterboxed `contain` canvas rectangle to
 * root-artboard coordinates and content displacement `{ x, y, dx, dy }`.
 * Returns null for browser zoom gestures (`ctrlKey`), events outside the
 * artboard, or zero/non-finite deltas so the browser keeps default behavior.
 */
export function wheelToBoardScroll(e, rect, boardWidth, boardHeight) {
  if (!e || e.ctrlKey) return null;
  const pt = clientToBoard(e.clientX, e.clientY, rect, boardWidth, boardHeight);
  if (!pt || !pt.inside) return null;
  const scale = Math.min(rect.width / boardWidth, rect.height / boardHeight);
  if (!Number.isFinite(scale) || scale <= 0) return null;
  const rawX = Number(e.deltaX);
  const rawY = Number(e.deltaY);
  if (!Number.isFinite(rawX) || !Number.isFinite(rawY)) return null;
  const unitX = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? rect.width : 1;
  const unitY = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? rect.height : 1;
  const rawDx = -(rawX * unitX) / scale;
  const rawDy = -(rawY * unitY) / scale;
  if (!Number.isFinite(rawDx) || !Number.isFinite(rawDy)) return null;
  const dx = rawDx === 0 ? 0 : rawDx;
  const dy = rawDy === 0 ? 0 : rawDy;
  if (dx === 0 && dy === 0) return null;
  return { x: pt.x, y: pt.y, dx, dy };
}

/**
 * Coordinate-based pointer state machine wired to Movie.pointerMove/Down/Up/Exit.
 * Handles hover, letterbox exit, capture/release, cancel (never firing click),
 * and ensures a single click never double-fires.
 */
export function createPointerBridge({
  getMovie,
  getBoard,
  getRect,
  capture,
  release,
  onAction,
  onCursor,
  buttonMask = 1,
} = {}) {
  let hovered = false;
  let activePointerId = null;
  const mask = Number.isInteger(buttonMask) ? buttonMask : 1;
  function domButton(e) {
    const button = e?.button === 0 ? 0 : e?.button === 2 ? 1 : e?.button === 1 ? 2 : -1;
    return button >= 0 && (mask & (1 << button)) !== 0 ? button : -1;
  }

  function locate(e) {
    const board = getBoard?.();
    const rect = getRect?.();
    if (!board || !rect) return null;
    return clientToBoard(e.clientX, e.clientY, rect, board.width, board.height);
  }

  function releasePointer(pid) {
    try {
      release?.(pid);
    } catch {
      // ignore release errors
    }
  }

  return {
    reset() {
      hovered = false;
      activePointerId = null;
      onCursor?.(false, null);
    },
    move(e) {
      const movie = getMovie?.();
      if (!movie) return;
      const pt = locate(e);
      if (!pt) {
        onCursor?.(false, null);
        return;
      }
      if (pt.inside) {
        hovered = true;
        const changed = !!movie.pointerMove(pt.x, pt.y);
        onCursor?.(changed, pt);
        if (changed) onAction?.("move");
      } else if (activePointerId !== null && (e.pointerId ?? 0) === activePointerId) {
        const changed = !!movie.pointerMove(pt.x, pt.y);
        if (changed) onAction?.("move");
      } else if (hovered) {
        hovered = false;
        const changed = !!movie.pointerExit(pt.x, pt.y);
        onCursor?.(false, pt);
        if (changed) onAction?.("exit");
      } else {
        onCursor?.(false, pt);
      }
    },
    down(e) {
      if (e?.isPrimary === false) return -1;
      const button = domButton(e);
      if (button < 0) return -1;
      const movie = getMovie?.();
      if (!movie) return -1;
      const pt = locate(e);
      if (!pt || !pt.inside) return -1;
      hovered = true;
      activePointerId = e.pointerId ?? 0;
      try {
        capture?.(activePointerId);
      } catch {
        // ignore capture errors on synthetic events
      }
      const changed = !!movie.pointerDown(pt.x, pt.y, button);
      if (changed) onAction?.("down");
      return button;
    },
    up(e) {
      if (e?.isPrimary === false) return -1;
      const button = domButton(e);
      if (button < 0) return -1;
      const pid = e.pointerId ?? 0;
      if (activePointerId !== null && pid !== activePointerId) return -1;
      const wasCaptured = activePointerId !== null;
      activePointerId = null;
      if (wasCaptured) releasePointer(pid);
      const movie = getMovie?.();
      if (!movie) return -1;
      const pt = locate(e);
      if (!pt) return -1;
      // Movie.pointerUp already handles click dispatch internally; never issue a
      // separate legacy pointer(target, 6) call or clicks would fire twice.
      const changed = !!movie.pointerUp(pt.x, pt.y, button);
      if (changed) onAction?.("up");
      if (!pt.inside && hovered) {
        hovered = false;
        onCursor?.(false, pt);
        if (movie.pointerExit(pt.x, pt.y)) onAction?.("exit");
      }
      return button;
    },
    cancel(e) {
      const pid = e?.pointerId ?? activePointerId;
      if (activePointerId !== null) {
        releasePointer(pid);
        activePointerId = null;
      }
      const movie = getMovie?.();
      if (hovered) {
        hovered = false;
        onCursor?.(false, null);
      }
      if (movie && movie.pointerExit(-1, -1)) onAction?.("exit");
    },
    leave() {
      if (activePointerId !== null) return;
      if (!hovered) return;
      hovered = false;
      onCursor?.(false, null);
      const movie = getMovie?.();
      if (movie && movie.pointerExit(-1, -1)) {
        onAction?.("exit");
      }
    },
  };
}

function formatPropertyList(properties) {
  if (!Array.isArray(properties) || properties.length === 0) return "";
  const parts = [];
  for (const prop of properties) {
    if (!prop || !prop.name) continue;
    let val = "";
    if (prop.kind === "number") val = String(+Number(prop.number ?? 0).toFixed(3));
    else if (prop.kind === "boolean") val = prop.boolean ? "true" : "false";
    else val = String(prop.text ?? "");
    parts.push(prop.name + "=" + val);
  }
  return parts.join(" · ");
}

export function formatEventRecord(ev) {
  const kind = String(ev?.kind ?? "general");
  const name = String(ev?.name || "未命名事件");
  const source = String(ev?.source_path || "");
  let badge = "事件";
  let detail = "";
  if (kind === "open_url") {
    badge = "链接";
    // Plain text only: never navigate, open, or execute URLs.
    detail = String(ev?.url || "");
  } else if (kind === "audio") {
    badge = "音频";
    // Plain text only: never auto-play or fetch audio.
    detail = ev?.asset_id >= 0 ? "资源 #" + ev.asset_id : "";
  }
  const propText = formatPropertyList(ev?.properties);
  if (propText) {
    detail = detail ? detail + " · " + propText : propText;
  }
  const key = kind + "\u0000" + name + "\u0000" + source + "\u0000" + detail;
  return { key, kind, badge, name, source, detail, count: 1 };
}

/**
 * Bounded, deduplicating plain-text event log.
 * Consecutive identical events merge into a counter (`count`); switching files,
 * boards or tracks clears the log so records never bleed across sessions.
 */
export class EventLog {
  #limit;
  #items = [];
  constructor({ limit = 12 } = {}) {
    this.#limit = Math.max(1, limit);
  }
  push(events) {
    if (!Array.isArray(events) || events.length === 0) return false;
    let changed = false;
    for (const raw of events) {
      if (!raw || typeof raw !== "object") continue;
      const item = formatEventRecord(raw);
      const top = this.#items[0];
      if (top && top.key === item.key) {
        top.count += 1;
      } else {
        this.#items.unshift(item);
        if (this.#items.length > this.#limit) {
          this.#items.length = this.#limit;
        }
      }
      changed = true;
    }
    return changed;
  }
  clear() {
    if (this.#items.length === 0) return false;
    this.#items.length = 0;
    return true;
  }
  entries() {
    return this.#items.map((item) => ({ ...item }));
  }
}

function hasFeather(paint) {
  return !!paint.feather;
}

export function usesFeather(draws) {
  return draws.some(draw => draw.paints.some(hasFeather) ||
    draw.text?.styles.some(style => style.paints.some(hasFeather) ||
      style.background?.paints.some(hasFeather) ||
      style.decorations.some(line => line.paints.some(hasFeather))) ||
    (draw.surface && usesFeather(draw.surface.draws)));
}

// Why: a running machine may hold the same expensive vector drawing for
// many steps. Images, text and surfaces can change after asynchronous
// resource loading. Only compare self-contained commands from the bridge.
export function sameFeatheredVectors(previous, current) {
  const draws = current.draws;
  if (!previous || previous.draws.length !== draws.length) return false;
  let feathered = false;
  for (const draw of draws) {
    if (draw.text || draw.image || draw.surface) return false;
    if (!feathered && draw.paints.some(hasFeather)) feathered = true;
  }
  return feathered && draws.every((draw, i) =>
    JSON.stringify(draw) === JSON.stringify(previous.draws[i]));
}
