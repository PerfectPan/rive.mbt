///|
/// Why: a kind 9 record is only the inert shape slot retained from authored
/// vector files. Nothing else may reference it or share its board with
/// binding, layout, rig, nested, model, tab or listener features.
fn bindable_slot_blocked(kind : Int32) -> Bool {
  kind is (40 | 41 | 43 | 44 | 45 | 46) ||
  kind is (92 | 96) ||
  kind is (82 | 83 | 87 | 88 | 89 | 165) ||
  kind == 409 ||
  kind is (435 | 437 | 439 | 443 | 433 | 432 | 438 | 445) ||
  kind is (446 | 447 | 643) ||
  kind is (114 | 115 | 117 | 118 | 128 | 168 | 169 | 654 | 658 | 669 | 670) ||
  kind is (471 | 474 | 479 | 485 | 487)
}

///|
/// Why: the player retains a property-less kind 9 shape child and reports one
/// BindableProperty warning. Validate every board's slots before allowing only
/// that exact warning on boards with a completed structural proof.
fn check_bindable_slots(source : @rive.RivFile) -> Array[Bool] raise {
  let objects = source.objects
  if !objects.any(obj => obj.kind == 9) {
    return []
  }
  for obj in objects {
    if bindable_slot_blocked(obj.kind) {
      fail("unsupported bindable slot feature " + @rive.type_name(obj.kind))
    }
  }
  let starts = board_starts(objects)
  let flags = Array::makei(starts.length(), fn(_) { false })
  for bi, start in starts {
    let (_, stop) = board_bounds(starts, bi, objects.length())
    let mut comp_stop = stop
    for i = start + 1; i < stop; i = i + 1 {
      if objects[i].kind is (31 | 53) {
        comp_stop = i
        break
      }
    }
    let comp_len = comp_stop - start
    let is_slot = Array::makei(comp_len, fn(_) { false })
    let seen_parents : Map[Int32, Bool] = Map([])
    let mut slot_count = 0
    for i = start + 1; i < stop; i = i + 1 {
      if objects[i].kind == 9 {
        guard i < comp_stop else { fail("misplaced bindable slot") }
        let slot_index = i - start
        let parent = match objects[i].get(5) {
          Some(@rive.Uint(v)) if v > 0U &&
            v <= 8192U &&
            v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
          _ => fail("invalid bindable slot parent")
        }
        guard objects[start + parent].kind == 3 else {
          fail("unsupported bindable slot parent")
        }
        guard !seen_parents.contains(parent) else {
          fail("duplicate bindable slot")
        }
        seen_parents[parent] = true
        is_slot[slot_index] = true
        slot_count += 1
      }
    }
    if slot_count > 0 {
      flags[bi] = true
      for i = start + 1; i < stop; i = i + 1 {
        let obj = objects[i]
        for key in [5, 51, 494] {
          match obj.get(key) {
            Some(@rive.Uint(v)) if v <= 8192U => {
              let target = v.reinterpret_as_int()
              if target < comp_len && is_slot[target] {
                if key == 5 {
                  fail("bindable slot has children")
                } else {
                  fail("bindable slot reference")
                }
              }
            }
            _ => ()
          }
        }
        if obj.kind is (30 | 37) &&
          obj.get(69) is Some(@rive.Uint(v)) &&
          v <= 8192U {
          let target = v.reinterpret_as_int()
          if target < comp_len && is_slot[target] {
            fail("bindable slot reference")
          }
        }
      }
    }
  }
  flags
}
