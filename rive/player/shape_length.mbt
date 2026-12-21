///|
fn ComponentBindSpec::targets_shape_length(
  self : ComponentBindSpec,
  objects : Array[@rive.RivObject],
) -> Bool {
  self.property == 781 && objects.get(self.target) is Some({ kind: 3, .. })
}

///|
priv enum PathRead {
  Current
  Record
  Deferred
}

///|
/// A binding pass shares the solved geometry and measures only the shapes
/// it reads. A second pass can change transforms, vertices or layout.
priv struct ShapeMeasures {
  frame : Frame
  collapsed : Array[Bool]
  worlds : Map[Int32, Matrix]
  sizes : Map[Int32, (Double, Double)]
  lengths : Map[Int32, Double]
}

///|
fn Frame::shape_measures(
  f : Frame,
  media~ : Media = empty_media(),
) -> ShapeMeasures {
  let collapsed = f.compute_collapsed()
  let layout = f.solve_layout(
    f.num(0, 7, 0),
    f.num(0, 8, 0),
    [],
    {},
    collapsed~,
    media~,
  )
  let (frame, worlds) = f.solve_geometry(layout, collapsed)
  { frame, collapsed, worlds, sizes: layout.path_sizes, lengths: Map([]), }
}

///|
/// Why: an invisible shape can defer rebuilding its local paths, except
/// when it supplies a clip. Its world transform can still change.
fn Frame::path_read(f : Frame, id : Int32, record~ : Bool) -> PathRead {
  let live = if record { Record } else { Current }
  let mut at = id
  let mut visible = true
  while at > 0 {
    if f.clip_sources.contains(at) {
      return live
    }
    visible = visible && f.num(at, 18, 1.0) != 0
    at = int_field(f.objects[at], 5, 0)
  }
  if visible {
    live
  } else {
    Deferred
  }
}

///|
/// Shape.length uses the full path in world space, before stroke and trim.
fn ShapeMeasures::length(
  self : ShapeMeasures,
  id : Int32,
  record~ : Bool = false,
) -> Double {
  self.lengths.get_or_init(id, () => {
    let contours : Array[Contour] = []
    let mode = self.frame.path_read(id, record~)
    self.frame.collect_shape_follow_contours(
      id,
      self.worlds,
      self.collapsed,
      contours,
      mode~,
      path_sizes=self.sizes,
    )
    measure_follow_contours(contours).1
  })
}
