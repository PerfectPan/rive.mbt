// Verifies StateTransition interpolationType 349=4 (ElasticInterpolator / custom
// interpolator by #350) across 6 real upstream .riv assets, without swallowing
// genuinely unsupported state machine records such as SemanticInput or ScriptedInterpolator.
import assert from "node:assert/strict";
import { Movie } from "../../web/runtime.mjs";

function boardByName(movie, name) {
  const idx = movie.info.boards.findIndex((b) => b.name === name);
  assert.ok(idx >= 0, `artboard not found: ${name}`);
  return [idx, movie.info.boards[idx]];
}

export async function verify(load) {
  // 1. car_widgets_v01.riv: COMPASS has 9 transitions with 349=4; Main_Artboard nests COMPASS
  {
    const m = new Movie(load("car_widgets_v01.riv"));
    const [mainIdx, mainBoard] = boardByName(m, "Main_Artboard");
    const [compIdx, compBoard] = boardByName(m, "COMPASS");
    assert.ok(!mainBoard.warnings.includes("transition interpolation"));
    assert.equal(compBoard.machines[0].unsupported, "");
    m.select(compIdx, -1, 0);
    const p0 = m.picture(0);
    const p1 = m.picture(0.1);
    assert.ok(p0.draws.length > 0 && p1.draws.length > 0);
    m.select(mainIdx, -1, 0);
    assert.ok(m.picture(0.05).draws.length > 0);
  }

  // 2. echo_show_demo.riv: Main_Artboard & weather Kids use 349=4
  {
    const m = new Movie(load("echo_show_demo.riv"));
    for (const name of ["Main_Artboard", "weather Kids"]) {
      const [idx, board] = boardByName(m, name);
      assert.ok(!board.warnings.includes("transition interpolation"), `${name}: unexpected transition interpolation warning`);
      assert.equal(board.machines[0].unsupported, "", `${name}: machine should load`);
      m.select(idx, -1, 0);
      assert.ok(m.picture(0.05).draws.length > 0, `${name}: expected non-empty draws`);
    }
  }

  // 3. hunter_x_demo.riv: button_DB uses 349=4; Main Menu nests button_DB
  {
    const m = new Movie(load("hunter_x_demo.riv"));
    const [menuIdx, menuBoard] = boardByName(m, "Main Menu");
    const [btnIdx, btnBoard] = boardByName(m, "button_DB");
    assert.ok(!menuBoard.warnings.includes("transition interpolation"));
    assert.equal(btnBoard.machines[0].unsupported, "");
    m.select(btnIdx, -1, 0);
    const btnPic = m.picture(0.05);
    assert.equal(btnPic.clips.length, 2);
    assert.ok(btnPic.frames.some((f) => f > 0), "button_DB state machine must advance frames");
    m.select(menuIdx, -1, 0);
    assert.ok(m.picture(0.05).draws.length > 0);
  }

  // 4. semantic/data_binding_lists.riv: listItem uses 349=4; Main legitimately stays SemanticInput
  {
    const m = new Movie(load("semantic/data_binding_lists.riv"));
    const [, mainBoard] = boardByName(m, "Main");
    assert.equal(mainBoard.machines[0].unsupported, "SemanticInput");
    const [itemIdx, itemBoard] = boardByName(m, "listItem");
    assert.equal(itemBoard.machines[0].unsupported, "");
    m.select(itemIdx, -1, 0);
    assert.ok(m.picture(0.05).draws.length > 0);
  }

  // 5. semantic/data_binding_lists_items.riv: listItem uses 349=4
  {
    const m = new Movie(load("semantic/data_binding_lists_items.riv"));
    const [itemIdx, itemBoard] = boardByName(m, "listItem");
    assert.equal(itemBoard.machines[0].unsupported, "");
    m.select(itemIdx, -1, 0);
    assert.ok(m.picture(0.05).draws.length > 0);
  }

  // 6. semantic/simpsons.riv: characterCard & Characters use 349=4; Main legitimately stays SemanticInput
  {
    const m = new Movie(load("semantic/simpsons.riv"));
    const [, mainBoard] = boardByName(m, "Main");
    assert.equal(mainBoard.machines[0].unsupported, "SemanticInput");
    assert.ok(!mainBoard.warnings.includes("transition interpolation"));
    for (const name of ["characterCard", "Characters"]) {
      const [idx, board] = boardByName(m, name);
      assert.ok(!board.warnings.includes("transition interpolation"), `${name}: unexpected warning`);
      assert.equal(board.machines[0].unsupported, "", `${name}: machine should load`);
      m.select(idx, -1, 0);
      assert.ok(m.picture(0.05).draws.length > 0, `${name}: expected non-empty draws`);
    }
  }
}
