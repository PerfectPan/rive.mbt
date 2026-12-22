///|
test "duplicate DrawRules on one owner uses the last rule and cyclic targets do not hang" {
  // 0: Artboard, 1..4: Shape back, 5..8: Shape front, 9: Node group, 10..13: Shape inner
  // 14: DrawRules #1 -> 15: DrawTarget(back, before)
  // 16: DrawRules #2 -> 17: DrawTarget(front, before)
  let buf = img_header()
  img_add_artboard(buf, 100.0, 100.0)
  img_add_rect_shape(buf, 0U, 1U, 30.0, 50.0, 20.0, 20.0) // id 1 (back)
  img_add_rect_shape(buf, 0U, 5U, 50.0, 50.0, 20.0, 20.0) // id 5 (front)
  // 9: Node group
  img_write_varuint(buf, 2U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 0U)
  img_add_rect_shape(buf, 9U, 10U, 40.0, 50.0, 20.0, 20.0) // id 10 (inner)
  // 14: first DrawRules on group (9), active target = 15
  img_add_draw_rules(buf, 9U, 15U)
  // 15: DrawTarget(drawable=1, placement=0 before)
  img_add_draw_target(buf, 14U, 1U, 0U)
  // 16: second DrawRules on group (9), active target = 17 (must override rule 14)
  img_add_draw_rules(buf, 9U, 17U)
  // 17: DrawTarget(drawable=5, placement=0 before)
  img_add_draw_target(buf, 16U, 5U, 0U)

  let movie = load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings, [])
  let ids = movie.play().picture().draws.map(d => d.id)
  // Back-to-front draw order matches draw_order_test.cpp: front(5), inner(10), back(1)
  assert_eq(ids, [5, 10, 1])

  // Cycle test: A targets B, B targets A; must terminate cleanly without hanging.
  let cbuf = img_header()
  img_add_artboard(cbuf, 100.0, 100.0)
  img_add_rect_shape(cbuf, 0U, 1U, 30.0, 50.0, 20.0, 20.0) // A = 1
  img_add_rect_shape(cbuf, 0U, 5U, 50.0, 50.0, 20.0, 20.0) // B = 5
  img_add_rect_shape(cbuf, 0U, 9U, 70.0, 50.0, 20.0, 20.0) // C = 9 (normal)
  // 13: DrawRules on A -> target 14 (drawable=B, after)
  img_add_draw_rules(cbuf, 1U, 14U)
  img_add_draw_target(cbuf, 13U, 5U, 1U)
  // 15: DrawRules on B -> target 16 (drawable=A, after)
  img_add_draw_rules(cbuf, 5U, 16U)
  img_add_draw_target(cbuf, 15U, 1U, 1U)

  let cyclic = load(Bytes::from_array(cbuf))
  assert_eq(cyclic.info.boards[0].warnings, [])
  let cids = cyclic.play().picture().draws.map(d => d.id)
  assert_eq(cids.contains(9), true)
}
