///|
priv struct SvgWriter {
  defs : Array[String]
  body : Array[String]
  filters : Map[String, String]
  mut next_id : Int32
}

///|
fn SvgWriter::new() -> SvgWriter {
  let filters : Map[String, String] = Map([])
  { defs: [], body: [], filters, next_id: 0, }
}

///|
fn SvgWriter::fresh(self : SvgWriter, prefix : String) -> String {
  let id = prefix + self.next_id.to_string()
  self.next_id += 1
  id
}

///|
fn join_strings(parts : Array[String]) -> String {
  let mut out = ""
  for part in parts {
    out += part
  }
  out
}

///|
fn svg_num(v : Double) -> String {
  if !v.is_finite() {
    return "0"
  }
  let rounded = @math.floor(v * 1000.0 + 0.5) / 1000.0
  if rounded == 0.0 {
    "0"
  } else {
    "\{rounded}"
  }
}

///|
fn svg_rgb(c : Array[Double]) -> String {
  let r = @math.floor(clamp01(c[0]) * 255.0 + 0.5).to_int()
  let g = @math.floor(clamp01(c[1]) * 255.0 + 0.5).to_int()
  let b = @math.floor(clamp01(c[2]) * 255.0 + 0.5).to_int()
  "rgb(" + r.to_string() + "," + g.to_string() + "," + b.to_string() + ")"
}

///|
fn svg_stops_markup(stops : Array[(Double, Array[Double])]) -> String {
  let mut out = ""
  for stop in stops {
    let c = clamped_rgba(stop.1)
    out += "<stop offset=\"" +
      svg_num(clamp01(stop.0)) +
      "\" stop-color=\"" +
      svg_rgb(c) +
      "\" stop-opacity=\"" +
      svg_num(c[3]) +
      "\"/>"
  }
  out
}

///|
fn SvgWriter::linear_id(
  self : SvgWriter,
  p : Array[Double],
  stops : Array[(Double, Array[Double])],
  width : Double,
  height : Double,
) -> String {
  let id = self.fresh("pl-f")
  let def = "<linearGradient id=\"" +
    id +
    "\" gradientUnits=\"userSpaceOnUse\" x1=\"" +
    svg_num(p[0] * width) +
    "\" y1=\"" +
    svg_num(p[1] * height) +
    "\" x2=\"" +
    svg_num(p[2] * width) +
    "\" y2=\"" +
    svg_num(p[3] * height) +
    "\">" +
    svg_stops_markup(stops) +
    "</linearGradient>"
  self.defs.push(def)
  id
}

///|
fn SvgWriter::radial_id(
  self : SvgWriter,
  stops : Array[(Double, Array[Double])],
) -> String {
  let id = self.fresh("pl-r")
  let def = "<radialGradient id=\"" +
    id +
    "\" cx=\"0.5\" cy=\"0.5\" r=\"0.5\">" +
    svg_stops_markup(stops) +
    "</radialGradient>"
  self.defs.push(def)
  id
}

///|
fn SvgWriter::shadow_filter(
  self : SvgWriter,
  sh : PaintShadow,
  width : Double,
  height : Double,
) -> String {
  let c = clamped_rgba(sh.color)
  let dx = sh.dx * width
  let dy = sh.dy * height
  let blur = sh.blur * height
  let key = svg_num(dx) +
    "|" +
    svg_num(dy) +
    "|" +
    svg_num(blur) +
    "|" +
    svg_rgb(c) +
    "|" +
    svg_num(c[3])
  match self.filters.get(key) {
    Some(id) => id
    None => {
      let id = self.fresh("pl-s")
      let def = "<filter id=\"" +
        id +
        "\" x=\"-40%\" y=\"-70%\" width=\"180%\" height=\"240%\" color-interpolation-filters=\"sRGB\"><feDropShadow dx=\"" +
        svg_num(dx) +
        "\" dy=\"" +
        svg_num(dy) +
        "\" stdDeviation=\"" +
        svg_num(blur * 0.5) +
        "\" flood-color=\"" +
        svg_rgb(c) +
        "\" flood-opacity=\"" +
        svg_num(c[3]) +
        "\"/></filter>"
      self.defs.push(def)
      self.filters[key] = id
      id
    }
  }
}

///|
fn svg_polygon_points(layer : Layer, width : Double, height : Double) -> String {
  let mut out = ""
  let mut first = true
  for p in layer.points {
    if !first {
      out += " "
    }
    first = false
    out += svg_num(clamp01(p.0) * width) + "," + svg_num(clamp01(p.1) * height)
  }
  out
}

///|
fn SvgWriter::paint_polygon(
  self : SvgWriter,
  layer : Layer,
  width : Double,
  height : Double,
) -> Unit {
  let pts = svg_polygon_points(layer, width, height)
  let mut markup = "<polygon points=\"" + pts + "\""
  match layer.fill {
    PSolid(c) => {
      let cc = clamped_rgba(c)
      markup += " fill=\"" +
        svg_rgb(cc) +
        "\" fill-opacity=\"" +
        svg_num(cc[3]) +
        "\""
    }
    PLinear(p, stops) => {
      let id = self.linear_id(p, stops, width, height)
      markup += " fill=\"url(#" + id + ")\""
    }
    PRadial(e, stops) => {
      let base = paint_base_rgba(PRadial(e, stops))
      markup += " fill=\"" +
        svg_rgb(base) +
        "\" fill-opacity=\"" +
        svg_num(base[3]) +
        "\""
    }
  }
  match layer.shadow {
    Some(sh) => {
      let fid = self.shadow_filter(sh, width, height)
      markup += " filter=\"url(#" + fid + ")\""
    }
    None => ()
  }
  match layer.stroke {
    Some(st) => {
      let c = clamped_rgba(st.color)
      markup += " stroke=\"" +
        svg_rgb(c) +
        "\" stroke-opacity=\"" +
        svg_num(c[3]) +
        "\" stroke-width=\"" +
        svg_num(st.width * height) +
        "\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
    }
    None => ()
  }
  if layer.blend == "screen" {
    markup += " style=\"mix-blend-mode:screen\""
  }
  markup += "/>"
  self.body.push(markup)
}

///|
fn SvgWriter::paint_ellipse(
  self : SvgWriter,
  layer : Layer,
  e : Array[Double],
  stops : Array[(Double, Array[Double])],
  width : Double,
  height : Double,
) -> Unit {
  let id = self.radial_id(stops)
  let cx = e[0] * width
  let cy = e[1] * height
  let rx = (e[2].abs() * width).max(0.1)
  let ry = (e[3].abs() * height).max(0.1)
  let mut markup = "<ellipse cx=\"" +
    svg_num(cx) +
    "\" cy=\"" +
    svg_num(cy) +
    "\" rx=\"" +
    svg_num(rx) +
    "\" ry=\"" +
    svg_num(ry) +
    "\" fill=\"url(#" +
    id +
    ")\""
  match layer.shadow {
    Some(sh) => {
      let fid = self.shadow_filter(sh, width, height)
      markup += " filter=\"url(#" + fid + ")\""
    }
    None => ()
  }
  if layer.blend == "screen" {
    markup += " style=\"mix-blend-mode:screen\""
  }
  markup += "/>"
  self.body.push(markup)
}

///|
fn render_layers_svg(
  layers : Array[Layer],
  width : Double,
  height : Double,
) -> String {
  let w = if width.is_finite() && width > 0.0 { width } else { 1600.0 }
  let h = if height.is_finite() && height > 0.0 { height } else { 900.0 }
  let writer = SvgWriter::new()
  writer.defs.push(
    "<filter id=\"pl-grain\" x=\"0\" y=\"0\" width=\"100%\" height=\"100%\"><feTurbulence type=\"fractalNoise\" baseFrequency=\"0.9\" numOctaves=\"2\" seed=\"7\" stitchTiles=\"stitch\" result=\"n\"/><feColorMatrix in=\"n\" type=\"matrix\" values=\"0 0 0 0 0.98  0 0 0 0 0.93  0 0 0 0 0.82  0.9 0 0 0 -0.2\"/></filter>",
  )
  let bg = scene_background_rgb()
  writer.body.push(
    "<rect width=\"" +
    svg_num(w) +
    "\" height=\"" +
    svg_num(h) +
    "\" fill=\"" +
    svg_rgb(bg) +
    "\"/>",
  )
  for layer in layers {
    match layer.fill {
      PRadial(e, stops) => writer.paint_ellipse(layer, e, stops, w, h)
      _ => writer.paint_polygon(layer, w, h)
    }
  }
  writer.body.push(
    "<rect width=\"" +
    svg_num(w) +
    "\" height=\"" +
    svg_num(h) +
    "\" filter=\"url(#pl-grain)\" opacity=\"0.05\" style=\"mix-blend-mode:soft-light\"/>",
  )
  let style = "<style>@media (max-aspect-ratio: 1/1){#pl-crop{transform:translateX(" +
    svg_num(w * 0.06) +
    "px)}}</style>"
  "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 " +
  svg_num(w) +
  " " +
  svg_num(h) +
  "\" width=\"100%\" height=\"100%\" preserveAspectRatio=\"xMidYMid slice\" aria-hidden=\"true\" focusable=\"false\" style=\"display:block;width:100%;height:100%\"><defs>" +
  join_strings(writer.defs) +
  "</defs>" +
  style +
  "<g id=\"pl-crop\">" +
  join_strings(writer.body) +
  "</g></svg>"
}

///|
fn build_poster_svg(width : Double, height : Double, mode : Int32) -> String {
  let m = clamp_mode(mode)
  let layers = build_layers_typed(0.0, m, m, 1.0, 0.0, 0.0, true)
  render_layers_svg(layers, width, height)
}
