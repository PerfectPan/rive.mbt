// Canvas text uses embedded or locally available fonts. Never fetch font data.
import { softenText } from "./feather.mjs";
import {
  drawTextBackgrounds,
  drawTextDecorations,
  prepareTextAdornments,
  readDecorationMetrics,
} from "./text-adornment.mjs";
import {
  indexClusters,
  indexLines,
  isWhiteSpace,
  isShift,
  modifierParts,
  peakOpacity,
  pivotTransform,
  prepareTextModifiers,
  sameState,
  variedWidth,
} from "./text-modifier.mjs";
import { baseSettings, fontWeight } from "./text-variation.mjs";

const FALLBACK_STACK = 'system-ui, -apple-system, "PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei", sans-serif';

let nextFontId = 1;
const movieFontState = new WeakMap();
// Why: the renderer receives the family map alone. Its lifetime matches
// the loaded fonts whose line metrics we need when drawing decorations.
const fontMetricsByMap = new WeakMap();
// The FontFace prepareFonts loaded for each asset of the same family map, as
// another map from asset index. Fonts a host callback registered have none.
const fontFacesByMap = new WeakMap();
// The variation settings a face carries, as some draw of its movie last set it.
const faceSettings = new WeakMap();

// Varied runs one draw of a text may measure, over every size its fit probes.
// Why: the host makes a font instance for every distinct set of axis values,
// which a falloff asks for at every character. Past this the characters keep
// the layout of their original style.
const MAX_VARIATION_RUNS = 1 << 12;

function setFaceSettings(face, settings) {
  face.variationSettings = settings;
  faceSettings.set(face, settings);
}

// Why: a host may show the axes of a face as a string it will not let change,
// and assigning one throws. Such a face is no face to vary a text with.
function acceptsSettings(face) {
  for (let at = face; at; at = Object.getPrototypeOf(at)) {
    const descriptor = Object.getOwnPropertyDescriptor(at, "variationSettings");
    if (descriptor) return typeof descriptor.set === "function" || descriptor.writable === true;
  }
  return false;
}

// Why: a face belongs to this movie alone, yet a caller that selects its family
// with no style must find the font as it was loaded.
function releaseFaces(faces) {
  for (const face of faces?.values() ?? []) {
    if (faceSettings.get(face) !== "normal") setFaceSettings(face, "normal");
  }
}

function detectFontFormat(bytes) {
  if (!bytes || bytes.length < 4) return null;
  const b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
  // TrueType (00 01 00 00) / 'true' / 'OTTO' / 'ttcf' / 'wOFF' / 'wOF2'
  if (
    (b0 === 0x00 && b1 === 0x01 && b2 === 0x00 && b3 === 0x00) ||
    (b0 === 0x74 && b1 === 0x72 && b2 === 0x75 && b3 === 0x65) || // true
    (b0 === 0x4f && b1 === 0x54 && b2 === 0x54 && b3 === 0x4f) || // OTTO
    (b0 === 0x74 && b1 === 0x74 && b2 === 0x63 && b3 === 0x66) || // ttcf
    (b0 === 0x77 && b1 === 0x4f && b2 === 0x46 && b3 === 0x46) || // wOFF
    (b0 === 0x77 && b1 === 0x4f && b2 === 0x46 && b3 === 0x32)    // wOF2
  ) {
    return "valid";
  }
  return null;
}

/**
 * Manage embedded FontAssets for a Movie instance.
 * Decodes embedded fonts once via standard FontFace (browser) or host callback,
 * never fetches over the network, and triggers `onReady` when loading finishes so
 * paused views can repaint immediately.
 *
 * Call `state.dispose()` when switching or closing a Movie to delete registered
 * FontFace entries from `document.fonts` and ignore any in-flight async callbacks.
 */
export function prepareFonts(movie, { onReady, registerFont } = {}) {
  const existing = movieFontState.get(movie);
  if (existing && !existing.disposed) {
    if (onReady && existing.pending > 0) existing.listeners.add(onReady);
    return existing;
  }

  const decorationMetrics = new Map();
  // global asset index -> the FontFace the browser loaded for it
  const faces = new Map();
  const state = {
    families: new Map(), // global asset index -> CSS font-family name
    faces: new Set(),    // FontFace objects added to document.fonts
    failed: new Set(),   // global asset indices that failed or lack embedded bytes
    warnings: [],
    pending: 0,
    disposed: false,
    listeners: new Set(),
    ready: Promise.resolve(),
    dispose() {
      if (state.disposed) return;
      state.disposed = true;
      state.listeners.clear();
      const fontSet = globalThis.document?.fonts;
      if (fontSet && typeof fontSet.delete === "function") {
        for (const face of state.faces) {
          try {
            fontSet.delete(face);
          } catch {
            // ignore host delete errors
          }
        }
      }
      state.faces.clear();
      state.families.clear();
      faces.clear();
      decorationMetrics.clear();
      if (movieFontState.get(movie) === state) {
        movieFontState.delete(movie);
      }
    },
  };
  fontMetricsByMap.set(state.families, decorationMetrics);
  fontFacesByMap.set(state.families, faces);
  if (onReady) state.listeners.add(onReady);
  movieFontState.set(movie, state);

  const fontInfos = movie?.info?.fonts ?? [];
  const tasks = [];

  for (const fontInfo of fontInfos) {
    const idx = fontInfo.index;
    const raw = typeof movie.fontBytes === "function" ? movie.fontBytes(idx) : null;
    if (!fontInfo.embedded || !raw || raw.byteLength === 0) {
      state.failed.add(idx);
      state.warnings.push(`字体「${fontInfo.name || "#" + idx}」未内嵌，已降级系统字体`);
      continue;
    }
    if (!detectFontFormat(raw)) {
      state.failed.add(idx);
      state.warnings.push(`字体「${fontInfo.name || "#" + idx}」数据格式无效，已降级系统字体`);
      continue;
    }
    const family = `RiveFont_${nextFontId++}_${idx}`;
    const parsedMetrics = readDecorationMetrics(raw);
    const registerLoaded = () => {
      state.families.set(idx, family);
      if (parsedMetrics) decorationMetrics.set(idx, parsedMetrics);
    };
    if (typeof registerFont === "function") {
      try {
        const res = registerFont(family, raw, fontInfo);
        if (res && typeof res.then === "function") {
          state.pending++;
          tasks.push(
            res.then(
              () => {
                if (state.disposed) return;
                registerLoaded();
              },
              () => {
                if (state.disposed) return;
                state.failed.add(idx);
                state.warnings.push(`字体「${fontInfo.name || "#" + idx}」加载失败，已降级系统字体`);
              },
            ).finally(() => {
              state.pending--;
            }),
          );
        } else if (res !== false) {
          registerLoaded();
        } else {
          state.failed.add(idx);
          state.warnings.push(`字体「${fontInfo.name || "#" + idx}」不可用，已降级系统字体`);
        }
      } catch {
        state.failed.add(idx);
        state.warnings.push(`字体「${fontInfo.name || "#" + idx}」加载异常，已降级系统字体`);
      }
      continue;
    }

    if (typeof globalThis.FontFace === "function" && globalThis.document?.fonts) {
      state.pending++;
      const copy = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength);
      const face = new globalThis.FontFace(family, copy);
      tasks.push(
        face.load().then(
          (loaded) => {
            // Ignore stale async completion after dispose() so old FontFaces
            // never leak into document.fonts or overwrite a newer Movie.
            if (state.disposed) return;
            globalThis.document.fonts.add(loaded);
            state.faces.add(loaded);
            if (acceptsSettings(loaded)) {
              faces.set(idx, loaded);
              faceSettings.set(loaded, loaded.variationSettings);
            }
            registerLoaded();
          },
          () => {
            if (state.disposed) return;
            state.failed.add(idx);
            state.warnings.push(`字体「${fontInfo.name || "#" + idx}」解码失败，已降级系统字体`);
          },
        ).finally(() => {
          state.pending--;
        }),
      );
    } else {
      // Headless environment without FontFace (e.g. Node canvas without host hook).
      state.failed.add(idx);
      state.warnings.push(`字体「${fontInfo.name || "#" + idx}」当前宿主不支持 FontFace，已降级系统字体`);
    }
  }

  if (tasks.length > 0) {
    state.ready = Promise.allSettled(tasks).then(() => {
      if (state.disposed) return state;
      const listeners = Array.from(state.listeners);
      state.listeners.clear();
      for (const cb of listeners) {
        if (state.disposed) break;
        try {
          cb(state);
        } catch {
          // ignore listener errors
        }
      }
      return state;
    });
  }
  return state;
}

export function getFontState(movie) {
  const s = movie ? movieFontState.get(movie) : null;
  return s && !s.disposed ? s : null;
}

// Why: measuring at a large size keeps pixel rounding from accumulating across lines.
const METRIC_SIZE = 4096;
// Why: above 2^24 adjacent sizes can map to the same Float32.
const MAX_FIT_SIZE = 1 << 24;

function buildFontString(style, size, fontMap) {
  const safeSize = Math.max(0.5, size);
  const weight = fontWeight(style);
  const slant = style.font_slant || 0;
  const slope = slant !== 0 ? `oblique ${(-slant).toFixed(1)}deg ` : "";
  const family = fontMap && style.font_asset_id >= 0 ? fontMap.get(style.font_asset_id) : null;
  const familyList = family ? `"${family}", ${FALLBACK_STACK}` : FALLBACK_STACK;
  return `${slope}${weight} ${safeSize}px ${familyList}`;
}

function applyStyleFont(ctx, fontStr, variation, face) {
  // Why: a canvas without the settings property takes the axes from this
  // movie's own face, which the canvas resolves as the font is set.
  if (face && !("fontVariationSettings" in ctx) && faceSettings.get(face) !== variation) {
    setFaceSettings(face, variation);
  }
  ctx.font = fontStr;
  // Why: automatic optical sizing can override the authored optical size during fitting.
  if ("fontOpticalSizing" in ctx) ctx.fontOpticalSizing = "none";
  if ("fontVariationSettings" in ctx) {
    // Why: invalid CSS leaves the previous value in effect.
    ctx.fontVariationSettings = "normal";
    if (variation !== "normal") ctx.fontVariationSettings = variation;
  }
}

function positiveOr(value, fallback) {
  return typeof value === "number" && value > 0 ? value : fallback;
}

function isWhitespaceChar(ch) {
  return isWhiteSpace(ch.codePointAt(0));
}

function isCjkOrBreakable(cp) {
  return (
    (cp >= 0x2e80 && cp <= 0x9fff) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe30 && cp <= 0xfe4f) ||
    (cp >= 0xff00 && cp <= 0xffef) ||
    (cp >= 0x20000 && cp <= 0x2fa1f)
  );
}

// Why: one entry per Unicode scalar, not per grapheme cluster, whatever the
// name says. Characters are numbered the same way, so a combining mark counts.
function splitGraphemes(text) {
  if (!text) return [];
  return Array.from(text);
}

// Why: a cache shared between draws could outlive a font registration or its context.
function emMetrics(ctx, style, fontMap, variation, emCache, face) {
  const fontStr = buildFontString(style, METRIC_SIZE, fontMap);
  const key = `${fontStr}|${variation}`;
  const cached = emCache.get(key);
  if (cached) return cached;
  ctx.textBaseline = "alphabetic";
  ctx.textAlign = "left";
  applyStyleFont(ctx, fontStr, variation, face);
  const box = ctx.measureText("Hg中");
  const ascent = positiveOr(box.fontBoundingBoxAscent, positiveOr(box.actualBoundingBoxAscent, METRIC_SIZE * 0.8));
  const descent = positiveOr(box.fontBoundingBoxDescent, positiveOr(box.actualBoundingBoxDescent, METRIC_SIZE * 0.2));
  const cap = positiveOr(ctx.measureText("H").actualBoundingBoxAscent, ascent);
  const ex = positiveOr(ctx.measureText("x").actualBoundingBoxAscent, ascent);
  const metrics = {
    ascent: ascent / METRIC_SIZE,
    descent: descent / METRIC_SIZE,
    cap: cap / METRIC_SIZE,
    ex: ex / METRIC_SIZE,
  };
  emCache.set(key, metrics);
  return metrics;
}

function measureStyleMetrics(ctx, style, scale, fontMap, emCache, faces) {
  const fontSize = Math.min(MAX_FIT_SIZE, Math.max(0.5, (style.font_size || 12) * scale));
  const variation = baseSettings(style);
  const face = faces?.get(style.font_asset_id) ?? null;
  const em = emMetrics(ctx, style, fontMap, variation, emCache, face);
  const fontStr = buildFontString(style, fontSize, fontMap);
  // Why: some hosts stop scaling glyph metrics for very large sizes.
  const measureSize = Math.min(fontSize, METRIC_SIZE);
  const measureFontStr = measureSize === fontSize ? fontStr : buildFontString(style, measureSize, fontMap);
  const naturalAscent = em.ascent * fontSize;
  const naturalDescent = em.descent * fontSize;

  const customLineHeight =
    style.line_height >= 0 ? style.line_height * scale : -1;
  let ascent = naturalAscent;
  let descent = naturalDescent;
  if (customLineHeight >= 0) {
    const total = naturalAscent + naturalDescent || fontSize;
    const factor = naturalAscent / total;
    ascent = factor * customLineHeight;
    descent = customLineHeight - ascent;
  }
  return {
    fontStr,
    variation,
    measureFontStr,
    ratio: fontSize / measureSize,
    fontSize,
    letterSpacing: (style.letter_spacing || 0) * scale,
    face,
    em,
    naturalAscent,
    ascent,
    descent,
  };
}

function measureTextAdvance(ctx, text, sm) {
  if (!text) return 0;
  applyStyleFont(ctx, sm.measureFontStr, sm.variation, sm.face);
  const base = ctx.measureText(text).width * sm.ratio;
  if (!sm.letterSpacing) return base;
  const count = splitGraphemes(text).length;
  return base + sm.letterSpacing * count;
}

// Width of a run of a style at the measure size, without letter spacing, as
// its characters are styled or with `variation` in place of the style's own
// settings. A varied run past the end of `budget` measures NaN.
function measureRun(ctx, stylesMetrics, style, text, variation, budget) {
  const sm = stylesMetrics[style] ?? stylesMetrics[0];
  if (!sm) return 0;
  if (variation !== null && budget && budget.left-- < 0) return NaN;
  applyStyleFont(ctx, sm.measureFontStr, variation ?? sm.variation, sm.face);
  return ctx.measureText(text).width * sm.ratio;
}

// A width measured without letter spacing, as a varied run is, takes the
// spacing of the style from there.
function withSpacing(width, text, sm) {
  return sm.letterSpacing ? width + sm.letterSpacing * splitGraphemes(text).length : width;
}

/**
 * Tokenize a line's styled segments into breakable atoms (spaces, CJK chars,
 * non-CJK word units) while preserving style index and character ranges.
 * `origin` numbers the first character of the line, as indexLines numbers it.
 */
function tokenizeLine(segments, origin = 0) {
  const tokens = [];
  // Unicode scalars before the current segment, as indexLines counts them.
  let before = 0;
  for (const seg of segments) {
    const chars = splitGraphemes(seg.text);
    let i = 0;
    while (i < chars.length) {
      const start = i;
      const ch = chars[i];
      const cp = ch.codePointAt(0);
      if (isWhitespaceChar(ch)) {
        let j = i + 1;
        while (j < chars.length && isWhitespaceChar(chars[j])) j++;
        i = j;
      } else if (isCjkOrBreakable(cp)) {
        i++;
      } else {
        let j = i + 1;
        while (j < chars.length) {
          const next = chars[j];
          const ncp = next.codePointAt(0);
          if (isWhitespaceChar(next) || isCjkOrBreakable(ncp)) break;
          j++;
        }
        i = j;
      }
      tokens.push({
        text: chars.slice(start, i).join(""),
        style: seg.style,
        isSpace: isWhitespaceChar(ch),
        index: origin + before + start,
      });
    }
    before += chars.length;
  }
  return tokens;
}

function pushChunk(chunks, style, text, width, isSpace) {
  if (!text) return;
  const last = chunks[chunks.length - 1];
  if (last && last.style === style && last.isSpace === isSpace) {
    last.text += text;
    last.width += width;
  } else {
    chunks.push({ style, text, width, isSpace });
  }
}

function finalizeVisualLine(chunks, stylesMetrics, isFirstInParagraph) {
  let droppedAfter = 0;
  // Trim trailing whitespace width from visual line width (matches Rive line breaker).
  while (chunks.length > 0 && chunks[chunks.length - 1].isSpace) {
    droppedAfter += splitGraphemes(chunks.pop().text).length;
  }
  let width = 0;
  let realAscent = 0;
  let ascent = 0;
  let descent = 0;
  const usedStyles = new Set();
  for (const c of chunks) {
    width += c.width;
    usedStyles.add(c.style);
  }
  if (usedStyles.size === 0 && stylesMetrics.length > 0) {
    usedStyles.add(0);
  }
  for (const sIdx of usedStyles) {
    const sm = stylesMetrics[sIdx] ?? stylesMetrics[0];
    if (!sm) continue;
    realAscent = Math.max(realAscent, sm.naturalAscent);
    ascent = Math.max(ascent, sm.ascent);
    descent = Math.max(descent, sm.descent);
  }
  return {
    chunks,
    width,
    realAscent,
    ascent: isFirstInParagraph ? realAscent : ascent,
    descent,
    droppedAfter,
  };
}

// `widthOf(text, style, index)`, when the text has variation modifiers, returns
// the width of a run of a token without letter spacing as its characters are
// styled, or null where they are styled as authored.
function breakLineTokens(ctx, tokens, stylesMetrics, maxWidth, wordBreak, widthOf) {
  if (tokens.length === 0) {
    return [finalizeVisualLine([], stylesMetrics, false)];
  }
  const measureToken = (tok) => {
    const sm = stylesMetrics[tok.style] ?? stylesMetrics[0];
    const varied = widthOf ? widthOf(tok.text, tok.style, tok.index) : null;
    return varied === null
      ? measureTextAdvance(ctx, tok.text, sm)
      : withSpacing(varied, tok.text, sm);
  };

  if (!(maxWidth > 0 && Number.isFinite(maxWidth))) {
    const chunks = [];
    for (const tok of tokens) {
      pushChunk(chunks, tok.style, tok.text, measureToken(tok), tok.isSpace);
    }
    return [finalizeVisualLine(chunks, stylesMetrics, false)];
  }

  const lines = [];
  let chunks = [];
  let lineWidth = 0;
  // Why: range modifiers count the whitespace a line break leaves out, so the
  // lines remember how much of it precedes them.
  let leading = 0;

  const flushLine = () => {
    const line = finalizeVisualLine(chunks, stylesMetrics, false);
    line.droppedBefore = leading;
    leading = 0;
    lines.push(line);
    chunks = [];
    lineWidth = 0;
  };

  const splitTokenByChars = (tok) => {
    const chars = splitGraphemes(tok.text);
    let at = 0;
    for (const ch of chars) {
      const varied = widthOf ? widthOf(ch, tok.style, tok.index + at) : null;
      const sm = stylesMetrics[tok.style] ?? stylesMetrics[0];
      const cw = varied === null
        ? measureTextAdvance(ctx, ch, sm)
        : withSpacing(varied, ch, sm);
      at++;
      if (chunks.length > 0 && lineWidth + cw > maxWidth) {
        flushLine();
      }
      pushChunk(chunks, tok.style, ch, cw, false);
      lineWidth += cw;
    }
  };

  for (const tok of tokens) {
    const w = measureToken(tok);
    if (tok.isSpace) {
      if (chunks.length === 0) {
        // Leading spaces after wrap are dropped unless explicit line start.
        leading += splitGraphemes(tok.text).length;
        continue;
      }
      pushChunk(chunks, tok.style, tok.text, w, true);
      lineWidth += w;
      continue;
    }

    if (lineWidth + w <= maxWidth) {
      pushChunk(chunks, tok.style, tok.text, w, false);
      lineWidth += w;
      continue;
    }

    // Overflow!
    // wordBreak: 0 = breakWord, 1 = normal (never split word), 2 = breakAll
    if (wordBreak === 2) {
      splitTokenByChars(tok);
      continue;
    }

    if (chunks.length > 0) {
      flushLine();
      if (w <= maxWidth || wordBreak === 1) {
        pushChunk(chunks, tok.style, tok.text, w, false);
        lineWidth += w;
      } else {
        splitTokenByChars(tok);
      }
    } else if (wordBreak === 1) {
      pushChunk(chunks, tok.style, tok.text, w, false);
      lineWidth += w;
    } else {
      splitTokenByChars(tok);
    }
  }

  if (chunks.length > 0 || lines.length === 0) {
    flushLine();
  }
  return lines;
}

/**
 * Lay out a TextDraw at the given font scale, computing line positions, box
 * dimensions, ellipsis, and alignment offsets.
 *
 * `vary`, for a text with variation modifiers, holds the plan their coverage
 * comes from and the budget of varied runs: the text is then measured and
 * wrapped with the axes the plan gives its characters. The result is null once
 * the budget is spent.
 */
function layoutTextAtScale(ctx, textDraw, scale, fontMap, emCache, vary = null) {
  const stylesMetrics = textDraw.styles.map((s) =>
    measureStyleMetrics(ctx, s, scale, fontMap, emCache, fontFacesByMap.get(fontMap)),
  );
  // Why: a range selects characters by their number in the layout of the
  // original style, so the varied lines number them the same way.
  const origins = vary?.plan.model.origins;
  const widthOf = vary
    ? (text, style, index) =>
        variedWidth(text, index, style, vary.plan, (variation, run) =>
          measureRun(ctx, stylesMetrics, style, run, variation, vary.budget))
    : null;
  const autoWidth = textDraw.sizing === 0;
  const fixedSize = textDraw.sizing === 2;
  const noWrap = textDraw.wrap === 1;
  const wrapWidth =
    autoWidth || noWrap ? -1 : Math.max(0, textDraw.width);
  const paragraphSpacing = (textDraw.paragraph_spacing || 0) * scale;

  const allLines = [];
  let maxWidth = 0;
  let y = 0;
  let minY = 0;
  let firstOverallLine = true;
  // The line a wrapped line broke from, counted over every paragraph, as the
  // player counts them for range modifiers.
  let explicit = 0;

  for (let pIdx = 0; pIdx < textDraw.paragraphs.length; pIdx++) {
    const para = textDraw.paragraphs[pIdx];
    let paraLines = [];
    for (const line of para.lines) {
      const tokens = tokenizeLine(line.segments, origins?.[explicit]);
      const broken = breakLineTokens(
        ctx,
        tokens,
        stylesMetrics,
        wrapWidth,
        textDraw.word_break,
        widthOf,
      );
      for (const vl of broken) {
        vl.explicit = explicit;
        paraLines.push(vl);
      }
      explicit++;
    }
    if (paraLines.length === 0) {
      const empty = finalizeVisualLine([], stylesMetrics, true);
      empty.explicit = Math.max(0, explicit - 1);
      paraLines.push(empty);
    }

    const paragraphTop = y;
    let previousBaseline = 0;
    for (let li = 0; li < paraLines.length; li++) {
      const vl = paraLines[li];
      const top = y;
      const asc = firstOverallLine ? vl.realAscent : vl.ascent;
      const baseline = y + asc;
      const bottom = baseline + vl.descent;
      if (firstOverallLine) {
        firstOverallLine = false;
      }
      y = bottom;
      if (vl.width > maxWidth) maxWidth = vl.width;
      allLines.push({
        ...vl,
        paragraphIndex: pIdx,
        direction: para.direction,
        isLastInParagraph: li === paraLines.length - 1,
        // Why: the path modifier subtracts the current paragraph's
        // baseline from the rendered position, including any trim.
        paragraphBaseline: baseline - paragraphTop,
        previousBaseline,
        top,
        baseline,
        bottom,
      });
      previousBaseline = baseline - paragraphTop;
    }
    if (pIdx + 1 < textDraw.paragraphs.length) {
      y += paragraphSpacing;
    }
  }

  let totalHeight = y;
  if (textDraw.origin === 1 && allLines.length > 0) {
    const shift = allLines[0].baseline;
    minY = -shift;
    for (const line of allLines) {
      line.top -= shift;
      line.baseline -= shift;
      line.bottom -= shift;
    }
    totalHeight -= shift;
  }

  let topTrim = 0;
  let bottomTrim = 0;
  if (!fixedSize) {
    [topTrim, bottomTrim] = verticalTrim(ctx, textDraw, allLines, stylesMetrics);
  }

  const boxWidth = autoWidth ? maxWidth : Math.max(0, textDraw.width);
  const boxHeight = fixedSize
    ? Math.max(0, textDraw.height)
    : Math.max(0, totalHeight - minY - topTrim - bottomTrim);

  // Align lines horizontally within boxWidth.
  const alignWidth = autoWidth ? maxWidth : boxWidth;
  for (const line of allLines) {
    let startX = 0;
    let justifyGap = 0;
    if (textDraw.align === 1) {
      startX = alignWidth - line.width;
    } else if (textDraw.align === 2) {
      startX = (alignWidth - line.width) / 2;
    } else if (textDraw.align === 3) {
      if (!line.isLastInParagraph && !autoWidth && alignWidth > line.width) {
        let gaps = 0;
        for (const c of line.chunks) {
          if (c.isSpace) gaps += splitGraphemes(c.text).length;
        }
        if (gaps > 0) {
          justifyGap = (alignWidth - line.width) / gaps;
        }
      } else if (line.direction === "rtl") {
        startX = alignWidth - line.width;
      }
    }
    line.startX = startX;
    line.justifyGap = justifyGap;
  }

  if (vary && vary.budget.left < 0) return null;
  return {
    stylesMetrics,
    lines: allLines,
    minY,
    maxWidth,
    totalHeight: totalHeight - minY,
    boxWidth,
    boxHeight,
    topTrim,
    bottomTrim,
  };
}

function lineStyles(line, styleCount) {
  const used = new Set();
  for (const chunk of line.chunks) used.add(chunk.style);
  if (used.size === 0 && styleCount > 0) used.add(0);
  return used;
}

function lineInkExtents(ctx, line, stylesMetrics) {
  let top = Infinity;
  let bottom = -Infinity;
  for (const chunk of line.chunks) {
    if (chunk.isSpace) continue;
    const sm = stylesMetrics[chunk.style];
    applyStyleFont(ctx, sm.measureFontStr, sm.variation, sm.face);
    const m = ctx.measureText(chunk.text);
    top = Math.min(top, -positiveOr(m.actualBoundingBoxAscent, 0) * sm.ratio);
    bottom = Math.max(bottom, positiveOr(m.actualBoundingBoxDescent, 0) * sm.ratio);
  }
  return top < bottom ? [top, bottom] : null;
}

// Why: trim changes the outer bounds without changing the distance between baselines.
function verticalTrim(ctx, textDraw, lines, stylesMetrics) {
  const top = textDraw.vertical_trim_top | 0;
  const bottom = textDraw.vertical_trim_bottom | 0;
  let topTrim = 0;
  let bottomTrim = 0;
  if (lines.length === 0 || (top === 0 && bottom === 0)) return [0, 0];

  const first = lines[0];
  if (top !== 0 && first.chunks.length > 0) {
    if (top === 3) {
      // Why: an overhanging outline can increase the box height.
      const ink = lineInkExtents(ctx, first, stylesMetrics);
      if (ink) topTrim = first.baseline + ink[0] - first.top;
    } else {
      let edge = 0;
      for (const i of lineStyles(first, stylesMetrics.length)) {
        const sm = stylesMetrics[i];
        edge = Math.max(edge, (top === 1 ? sm.em.cap : sm.em.ex) * sm.fontSize);
      }
      topTrim = Math.max(0, first.baseline - edge - first.top);
    }
  }

  if (bottom !== 0) {
    let last = null;
    for (let i = lines.length - 1; i >= 0 && !last; i--) {
      if (lines[i].chunks.length > 0) last = lines[i];
    }
    if (last) {
      const descentBand = last.bottom - last.baseline;
      if (bottom === 1) {
        bottomTrim = Math.max(0, descentBand);
      } else if (bottom === 3) {
        const ink = lineInkExtents(ctx, last, stylesMetrics);
        if (ink) bottomTrim = descentBand - ink[1];
      } else {
        let descent = 0;
        for (const i of lineStyles(last, stylesMetrics.length)) {
          descent = Math.max(descent, stylesMetrics[i].naturalDescent);
        }
        bottomTrim = Math.max(0, descentBand - descent);
      }
    }
  }
  return [topTrim, bottomTrim];
}

/**
 * The layout of a text at a font scale, and the plan its modifiers resolve to.
 * A text with variation modifiers is laid out again with the axes its
 * characters take. Their coverage comes from the layout of the original style
 * at the same size, as upstream computes its range maps before it styles the
 * runs with the axes. Without `vary`, or once the budget of varied runs is
 * spent, `layout` is the layout of the original style and `plan` still serves
 * the other modifiers.
 */
function variedText(ctx, textDraw, scale, fontMap, emCache, vary) {
  const layout = layoutTextAtScale(ctx, textDraw, scale, fontMap, emCache);
  if (!vary) return { layout, plan: null };
  const plan = prepareTextModifiers(textDraw, layout.lines, vary.hosts);
  if (!plan?.varies) return { layout, plan };
  const varied = layoutTextAtScale(
    ctx,
    textDraw,
    scale,
    fontMap,
    emCache,
    { plan, budget: vary.budget },
  );
  if (!varied) {
    plan.varies = false;
    return { layout, plan };
  }
  indexLines(varied.lines, textDraw.modifiers.line_breaks);
  return { layout: varied, plan };
}

function solveFitFontScale(ctx, textDraw, fontMap, emCache, vary) {
  if (textDraw.sizing === 0) return 1;
  const boxWidth = textDraw.width;
  const boxHeight = textDraw.sizing === 2 ? textDraw.height : Infinity;
  let maxSize = 0;
  for (const para of textDraw.paragraphs) {
    for (const { segments } of para.lines) {
      for (const { style, text } of segments) {
        if (!text) continue;
        const size = textDraw.styles[style]?.font_size;
        if (size === Infinity) return 1;
        if (Number.isNaN(size)) continue;
        maxSize = Math.max(maxSize, size);
      }
    }
  }
  if (maxSize <= 1) return 1;

  const trimmed = textDraw.sizing !== 2;
  const fits = (topSize) => {
    const { layout } = variedText(ctx, textDraw, topSize / maxSize, fontMap, emCache, vary);
    const height = layout.totalHeight -
      (trimmed ? layout.topTrim + layout.bottomTrim : 0);
    return layout.maxWidth <= boxWidth && height <= boxHeight;
  };

  let hi = Math.min(Math.floor(maxSize), MAX_FIT_SIZE);
  if (fits(hi)) return hi / maxSize;
  let lo = 1;
  hi--;
  let best = 1;
  while (lo <= hi) {
    const mid = lo + Math.floor((hi - lo) / 2);
    if (fits(mid)) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return best / maxSize;
}

// `widthOf(text, style, index)`, for a text with variation modifiers, is the
// one of breakLineTokens: the cut then measures each character with its axes.
function applyEllipsisToLine(ctx, line, stylesMetrics, maxWidth, widthOf) {
  if (!(maxWidth > 0)) return line;
  const lastChunk = line.chunks[line.chunks.length - 1];
  const styleIdx = lastChunk ? lastChunk.style : 0;
  const sm = stylesMetrics[styleIdx] ?? stylesMetrics[0];
  const ellWidth = measureTextAdvance(ctx, "...", sm);

  const out = [];
  let x = 0;
  // The characters the ellipsis stands in for begin where the kept text ends.
  let nextIndex;
  for (const chunk of line.chunks) {
    nextIndex = chunk.clusters?.at(-1);
    if (x + chunk.width + ellWidth <= maxWidth) {
      out.push(chunk);
      x += chunk.width;
      continue;
    }
    const csm = stylesMetrics[chunk.style] ?? stylesMetrics[0];
    let kept = "";
    let keptW = 0;
    const units = widthOf && chunk.clusters ? chunk.clusters : splitGraphemes(chunk.text);
    for (const unit of units) {
      const ch = typeof unit === "string" ? unit : unit.text;
      const varied = typeof unit === "string" ? null : widthOf(ch, chunk.style, unit.index);
      const cw = varied === null
        ? measureTextAdvance(ctx, ch, csm)
        : withSpacing(varied, ch, csm);
      if (x + keptW + cw + ellWidth > maxWidth) break;
      kept += ch;
      keptW += cw;
    }
    const clusters = chunk.clusters?.filter((c) => c.start + c.text.length <= kept.length);
    if (kept) {
      out.push({ style: chunk.style, text: kept, width: keptW, isSpace: chunk.isSpace, clusters });
      x += keptW;
    }
    nextIndex = clusters?.at(-1) ?? chunk.clusters?.[0];
    break;
  }
  out.push({
    style: styleIdx,
    text: "...",
    width: ellWidth,
    isSpace: false,
    // Why: upstream styles the ellipsis as a run of the style alone, so no
    // variation modifier moves its axes.
    ellipsis: true,
    clusters: indexClusters("...", (nextIndex?.index ?? 0) + (nextIndex?.count ?? 0)),
  });
  return { ...line, chunks: out, width: x + ellWidth, justifyGap: 0 };
}

function drawTextString(ctx, text, x, y, letterSpacing, isStroke) {
  if (!text) return;
  if (!letterSpacing) {
    if (isStroke) ctx.strokeText(text, x, y);
    else ctx.fillText(text, x, y);
    return;
  }
  let cursor = x;
  for (const ch of splitGraphemes(text)) {
    if (isStroke) ctx.strokeText(ch, cursor, y);
    else ctx.fillText(ch, cursor, y);
    cursor += ctx.measureText(ch).width + letterSpacing;
  }
}

// Draw the characters of one chunk a modifier changed. Consecutive characters
// that share a state are still shaped as one string; each other one takes the
// transform about the center of its own advance, as the upstream runtime does.
// `once` replaces every visible character's opacity, for a paint that draws
// the whole chunk alike. A run with its own axes is drawn with them.
function drawModifiedString(ctx, chunk, parts, baseline, sm, isStroke, once, select) {
  const letterSpacing = sm.letterSpacing;
  let start = 0;
  // Whether the font is that of a varied run rather than the chunk's own.
  let varied = false;
  while (start < parts.length) {
    const state = parts[start].state;
    let end = start + 1;
    while (end < parts.length && sameState(state, parts[end].state)) end++;
    const first = parts[start];
    const last = parts[end - 1];
    const text = chunk.text.slice(first.start, last.start + last.text.length);
    // A hidden character stays hidden. Every other takes the opacity of its
    // paint, which draws the whole chunk alike when it has an outline effect.
    const own = state === null ? 1 : state.opacity;
    const opacity = once ?? own;
    if (own > 0) {
      select(Math.min(1, opacity));
      // Why: the axes are set before the run saves its transform, so that a
      // restore brings back a font that agrees with the face again.
      const axes = state?.variation;
      if (axes !== undefined) {
        applyStyleFont(ctx, sm.fontStr, axes, sm.face);
        varied = true;
      } else if (varied) {
        applyStyleFont(ctx, sm.fontStr, sm.variation, sm.face);
        varied = false;
      }
      if (state === null && opacity === 1) {
        drawTextString(ctx, text, first.x, baseline, letterSpacing, isStroke);
      } else if (state === null || (end - start > 1 && isShift(state))) {
        // Why: a shift alone moves a run of characters alike, so it keeps its shaping.
        ctx.save();
        if (state !== null) ctx.translate(state.e, state.f);
        drawTextString(ctx, text, first.x, baseline, letterSpacing, isStroke);
        ctx.restore();
      } else {
        for (let i = start; i < end; i++) {
          const part = parts[i];
          ctx.save();
          ctx.transform(...pivotTransform(state, part.x + part.width / 2, baseline));
          drawTextString(ctx, part.text, part.x, baseline, letterSpacing, isStroke);
          ctx.restore();
        }
      }
    }
    start = end;
  }
  if (varied) applyStyleFont(ctx, sm.fontStr, sm.variation, sm.face);
}

// Why: a glyph modifier contributes to the paint before its alpha is rounded.
// Keep one brush for adjacent runs at the same opacity, before glyph transforms.
function glyphPainter(ctx, helpers, paint, alpha, once, mode, coverage) {
  let current;
  const select = factor => {
    if (factor === current) return;
    helpers.selectPaint(ctx, paint, alpha * factor, mode, coverage);
    current = factor;
  };
  const stroke = paint.width > 0;
  return (chunk, sm, x, baseline, parts) => {
    if (parts) {
      drawModifiedString(ctx, chunk, parts, baseline, sm, stroke, once, select);
    } else {
      select(once ?? 1);
      drawTextString(ctx, chunk.text, x, baseline, sm.letterSpacing, stroke);
    }
  };
}

// Include ink outside a character's advance. Modifiers can put the whole
// run on a curve far from the original line box.
function glyphBounds(glyphs, size) {
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  function include(x, width, baseline, state) {
    const cx = x + width / 2 + (state?.e ?? 0);
    const cy = baseline + (state?.f ?? 0);
    const horizontal = Math.abs(width) / 2 + size;
    const vertical = 2 * size;
    const rx = state ? Math.abs(state.a) * horizontal + Math.abs(state.c) * vertical : horizontal;
    const ry = state ? Math.abs(state.b) * horizontal + Math.abs(state.d) * vertical : vertical;
    left = Math.min(left, cx - rx);
    top = Math.min(top, cy - ry);
    right = Math.max(right, cx + rx);
    bottom = Math.max(bottom, cy + ry);
  }
  for (const { chunk, x, baseline, parts } of glyphs) {
    if (parts) {
      for (const part of parts) include(part.x, part.width, baseline, part.state);
    } else {
      include(x, chunk.width, baseline, null);
    }
  }
  return [left, top, right, bottom];
}

/**
 * Draw a `Draw` command whose `text` field is present.
 * Caller has already applied masks and `shape.transform`.
 */
export function drawText(ctx, shape, helpers, fontMap) {
  const td = shape.text;
  if (!td || !td.styles?.length || !td.paragraphs?.length) return;

  ctx.save();
  ctx.textBaseline = "alphabetic";
  ctx.textAlign = "left";

  const emCache = new Map();
  const faces = fontFacesByMap.get(fontMap);
  // Why: a canvas without the settings property varies a text only through the
  // face prepareFonts loaded for the font of its style.
  const onCanvas = "fontVariationSettings" in ctx;
  const hosts = td.styles.map((style) =>
    onCanvas || typeof faces?.get(style?.font_asset_id)?.variationSettings === "string");
  const variedGroups = td.modifiers?.groups?.some(
    (group) => Array.isArray(group?.variations) && group.variations.length);
  const vary = variedGroups ? { hosts, budget: { left: MAX_VARIATION_RUNS } } : null;
  // Why: a slot that hugs the text was measured from the core's own fit.
  // Fitting into it again with the host's metrics can only find a smaller
  // size, which leaves the dead space the fit was meant to remove.
  const fitFontScale =
    td.overflow === 5
      ? typeof td.fit_font_scale === "number"
        ? td.fit_font_scale
        : solveFitFontScale(ctx, td, fontMap, emCache, vary)
      : 1;
  const varied = variedText(ctx, td, fitFontScale, fontMap, emCache, vary);
  const layout = varied.layout;
  const { stylesMetrics, lines, minY, maxWidth, totalHeight, boxWidth, boxHeight, topTrim } =
    layout;
  if (lines.length === 0) {
    releaseFaces(faces);
    ctx.restore();
    return;
  }

  const fixedBox = td.sizing === 2;
  let scale = 1;
  let xOffset = -boxWidth * (td.origin_x || 0);
  let yOffset = -boxHeight * (td.origin_y || 0);

  // Overflow: 4 = fit (uniform transform scale)
  if (td.overflow === 4) {
    const xScale =
      td.sizing !== 0 && maxWidth > boxWidth && maxWidth > 0
        ? boxWidth / maxWidth
        : 1;
    const baseline = td.fit_from_baseline ? lines[0].baseline - minY : 0;
    const yScale =
      fixedBox && totalHeight > boxHeight && totalHeight > baseline
        ? (boxHeight - baseline) / (totalHeight - baseline)
        : 1;
    if (xScale !== 1 || yScale !== 1) {
      scale = Math.max(0, Math.min(xScale, yScale));
      yOffset += baseline * (1 - scale);
      let minLineX = Infinity;
      for (const l of lines) if (l.startX < minLineX) minLineX = l.startX;
      if (!Number.isFinite(minLineX)) minLineX = 0;
      if (td.align === 2) {
        xOffset += (boxWidth - maxWidth * scale) / 2 - minLineX * scale;
      } else if (td.align === 1) {
        xOffset += boxWidth - maxWidth * scale - minLineX * scale;
      }
    }
  }

  let vAlignOffset = 0;
  if (fixedBox && td.vertical_align !== 0) {
    if (td.vertical_align === 1) {
      vAlignOffset = (boxHeight - totalHeight * scale) / 2;
    } else if (td.vertical_align === 2) {
      vAlignOffset = boxHeight - totalHeight * scale;
    }
    yOffset = -boxHeight * (td.origin_y || 0) + vAlignOffset;
  }

  // Why: a fixed box clips in place while a trimmed automatic box follows its alignment.
  if (td.overflow === 2 && boxWidth > 0 && boxHeight > 0) {
    const slack = fixedBox
      ? 0
      : td.vertical_align === 1
        ? (totalHeight - boxHeight) / 2
        : td.vertical_align === 2
          ? totalHeight - boxHeight
          : 0;
    const clipX = -boxWidth * (td.origin_x || 0);
    const clipY = minY - boxHeight * (td.origin_y || 0) + slack;
    ctx.beginPath();
    ctx.rect(clipX, clipY, boxWidth, boxHeight);
    ctx.clip();
  }

  ctx.translate(xOffset, yOffset);
  if (scale !== 1) ctx.scale(scale, scale);

  // Why: index the original text first so a shortened chunk and its
  // ellipsis retain the correct positions in each modifier range.
  const modifiers = vary
    ? varied.plan
    : td.modifiers
      ? prepareTextModifiers(td, layout.lines)
      : null;
  // Why: the places of a run are measured as the layout measured it, with the
  // axes of its characters. Their font instances are the ones the layout made,
  // so this spends none of its budget: a line is varied as a whole or not at all.
  const advance = (style, text, variation = null) =>
    measureRun(ctx, stylesMetrics, style, text, variation, null);
  const measure = modifiers ? (style, text) => advance(style, text) : null;
  let widthOf = null;
  if (modifiers?.varies) {
    // Why: backgrounds ask for the places of the characters through a measure
    // that knows their style alone.
    modifiers.advance = advance;
    widthOf = (text, style, index) =>
      variedWidth(text, index, style, modifiers, (variation, run) => advance(style, run, variation));
  }

  // Filter / ellipsis lines for overflow modes in fixed box.
  let renderLines = lines;
  if (fixedBox && td.overflow === 1) {
    // hidden: drop lines outside [0, boxHeight] relative to vertical align
    const topBound =
      td.vertical_align === 1
        ? (totalHeight - boxHeight) / 2
        : td.vertical_align === 2
          ? totalHeight - boxHeight
          : 0;
    const bottomBound = topBound + boxHeight;
    renderLines = lines.filter(
      (l) => l.top - minY >= topBound - 0.5 && l.bottom - minY <= bottomBound + 0.5,
    );
  } else if (fixedBox && td.overflow === 3) {
    // ellipsis
    let lastFit = -1;
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].bottom - minY <= boxHeight + 0.5) lastFit = i;
    }
    const ellIdx = lastFit < 0 ? 0 : lastFit;
    const needsEllipsis =
      ellIdx < lines.length - 1 || lines[ellIdx].width > boxWidth + 0.5;
    renderLines = lines.slice(0, ellIdx + 1);
    if (needsEllipsis && renderLines.length > 0) {
      const target = renderLines[renderLines.length - 1];
      renderLines[renderLines.length - 1] = applyEllipsisToLine(
        ctx,
        target,
        stylesMetrics,
        boxWidth,
        widthOf,
      );
      // Re-align the ellipsized line
      const ellLine = renderLines[renderLines.length - 1];
      if (td.align === 1) ellLine.startX = boxWidth - ellLine.width;
      else if (td.align === 2) ellLine.startX = (boxWidth - ellLine.width) / 2;
      else if (td.align === 3 && ellLine.direction === "rtl") {
        ellLine.startX = boxWidth - ellLine.width;
      }
    }
  }

  // Why: backgrounds and lines share the glyphs' trimmed baseline.
  if (topTrim) {
    for (const line of renderLines) {
      line.top -= topTrim;
      line.bottom -= topTrim;
      line.baseline -= topTrim;
    }
  }
  const adornments = prepareTextAdornments(
    td,
    renderLines,
    stylesMetrics,
    (text) => splitGraphemes(text).length,
    modifiers,
    measure,
  );
  const fontMetricsMap = fontMap ? fontMetricsByMap.get(fontMap) : null;
  if (adornments) {
    drawTextBackgrounds(ctx, shape, helpers, adornments);
    drawTextDecorations(ctx, shape, helpers, adornments, fontMetricsMap, false);
  }

  // Why: a glyph outline effect uses the peak opacity of its style once.
  const glyphOnce = (paint, index) =>
    Array.isArray(paint.paths) && modifiers ? peakOpacity(modifiers, index, renderLines) : undefined;
  const groupPaints = helpers.view && td.styles.some(style => style?.paints?.some(p => p.feather));
  const groups = groupPaints ? [] : null;
  for (const line of renderLines) {
    const isRtl = line.direction === "rtl";
    ctx.direction = isRtl ? "rtl" : "ltr";
    const visualChunks = isRtl && line.chunks.length > 1
      ? line.chunks.slice().reverse()
      : line.chunks;
    let cursorX = line.startX;
    for (const chunk of visualChunks) {
      const style = td.styles[chunk.style];
      const sm = stylesMetrics[chunk.style];
      if (!style || !sm) continue;
      if (chunk.isSpace) {
        const count = splitGraphemes(chunk.text).length;
        cursorX += chunk.width + (line.justifyGap || 0) * count;
        continue;
      }
      const parts = modifiers
        ? modifierParts(modifiers, chunk, cursorX, isRtl, text => measure(chunk.style, text), sm.letterSpacing, line)
        : null;
      if (groups) {
        const run = groups[chunk.style] ??= [];
        run.push({ chunk, x: cursorX, baseline: line.baseline, parts, isRtl });
      } else {
        applyStyleFont(ctx, sm.fontStr, sm.variation, sm.face);
        for (const paint of style.paints) {
          const once = glyphOnce(paint, chunk.style);
          if (once === 0) continue;
          const draw = glyphPainter(ctx, helpers, paint, shape.opacity * paint.opacity, once);
          draw(chunk, sm, cursorX, line.baseline, parts);
        }
      }
      cursorX += chunk.width;
    }
  }

  groups?.forEach((glyphs, index) => {
    const sm = stylesMetrics[index];
    let bounds;
    for (const paint of td.styles[index].paints) {
      const once = glyphOnce(paint, index);
      if (once === 0) continue;
      const opacity = shape.opacity * paint.opacity;
      const draw = (target, alpha, mode, coverage) => {
        applyStyleFont(target, sm.fontStr, sm.variation, sm.face);
        const drawGlyph = glyphPainter(target, helpers, paint, alpha, once, mode, coverage);
        for (const { chunk, x, baseline, parts, isRtl } of glyphs) {
          target.direction = isRtl ? "rtl" : "ltr";
          drawGlyph(chunk, sm, x, baseline, parts);
        }
      };
      if (paint.feather) {
        bounds ??= glyphBounds(glyphs, sm.fontSize);
        if (softenText(ctx, helpers, paint, bounds, opacity, draw)) continue;
      }
      draw(ctx, opacity);
    }
  });

  if (adornments) {
    drawTextDecorations(ctx, shape, helpers, adornments, fontMetricsMap, true);
  }

  releaseFaces(faces);
  ctx.restore();
}
