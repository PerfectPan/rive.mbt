///|
/// Why: one list can drive many paths in a single artboard instance.
const MAX_LIST_PATH_VERTICES : Int32 = 65_536

///|
fn ComponentBindSpec::targets_list_path(
  self : ComponentBindSpec,
  objects : Array[@rive.RivObject],
) -> Bool {
  self.property == 874 && objects.get(self.target) is Some({ kind: 619, .. })
}

///|
/// Why: multiple rows can use one instance. A shared table survives such
/// edits but is never reused by a new instance in a reclaimed slot.
fn VmInstanceRuntime::vertex_inputs(
  self : VmInstanceRuntime,
) -> Map[Int32, VmCell] {
  if self.vertex_symbols is Some(fields) {
    return fields
  }
  let fields : Map[Int32, VmCell] = Map([])
  for c in self.cells {
    if c.kind == "number" && c.symbol_type is (1..<=12) {
      fields[c.symbol_type] = c
    }
  }
  self.vertex_symbols = Some(fields)
  fields
}

///|
/// Why: a ListPath (619) keeps a detached cubic vertex at each position.
/// Remapping a position writes only the symbols declared on its new model.
priv struct ListPathVertex {
  mut symbols : Map[Int32, VmCell]
  mut since : UInt64?
  mut position : Point
  mut incoming : ListTangent
  mut outgoing : ListTangent
}

///|
priv struct ListTangent {
  angle : Double
  distance : Double
}

///|
priv enum ListHandle {
  Incoming
  Outgoing
}

///|
priv struct ListPathState {
  source : VmCell
  slots : Array[ListPathVertex]
  vertices : Array[Vertex]
  mut list_seq : UInt64?
  mut synced_seq : UInt64?
}

///|
/// Why: when a vertex is bound, listeners write in order (shared, side,
/// then point). After that the last actual change wins per channel.
fn ListTangent::update(
  self : ListTangent,
  symbols : Map[Int32, VmCell],
  handle : ListHandle,
  since : UInt64?,
) -> ListTangent {
  // SymbolType values carried by ViewModelProperty.symbolTypeValue (875).
  let (angle, distance, dx, dy) = match handle {
    Incoming => (8, 11, 3, 4)
    Outgoing => (9, 12, 5, 6)
  }
  let x = symbols.get(dx)
  let y = symbols.get(dy)
  let point = if x is None && y is None {
    None
  } else {
    let (px, sx) = match x {
      Some(c) => (c.number, c.changed_seq)
      None => (0.0, 0UL)
    }
    let (py, sy) = match y {
      Some(c) => (c.number, c.changed_seq)
      None => (0.0, 0UL)
    }
    Some((pt(px, py), sx.max(sy)))
  }
  fn channel(
    previous : Double,
    shared : Int32,
    side : Int32,
    multiplier : Double,
    project : (Point) -> Double,
  ) -> Double {
    let mut value = previous
    let mut last = since.unwrap_or(0UL)
    for key in [shared, side] {
      if symbols.get(key) is Some(c) && (since is None || c.changed_seq > last) {
        value = c.number * multiplier
        last = c.changed_seq
      }
    }
    if point is Some((v, seq)) && (since is None || seq > last) {
      project(v)
    } else {
      value
    }
  }
  {
    angle: channel(self.angle, 7, angle, @math.PI / 180.0, p => {
      @math.atan2(p.y, p.x)
    }),
    distance: channel(self.distance, 10, distance, 1.0, p => p.length()),
  }
}

///|
fn ListPathVertex::update(self : ListPathVertex, seq : UInt64) -> Vertex {
  let since = self.since
  self.since = Some(seq)
  let x = match self.symbols.get(1) {
    Some(c) => c.number
    None => self.position.x
  }
  let y = match self.symbols.get(2) {
    Some(c) => c.number
    None => self.position.y
  }
  let p = pt(x, y)
  self.position = p
  self.incoming = self.incoming.update(self.symbols, Incoming, since)
  self.outgoing = self.outgoing.update(self.symbols, Outgoing, since)
  cubic(
    p,
    p.polar(self.incoming.angle, self.incoming.distance),
    p.polar(self.outgoing.angle, self.outgoing.distance),
  )
}

///|
fn ListPathState::refresh(self : ListPathState, seq : UInt64) -> Unit {
  if self.synced_seq == Some(seq) {
    return
  }
  self.vertices.clear()
  for slot in self.slots {
    self.vertices.push(slot.update(seq))
  }
  self.synced_seq = Some(seq)
}

///|
fn Frame::sync_list_path(
  f : Frame,
  store : VmStore,
  id : Int32,
  source : VmCell,
) -> Unit {
  guard source.kind == "list" && source.list_items.length() <= f.list_path_limit else {
    f.list_paths.remove(id)
    return
  }
  let state = match f.list_paths.get(id) {
    Some(prev) if physical_equal(prev.source, source) => prev
    _ => {
      let next : ListPathState = {
        source,
        slots: [],
        vertices: [],
        list_seq: None,
        synced_seq: None,
      }
      f.list_paths[id] = next
      next
    }
  }
  if state.list_seq != Some(source.changed_seq) {
    let mut count = 0
    for item in source.list_items {
      guard store.get_inst(item.inst_id) is Some(inst) else { continue }
      let symbols = inst.vertex_inputs()
      match state.slots.get(count) {
        Some(slot) =>
          if !physical_equal(slot.symbols, symbols) {
            slot.symbols = symbols
            slot.since = None
          }
        None =>
          state.slots.push({
            symbols,
            since: None,
            position: pt(0, 0),
            incoming: { angle: 0.0, distance: 0.0, },
            outgoing: { angle: 0.0, distance: 0.0, },
          })
      }
      count += 1
    }
    state.slots.truncate(count)
    state.list_seq = Some(source.changed_seq)
  }
  state.refresh(store.seq)
}
