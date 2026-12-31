import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { parseHTML } from "linkedom";
import { sceneLighting } from "../app/lab/material.mjs";
import { connectSiteHome } from "../app/lab/navigation.mjs";
import { mountSamples, mountSceneHeader, renderLab } from "../app/lab/ui/_build/js/release/build/lab.js";
import { playback } from "../app/lab/timeline.mjs";
import { bindView } from "../app/lab/view.mjs";
import { flush, labDOM } from "./fixtures/lab-dom.mjs";
import { featuredSamples } from "../tools/artboards/featured.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { tideBytes } from "../tools/artboards/tide.mjs";
import { atlasBytes } from "../tools/artboards/atlas.mjs";
import { floristBytes } from "../tools/artboards/florist.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";

const lab = readFileSync(new URL("../_build/lab/index.html", import.meta.url), "utf8");
const base64 = bytes => Buffer.from(bytes).toString("base64");

test("Lab help and pixel details use named icon buttons that close the native dialog", () => {
  const { document } = parseHTML(renderLab());
  const help = document.getElementById("help");
  assert.equal(help.getAttribute("aria-haspopup"), "dialog");
  assert.equal(help.getAttribute("aria-controls"), "guide");
  for (const id of ["guide", "pixelDialog"]) {
    const dialog = document.getElementById(id);
    const heading = dialog.querySelector('form[method="dialog"]');
    assert.equal(heading.querySelector("h2").id, dialog.getAttribute("aria-labelledby"));
    const close = heading.querySelector('button[type="submit"]');
    assert.equal(close.getAttribute("aria-label"), "关闭");
    assert.ok(close.querySelector("svg"));
    assert.equal(close.textContent.trim(), "");
  }
});

test("Home stays inside the published site and protects recordings without breaking standalone replays", () => {
  const header = lab.match(/<header\b[^>]*>.*?<\/header>/s)[0];
  const home = () => parseHTML(header).document.querySelector("#siteHome");
  const link = home();
  const page = new URL("https://example.org/project/lab/");
  let confirmations = 0;
  connectSiteHome(link, page, () => { confirmations++; return false; });
  assert.equal(new URL(link.getAttribute("href"), page).href, "https://example.org/project/");
  const click = () => new link.ownerDocument.defaultView.Event("click", { cancelable: true });
  assert.equal(link.dispatchEvent(click()), false);
  assert.equal(link.dispatchEvent(Object.assign(click(), { metaKey: true })), true);
  assert.equal(confirmations, 1);

  const replay = home();
  connectSiteHome(replay, new URL("file:///lab/pulse-replay.html"), () => assert.fail("keeps the page open"));
  assert.equal(replay.href, "https://perfectpan.github.io/rive.mbt/");
  assert.equal(replay.target, "_blank");
});

test("the built Lab embeds featured samples in order and keeps the legacy outputs", () => {
  const featured = featuredSamples();
  assert.deepEqual(featured.map(item => item.id), ["aurora", "reef", "foundry"]);
  const order = featured.map(item => lab.indexOf(base64(item.bytes)));
  for (const [index, at] of order.entries()) {
    assert.ok(at >= 0, `featured sample ${featured[index].id} is missing from the built Lab`);
    if (index) assert.ok(at > order[index - 1], "featured samples must follow provider order");
  }
  const shell = renderLab();
  assert.ok(lab.includes(shell));
  assert.match(shell, /id="workbench"/);
  assert.match(shell, /id="sampleShelf"/);
  assert.doesNotMatch(shell, /id="classicSamples"/);
  for (const [name, bytes] of [
    ["sky", skyBytes()], ["pulse", pulseBytes()], ["tide", tideBytes()], ["atlas", atlasBytes()],
    ["florist", floristBytes()],
  ]) {
    assert.ok(lab.includes(base64(bytes)), `missing embedded ${name} sample`);
    assert.deepEqual(readFileSync(new URL("../_build/lab/" + name + ".riv", import.meta.url)), Buffer.from(bytes));
  }
  for (const name of ["sky.mjs", "sky.html", "pulse.json", "pulse-replay.html"]) {
    assert.ok(existsSync(new URL("../_build/lab/" + name, import.meta.url)), `missing _build/lab/${name}`);
  }
});

test("the built Lab embeds the real gate pair and the workbench action definitions", () => {
  const oldBytes = base64(gateBytes(0.75));
  const newBytes = base64(gateBytes(0.9));
  const oldAt = lab.indexOf(oldBytes);
  const newAt = lab.indexOf(newBytes);
  assert.ok(oldAt >= 0 && newAt >= 0, "the built Lab is missing the old/new gate bytes");
  assert.ok(oldAt < newAt, "gatePair must keep old then new");
  assert.match(lab, /wbToolbar/);
  assert.match(lab, /wbTab-/);
  assert.match(lab, /wbPanel/);
});

test("the stage reflects only built-in controls and never samples a local file or comparison", t => {
  const document = labDOM(t, renderLab());
  const reduced = { matches: false };
  window.matchMedia = () => reduced;
  const surround = document.getElementById("surround");
  const source = document.createElement("figure");
  const art = document.createElement("canvas");
  source.append(art);
  const samples = [];
  for (const canvas of surround.children) {
    canvas.getContext = () => ({
      canvas, clearRect() {}, drawImage(target) { samples.push(target); },
    });
  }
  const reflect = sceneLighting(surround);
  const frame = { values: { mood: "soft" }, inputs: [] };
  reflect("aurora", false, source, frame);
  assert.equal(surround.hidden, false);
  reflect("aurora", false, source, frame);
  assert.deepEqual(samples, [art]);
  frame.values.mood = "burst";
  reflect("aurora", false, source, frame);
  assert.deepEqual(samples, [art, art]);
  reflect("local", false, source, frame);
  assert.equal(surround.hidden, true);
  reflect("aurora", true, source, frame);
  assert.equal(surround.hidden, true);
  reduced.matches = true;
  reflect("reef", false, source, frame);
  assert.equal(surround.hidden, true);
  assert.equal(samples.length, 2);

  reduced.matches = false;
  surround.firstElementChild.getContext = () => null;
  sceneLighting(surround)("reef", false, source, frame);
  assert.equal(surround.hidden, true);
});

test("an unloaded Lab offers recovery without exposing controls that require a scene", () => {
  const { document } = parseHTML(renderLab());
  for (const id of ["sceneHeader", "transport", "history", "engines", "explore", "sweep", "compare"]) {
    assert.ok(document.getElementById(id).closest("[hidden]"), id);
  }
  for (const id of ["sampleShelf", "pick", "siteHome"]) {
    assert.equal(document.getElementById(id).closest("[hidden]"), null, id);
  }
});

test("long file names keep their full text and an expanded name belongs only to that file", async t => {
  const document = labDOM(t, renderLab());
  const show = bindView(subscribe => mountSceneHeader(subscribe, () => {}));
  const select = (title, mode = "static", digest = "a".repeat(64)) => show(JSON.stringify({
    title, digest, meta: "800 × 480", boards: ["Sky"], board: 0, machines: [["Sky", ""]],
    clips: [], mode, notice: "", pair: false,
  }));
  const header = document.getElementById("sceneHeader");
  select("x.riv");
  await flush();
  const picker = document.getElementById("mode");
  assert.ok(!header.querySelector("details"));
  const name = '<b>"'.padEnd(251, "x") + ".riv";
  select(name);
  await flush();
  const opened = header.querySelector("details");
  assert.equal(opened.querySelector("summary").getAttribute("title"), name);
  assert.equal(opened.querySelector("h1").textContent, name);
  assert.ok(!opened.querySelector("b"));
  opened.setAttribute("open", "");
  select(name, "m0");
  await flush();
  assert.ok(header.querySelector("details[open]") === opened);
  const replacement = "a".repeat(63) + "b";
  select(name, "m0", replacement);
  await flush();
  assert.ok(!header.querySelector("details[open]"));
  header.querySelector("details").setAttribute("open", "");
  const other = "图".repeat(1020) + ".riv";
  select(other, "m0", replacement);
  await flush();
  assert.equal(header.querySelector("h1").textContent, other);
  assert.ok(!header.querySelector("details[open]"));
  assert.ok(document.getElementById("mode") === picker);
});

test("the Rabbita shelf discloses classic samples and marks only successful file selections", async t => {
  const document = labDOM(t, renderLab());
  const choices = [];
  const catalog = [
    { id: "aurora", name: "极光观测站", topic: "状态切换", image: "", featured: true },
    { id: "sky", name: "山湖天色", topic: "语义选择", image: "", featured: false },
  ];
  const show = bindView(subscribe => mountSamples(JSON.stringify(catalog), subscribe, id => choices.push(id)));
  show("aurora", "", "");
  await flush();
  const button = document.getElementById("moreSamples");
  const list = document.getElementById(button.getAttribute("aria-controls"));
  assert.equal(list.id, "classicList");
  assert.equal(button.getAttribute("aria-expanded"), "false");
  assert.ok(list.hidden);
  button.click();
  await flush();
  assert.equal(button.getAttribute("aria-expanded"), "true");
  assert.equal(list.hidden, false);
  list.querySelector("button").click();
  await flush();
  assert.deepEqual(choices, ["sky"]);
  const selected = () => document.querySelector('#samples [aria-pressed="true"]').dataset.id;
  assert.equal(selected(), "aurora");
  const name = "<b>local</b>.riv";
  show("local", name, "本地文件");
  await flush();
  const local = document.querySelector('#featured [data-id="local"]');
  assert.equal(local.querySelector("b").textContent, name);
  assert.equal(local.querySelectorAll("b").length, 1);
  assert.equal(selected(), "local");
  assert.match(document.getElementById("total").textContent, /1 个精选 · 1 个经典 · 本地文件/);
  show("sky", name, "本地文件");
  await flush();
  assert.equal(selected(), "sky");
  assert.equal(list.hidden, false);
  local.click();
  button.click();
  await flush();
  assert.deepEqual(choices, ["sky", "local"]);
  assert.ok(list.hidden);
  assert.equal(button.getAttribute("aria-expanded"), "false");
});

test("history centers on the recorded prefix and keeps native playback targets mounted", async t => {
  const document = labDOM(t, renderLab());
  mountSceneHeader(() => {}, () => {});
  const steps = Array.from({ length: 40 }, () => ({ op: "advance", seconds: .125 }));
  const live = { log: { steps }, position: 31, pair: true, backup: {} };
  const seeks = [];
  const { drawTimeline } = playback(() => live, index => seeks.push(index), assert.fail, assert.fail);
  const byId = id => document.getElementById(id);
  const cursor = byId("cursor");
  const play = byId("play");
  drawTimeline(true, 3);
  await flush();
  assert.equal(byId("position").textContent, "31 / 40");
  assert.match(byId("historyNote").textContent, /创建新分支/);
  assert.equal(byId("clock").textContent, "3.875 s");
  assert.equal(byId("undo").hidden, false);
  assert.equal(byId("pixels").hidden, false);
  assert.equal(byId("responseJump").textContent, "交互 3");
  const buttons = byId("steps").querySelectorAll("button");
  assert.equal(buttons.length, 22);
  assert.equal(buttons[1].textContent, "… 17");
  assert.equal(byId("steps").querySelector("[aria-current]").querySelector("small").textContent, "31");
  buttons[1].click();
  await flush();
  assert.deepEqual(seeks, [17]);
  live.position = 0;
  live.pair = false;
  live.backup = null;
  drawTimeline(false, 0);
  await flush();
  assert.equal(byId("cursor"), cursor);
  assert.equal(byId("play"), play);
  assert.equal(byId("clock").textContent, "0.000 s");
  assert.ok(byId("home").disabled && byId("undo").hidden && byId("pixels").hidden);
  assert.ok(byId("responseHint").hidden);
  byId("forward").click();
  assert.deepEqual(seeks, [17, 1]);
  live.log.steps = [];
  drawTimeline();
  await flush();
  assert.match(byId("historyNote").textContent, /还没有操作记录/);
  live.backup = {};
  drawTimeline();
  await flush();
  assert.match(byId("historyNote").textContent, /切回原分支/);
});

test("a rejected seek restores the native range value when the rendered position has not changed", async t => {
  const document = labDOM(t, renderLab());
  mountSceneHeader(() => {}, () => {});
  const steps = [{ op: "advance", seconds: .1 }, { op: "advance", seconds: .1 }];
  const live = { log: { steps }, position: 2, pair: false };
  const { drawTimeline } = playback(() => live, async index => {
    assert.equal(index, 1);
    drawTimeline();
    return false;
  }, assert.fail, assert.fail);
  drawTimeline();
  await flush();
  const cursor = document.getElementById("cursor");
  cursor.value = "1";
  await cursor.onchange({ target: cursor });
  await flush();
  assert.equal(document.getElementById("cursor"), cursor);
  assert.equal(document.getElementById("position").textContent, "2 / 2");
  assert.equal(cursor.value, "2");
});
