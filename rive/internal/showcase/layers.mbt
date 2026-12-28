///|
fn build_layers_typed(
  time_ms : Double,
  from_mode : Int32,
  to_mode : Int32,
  mix : Double,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> Array[Layer] {
  let from = clamp_mode(from_mode)
  let to = clamp_mode(to_mode)
  let t = clamp01(if mix.is_finite() { mix } else { 0.0 })
  let px = clamp_unit(if pointer_x.is_finite() { pointer_x } else { 0.0 })
  let py = clamp_unit(if pointer_y.is_finite() { pointer_y } else { 0.0 })
  let pal = blend_palette(palette_for_mode(from), palette_for_mode(to), t)
  let look = blend_look(look_for_mode(from), look_for_mode(to), t)
  let time = if time_ms.is_finite() { time_ms.max(0.0) } else { 0.0 }
  let sec = if reduced { 0.0 } else { time / 1000.0 }
  let cam = camera_pose(time, look, px, py, reduced)
  let vb = view_basis(cam, 1600.0 / 900.0)
  let pose = boat_pose_for(look, reduced, sec)
  let lb = LayerBuilder::new()
  let horizon = add_sky_layers(lb, vb, pal, look)
  add_sun_layers(lb, vb, pal, look)
  add_cloud_layers(lb, vb, pal, look, reduced, sec)
  add_bird_layers(lb, vb, pal, reduced, sec)
  // Far and middle ridge sheets.
  add_ridge_layers(
    lb,
    "ridge-far",
    vb,
    pal,
    ridge_far_data(),
    -1.2,
    -26.0,
    "ridgeFar",
  )
  add_snow_layers(lb, "snow-far", vb, pal, ridge_far_data(), 7.1, 1.85)
  add_ridge_layers(
    lb,
    "ridge-mid",
    vb,
    pal,
    ridge_mid_data(),
    -1.0,
    -16.8,
    "ridgeMid",
  )
  add_snow_layers(lb, "snow-mid", vb, pal, ridge_mid_data(), 4.9, 1.25)
  add_fir_layers_filtered(lb, vb, pal, "fir-ridge", 0.68, 1.01)
  // Lake surface, reflections and glitter.
  add_water_layers(lb, vb, pal, look, horizon, reduced, sec)
  add_boat_reflection_layers(lb, vb, pal, pose, look)
  // Near headlands stand at the waterline over the lake.
  add_ridge_layers(
    lb,
    "ridge-near-l",
    vb,
    pal,
    ridge_near_left_data(),
    0.0,
    -8.8,
    "ridgeNear",
  )
  add_ridge_layers(
    lb,
    "ridge-near-r",
    vb,
    pal,
    ridge_near_right_data(),
    0.0,
    -8.8,
    "ridgeNear",
  )
  add_fir_layers_filtered(lb, vb, pal, "fir-near", 0.46, 0.68)
  // Islands, their dark water signatures and island pines.
  add_tree_reflection_layers(lb, vb, pal, "tree-refl-island", 0.10, 0.46)
  add_island_layers(
    lb, vb, pal, "island-right", 3.20, -4.20, 2.10, 1.45, 0.78, 701,
  )
  add_island_layers(
    lb, vb, pal, "islet-left", -4.90, -5.40, 1.50, 1.00, 0.55, 733,
  )
  add_fir_layers_filtered(lb, vb, pal, "fir-island", 0.10, 0.46)
  // Sailboat and its lanterns.
  add_boat_layers(lb, vb, pal, pose)
  add_mist_layers(lb, pal, look, horizon, reduced, sec)
  // Foreground cut-paper banks and framing pines.
  add_shore_layers(lb, vb, pal)
  add_reed_layers(
    lb, vb, pal, "reeds-left", -4.70, 3.90, 3.00, 2.40, 0.59, 10, 911,
  )
  add_reed_layers(
    lb, vb, pal, "reeds-right", 4.80, 4.10, 2.90, 2.50, 0.65, 10, 953,
  )
  add_fir_layers_filtered(lb, vb, pal, "fir-fore", 0.0, 0.10)
  add_firefly_layers(lb, vb, pal, look, reduced, sec)
  add_bottom_vignette(lb, pal)
  add_atmosphere_layers(lb, pal)
  lb.layers
}

///|
fn build_layers_json(
  time_ms : Double,
  from_mode : Int32,
  to_mode : Int32,
  mix : Double,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> String {
  let layers = build_layers_typed(
    time_ms, from_mode, to_mode, mix, pointer_x, pointer_y, reduced,
  )
  let items : Array[Json] = []
  for layer in layers {
    items.push(layer_to_json(layer))
  }
  Json::object({
    "width": Json::number(1600.0),
    "height": Json::number(900.0),
    "background": @json.to_json(scene_background_rgb()),
    "grain": Json::number(0.05),
    "focus": @json.to_json(layers_focus(layers)),
    "layers": Json::array(items),
  }).stringify()
}
