///|
/// Why: layout, masking and binding records are accepted only as part of
/// a verified, single-artboard enum control with one root binding.
fn tab_fields(kind : Int32) -> Array[Int32] raise {
  match kind {
    438 => [572]
    445 => [578]
    435 => [557]
    439 => [557, 574]
    437 => [4, 566]
    432 => [4, 5, 554, 560]
    668 => [5, 982, 983, 984, 985, 986, 987]
    84 => [67, 181]
    482 | 479 | 487 | 670 => []
    474 => [637]
    447 => [586, 587, 588]
    485 => [653]
    654 => [138, 224]
    658 | 669 => [965]
    42 => [5, 92, 93, 94]
    409 => [4, 5, 7, 8, 494]
    420 =>
      [
        5, 498, 499, 512, 513, 514, 515, 516, 518, 597, 607, 608, 613, 614, 615,
        616, 617, 618, 619, 620, 621, 623, 625, 626, 655, 656,
      ]
    _ => fail("unsupported record \{kind} " + @rive.type_name(kind))
  }
}

///|
/// DataBindContext encodes a path of unsigned IDs. The only legal path in
/// this subset is the sole property of the sole root model.
fn check_enum_binding(obj : @rive.RivObject) -> Unit raise {
  guard obj.get(586) == Some(@rive.Uint(637U)) &&
    obj.get(588) == Some(@rive.Blob(b"\x00\x00")) else {
    fail("unsupported enum binding path or target")
  }
}

///|
/// Why: a clipping source can be projected into every draw. Bound the
/// expansion before the player constructs the display list.
fn check_mask(
  components : Array[@rive.RivObject],
  mask : @rive.RivObject,
) -> Unit raise {
  guard mask.get(92) is Some(@rive.Uint(source)) &&
    components.get(source.reinterpret_as_int()) is Some(shape) &&
    shape.kind == 3 else {
    fail("clipping requires a shape source")
  }
  let mut rectangles = 0
  for obj in components {
    if obj.get(5) == Some(@rive.Uint(source)) {
      match obj.kind {
        7 => rectangles += 1
        20 => ()
        _ => fail("unsupported clipping source")
      }
    }
  }
  guard rectangles == 1 else { fail("clipping requires one rectangle") }
}

///|
fn tab_model(
  movie : @player.Movie,
  defs : Array[@rive.RivObject],
) -> Json raise {
  let count = defs.length() - 5
  guard count >= 2 &&
    count <= 16 &&
    defs[0].kind == 438 &&
    defs[count + 1].kind == 435 &&
    defs[count + 2].kind == 439 &&
    defs[count + 3].kind == 437 &&
    defs[count + 4].kind == 432 else {
    fail("enum tabs require one enum, model, property and instance")
  }
  let property = defs[count + 2]
  let instance = defs[count + 3]
  let slot = defs[count + 4]
  guard property.get(574) == Some(@rive.Uint(0U)) &&
    instance.get(566) == Some(@rive.Uint(0U)) &&
    slot.get(554) == Some(@rive.Uint(0U)) &&
    slot.get(5).unwrap_or(@rive.Uint(0U)) == @rive.Uint(0U) else {
    fail("unsupported enum model reference")
  }
  let board = movie.info.boards[0]
  guard board.view_model_id == 0 &&
    board.machines.length() == 1 &&
    board.machines[0].inputs.is_empty() &&
    board.machines[0].layers <= 32 &&
    movie.info.view_models.length() == 1 &&
    movie.info.view_models[0].properties.length() == 1 else {
    fail("enum tabs require one root machine and one enum property")
  }
  let prop = movie.info.view_models[0].properties[0]
  guard prop.kind == "enum" &&
    prop.enum_values.length() == count &&
    !prop.name.is_empty() &&
    !prop.name.contains("/") else {
    fail("invalid enum property")
  }
  let seen : Set[String] = Set([])
  for i, name in prop.enum_values {
    guard defs[i + 1].kind == 445 && !name.is_empty() && !seen.contains(name) else {
      fail("invalid or duplicate enum value")
    }
    seen.insert(name)
  }
  let player = movie.play(machine=0)
  guard player.vm_get(prop.name) is Some(value) &&
    value.kind == "enum" &&
    seen.contains(value.enum_value) &&
    slot.get(560).unwrap_or(@rive.Uint(0U)) ==
    @rive.Uint(value.enum_index.reinterpret_as_uint()) else {
    fail("missing or invalid initial enum value")
  }
  let nodes = player.semantic_nodes()
  guard nodes.length() >= count && nodes.length() <= count + 1 else {
    fail("enum tabs require one visible semantic node per option")
  }
  {
    "path": prop.name,
    "values": @json.to_json(prop.enum_values),
    "initial": value.enum_value,
    "nodes": @json.to_json(nodes),
  }
}
