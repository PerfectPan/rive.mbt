import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { parseHTML } from "linkedom";
import { connectSiteHome } from "../app/lab/navigation.mjs";
import { toggleClassicList } from "../app/lab/sample-disclosure.mjs";
import { featuredSamples } from "../tools/artboards/featured.mjs";
import { gateBytes } from "../tools/artboards/gate.mjs";
import { pulseBytes } from "../tools/artboards/pulse.mjs";
import { skyBytes } from "../tools/artboards/sky.mjs";

const lab = readFileSync(new URL("../_build/lab/index.html", import.meta.url), "utf8");
const base64 = bytes => Buffer.from(bytes).toString("base64");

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
  assert.match(lab, /id="workbench"/);
  assert.match(lab, /id="featured"/);
  assert.match(lab, /id="moreSamples"/);
  assert.match(lab, /id="classicList"/);
  assert.doesNotMatch(lab, /id="classicSamples"/);
  for (const [name, bytes] of [["sky", skyBytes()], ["pulse", pulseBytes()]]) {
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

test("more samples is a real disclosure with wired toggle behavior", () => {
  const attrs = {};
  const button = { setAttribute: (name, value) => { attrs[name] = value; } };
  const list = { hidden: true };
  assert.equal(toggleClassicList(list, button), true);
  assert.equal(list.hidden, false);
  assert.equal(attrs["aria-expanded"], "true");
  assert.equal(toggleClassicList(list, button), false);
  assert.equal(list.hidden, true);
  assert.equal(attrs["aria-expanded"], "false");
  const app = readFileSync(new URL("../app/lab/app.mjs", import.meta.url), "utf8");
  assert.match(app, /\$\("moreSamples"\)\.onclick = \(\) => toggleClassicList\(\$\("classicList"\), \$\("moreSamples"\)\)/);
});
