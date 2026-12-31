import assert from "node:assert/strict";
import test from "node:test";
import { compile } from "../packages/aot/compile.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { renderControlPage } from "./fixtures/aot-page.mjs";
import { load } from "./upstream/snapshot.mjs";

test("standalone hover uses artboard coordinates and releases the primary pointer", async t => {
  const { code, info } = await compile(load("pointer_events.riv"), { machine: 0 });
  const page = standalonePage(Buffer.from(code), info);
  const { createPlayer } = await import(page.match(/"(data:text\/javascript;base64,[\w+/=]+)"/)[1]);
  const player = createPlayer();
  t.after(() => player.dispose());
  const { document } = renderControlPage(page, info, player);
  const canvas = document.querySelector("canvas");
  const button = document.querySelector("nav button");
  const pressed = () => button.getAttribute("aria-pressed");
  // The canvas is wider than this square artboard. The top-right target
  // toggles only on entry, including the first entry after a cancellation.
  canvas.getBoundingClientRect = () => ({ left: 10, top: 15, width: 600, height: 250 });
  const over = { isPrimary: true, clientX: 397.5, clientY: 52.5 };
  assert.equal(pressed(), "false");
  canvas.onpointermove({ ...over, isPrimary: false });
  assert.equal(pressed(), "false");
  canvas.onpointermove(over);
  assert.equal(pressed(), "true");
  canvas.onpointerleave({ isPrimary: false });
  canvas.onpointermove(over);
  assert.equal(pressed(), "true");
  canvas.onpointerleave(over);
  canvas.onpointermove(over);
  assert.equal(pressed(), "false");
  canvas.onpointercancel(over);
  canvas.onpointermove(over);
  assert.equal(pressed(), "true");
});
