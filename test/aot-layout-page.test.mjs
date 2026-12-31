import assert from "node:assert/strict";
import test from "node:test";
import { createCanvas } from "@napi-rs/canvas";
import { compile } from "../packages/aot/compile.mjs";
import { standalonePage } from "../packages/aot/page.mjs";
import { checkedBytes } from "../packages/lab/guard.mjs";
import { atlasBytes } from "../tools/artboards/atlas.mjs";
import { moduleFor } from "./aot-fixtures.mjs";
import { renderControlPage } from "./fixtures/aot-page.mjs";
import { assertStrictPixels } from "./layout-fixtures.mjs";
import { compare } from "./reference.mjs";
import { load } from "./upstream/snapshot.mjs";

test("standalone layout inspection leaves the artboard and playback state untouched", async t => {
  const { code, info } = await compile(load("layout/layout_center.riv"), { static: true });
  const page = standalonePage(Buffer.from(code), info);
  const { createPlayer } = await import(page.match(/"(data:text\/javascript;base64,[\w+/=]+)"/)[1]);
  const player = createPlayer();
  t.after(() => player.dispose());
  const { document, context, frames } = renderControlPage(page, info, player);
  const menu = document.querySelector('select[aria-label="查看布局"]');
  assert.ok(menu);
  assert.equal(menu.options.length, 3);
  assert.match(menu.options[2].textContent, /LayoutComponent1/);
  assert.ok(!page.includes("LayoutComponent1"));
  assert.ok(document.querySelector("#play").hidden);
  assert.equal(frames, 0);
  const state = player.current();
  const pixels = () => Buffer.from(context.getImageData(0, 0, info.width, info.height).data);
  const initial = pixels();
  const select = index => {
    menu.selectedIndex = index;
    menu.onchange();
    return document.querySelectorAll("svg rect");
  };
  assert.equal(select(1).length, 1);
  const [box] = select(2);
  assert.deepEqual(["x", "y", "width", "height"].map(key => Number(box.getAttribute(key))),
    [200, 200, 100, 100]);
  assert.match(document.querySelector("output").value, /200.*200.*100 × 100/);
  assert.equal(select(0).length, 0);
  assert.deepEqual(player.current(), state);
  assert.ok(initial.equals(pixels()));
});

test("a geometry-only control starts with removable outlines over a transparent canvas", async t => {
  const { code, info } = await compile(load("layout/grid_2x2.riv"), { static: true });
  const page = standalonePage(Buffer.from(code), info);
  const { createPlayer } = await import(page.match(/"(data:text\/javascript;base64,[\w+/=]+)"/)[1]);
  const player = createPlayer();
  t.after(() => player.dispose());
  const { document, context } = renderControlPage(page, info, player);
  const menu = document.querySelector('select[aria-label="查看布局"]');
  assert.equal(menu.selectedIndex, 1);
  assert.equal(document.querySelectorAll("svg rect").length, 4);
  assert.match(document.querySelector("output").value, /仅布局数据/);
  menu.selectedIndex = 0;
  menu.onchange();
  assert.equal(document.querySelectorAll("svg rect").length, 0);
  assert.ok(context.getImageData(0, 0, info.width, info.height).data.every(byte => byte === 0));
});

test("Atlas keeps each oversized landscape inside its grid cell", async t => {
  const bytes = checkedBytes(atlasBytes());
  const { info, createPlayer } = await moduleFor(bytes, { static: true });
  const player = createPlayer();
  t.after(() => player.dispose());
  const ctx = createCanvas(info.width, info.height).getContext("2d");
  const [, ...cards] = info.layouts;
  assert.deepEqual(cards.map(box => box.name), ["日出", "帆影", "沙丘", "雨林", "山巅", "星河"]);
  for (const [index, box] of cards.entries()) {
    assert.deepEqual([box.x, box.y, box.width, box.height], [
      (index % 3) * 240, Math.floor(index / 3) * 210, 240, 210,
    ]);
  }
  const frames = await compare(bytes, {
    steps: [{
      dt: 0,
      inspect({ pixels, picture }) {
        assert.deepEqual(info.layouts, picture.layouts);
        player.draw(ctx);
        const actual = ctx.getImageData(0, 0, info.width, info.height).data;
        assert.ok(Buffer.from(actual).equals(Buffer.from(pixels)));
      },
    }],
  });
  assertStrictPixels("Atlas", frames);
});
