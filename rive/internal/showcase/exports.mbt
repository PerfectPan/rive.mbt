///|
/// Return the scene geometry, materials, instances and core palette as JSON.
#export_name("showcaseManifest")
pub fn showcase_manifest() -> String {
  build_manifest_json()
}

///|
/// Return one camera/light/water/boat/firefly/cloud state at `time_ms`.
#export_name("showcaseFrame")
pub fn showcase_frame(
  time_ms : Double,
  from_mode : Int32,
  to_mode : Int32,
  mix : Double,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> String {
  build_frame_json(
    time_ms, from_mode, to_mode, mix, pointer_x, pointer_y, reduced,
  )
}

///|
/// Return the same Paper Lake composition as ordered 2D paper-cut layers.
#export_name("showcaseLayers")
pub fn showcase_layers(
  time_ms : Double,
  from_mode : Int32,
  to_mode : Int32,
  mix : Double,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> String {
  build_layers_json(
    time_ms, from_mode, to_mode, mix, pointer_x, pointer_y, reduced,
  )
}

///|
/// Render a self-contained SVG poster of one scene mode at reduced motion.
#export_name("showcasePosterSvg")
pub fn showcase_poster_svg(
  width : Double,
  height : Double,
  mode : Int32,
) -> String {
  build_poster_svg(width, height, mode)
}
