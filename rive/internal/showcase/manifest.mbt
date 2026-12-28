///|
fn material_json(
  kind : String,
  slot : String,
  roughness : Double,
  metalness : Double,
  emissive : Double,
  opacity : Double,
) -> Json {
  Json::object({
    "kind": Json::string(kind),
    "slot": Json::string(slot),
    "roughness": Json::number(roughness),
    "metalness": Json::number(metalness),
    "emissive": Json::number(emissive),
    "opacity": Json::number(opacity),
  })
}

///|
fn scene_materials_json() -> Map[String, Json] {
  let m : Map[String, Json] = Map([])
  m["water"] = material_json("water", "waterDeep", 0.18, 0.0, 0.0, 1.0)
  m["ridgeFar"] = material_json("paper", "ridgeFar", 0.92, 0.0, 0.0, 1.0)
  m["ridgeMid"] = material_json("paper", "ridgeMid", 0.90, 0.0, 0.0, 1.0)
  m["ridgeNear"] = material_json("paper", "ridgeNear", 0.90, 0.0, 0.0, 1.0)
  m["snow"] = material_json("paper", "snow", 0.84, 0.0, 0.0, 1.0)
  m["island"] = material_json("paper", "island", 0.92, 0.0, 0.0, 1.0)
  m["islandTop"] = material_json("paper", "islandTop", 0.88, 0.0, 0.0, 1.0)
  m["shore"] = material_json("paper", "shore", 0.95, 0.0, 0.0, 1.0)
  m["reed"] = material_json("paper", "reed", 0.86, 0.0, 0.0, 1.0)
  m["fir"] = material_json("fir", "treeNear", 0.92, 0.0, 0.0, 1.0)
  m["hull"] = material_json("paper", "hull", 0.58, 0.0, 0.0, 1.0)
  m["deck"] = material_json("paper", "deck", 0.70, 0.0, 0.0, 1.0)
  m["hullDark"] = material_json("paper", "hullDark", 0.74, 0.0, 0.0, 1.0)
  m["mast"] = material_json("paper", "mast", 0.64, 0.0, 0.0, 1.0)
  m["sail"] = material_json("paper", "sail", 0.82, 0.0, 0.0, 1.0)
  m["sailSmall"] = material_json("paper", "sailSmall", 0.80, 0.0, 0.0, 1.0)
  m["flag"] = material_json("paper", "flag", 0.76, 0.0, 0.0, 1.0)
  m["lantern"] = material_json("emissive", "lantern", 0.55, 0.0, 2.2, 1.0)
  m["cloud"] = material_json("paper", "cloud", 0.95, 0.0, 0.0, 1.0)
  m["sun"] = material_json("sun", "sun", 0.70, 0.0, 1.0, 1.0)
  m["bird"] = material_json("paper", "bird", 0.88, 0.0, 0.0, 1.0)
  m["mist"] = material_json("mist", "mist", 1.0, 0.0, 0.0, 0.55)
  m
}

///|
fn manifest_meshes_json() -> Array[Json] {
  let out : Array[Json] = []
  for mesh in build_scene_meshes() {
    out.push(
      Json::object({
        "id": Json::string(mesh.id),
        "material": Json::string(mesh.material),
        "positions": @json.to_json(mesh.positions),
        "normals": @json.to_json(mesh.normals),
        "indices": @json.to_json(mesh.indices),
      }),
    )
  }
  out
}

///|
fn manifest_firs_json() -> Array[Json] {
  let out : Array[Json] = []
  for f in fir_instances() {
    out.push(
      Json::object({
        "x": Json::number(f.x),
        "y": Json::number(f.y),
        "z": Json::number(f.z),
        "height": Json::number(f.height),
        "width": Json::number(f.width),
        "rot": Json::number(f.rot),
        "shade": Json::number(f.shade),
        "phase": Json::number(f.phase),
      }),
    )
  }
  out
}

///|
fn manifest_fireflies_json() -> Array[Json] {
  let out : Array[Json] = []
  for f in firefly_seeds() {
    out.push(
      Json::object({
        "x": Json::number(f.x),
        "y": Json::number(f.y),
        "z": Json::number(f.z),
        "phase": Json::number(f.phase),
        "size": Json::number(f.size),
      }),
    )
  }
  out
}

///|
fn manifest_clouds_json() -> Array[Json] {
  let out : Array[Json] = []
  for c in cloud_instances() {
    out.push(
      Json::object({
        "variant": Json::number(c.variant.to_double()),
        "x": Json::number(c.x),
        "y": Json::number(c.y),
        "z": Json::number(c.z),
        "scaleX": Json::number(c.scale_x),
        "scaleY": Json::number(c.scale_y),
        "rot": Json::number(c.rot),
        "phase": Json::number(c.phase),
        "speed": Json::number(c.speed),
        "opacity": Json::number(c.opacity),
      }),
    )
  }
  out
}

///|
fn manifest_core_palette_json() -> Json {
  let p = palette_for_mode(0)
  let o : Map[String, Json] = Map([])
  for key in ["ink", "lake", "ridge", "paper", "ember", "glow"] {
    match p.get(key) {
      Some(rgb) => o[key] = @json.to_json(rgb)
      None => ()
    }
  }
  Json::object(o)
}

///|
fn build_manifest_json() -> String {
  let root = Json::object({
    "version": Json::number(1.0),
    "palette": manifest_core_palette_json(),
    "meshes": Json::array(manifest_meshes_json()),
    "materials": Json::object(scene_materials_json()),
    "instances": Json::object({
      "firs": Json::array(manifest_firs_json()),
      "fireflies": Json::array(manifest_fireflies_json()),
      "clouds": Json::array(manifest_clouds_json()),
    }),
  })
  root.stringify()
}
