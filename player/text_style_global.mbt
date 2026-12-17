///|
/// Cap on TextStyleGlobal handles instanced for one artboard instance.
const MAX_TEXT_STYLE_HANDLES : Int32 = 256

///|
/// Cap on style instances created for runs that bind to, or list, a style.
const MAX_ON_DEMAND_STYLES : Int32 = 256

///|
/// Cap on runs generated from a view model list for one Text.
const MAX_LIST_TEXT_RUNS : Int32 = 1024

///|
/// Symbol types of the list item properties a list-driven run reads.
const SYMBOL_TEXT_STYLE_NAME : Int32 = 13

///|
const SYMBOL_TEXT_CONTENT : Int32 = 14

///|
const SYMBOL_GLOBAL_TEXT_STYLE : Int32 = 17

///|
/// One run of a Text after its style was resolved against other artboards.
priv struct StyledRun {
  text : String
  style : TextStyleDraw
  /// The style instance drawing the run: a handle's component ID, a negative
  /// on-demand key, or 0 for none of them (one of the Text's own paints).
  key : Int32
  /// The run's component ID, or a negative index for a run made from a list item.
  run_id : Int32
}

///|
/// What the file knows about a text style artboard
/// (`TextStyleShareCache::analyze`).
priv struct TextStyleInfo {
  /// First TextStylePaint of the artboard; -1 when it is not a text style.
  paint_id : Int32
  /// The default state machine has listeners, binds or a state beyond
  /// Entry, Any and Exit. Runs then get an instance of the style each.
  mut has_machine : Bool
  /// The default state machine has pointer listeners with no target.
  mut listens : Bool
}

///|
fn empty_text_style_info() -> TextStyleInfo {
  { paint_id: -1, has_machine: false, listens: false, }
}

///|
/// Return the component ID of the first TextStylePaint (137) or TextStyle (573)
/// in `board`, or `-1` when the artboard is not a text style.
fn first_text_style_paint_id(board : Board) -> Int32 {
  for id in 1..<board.frame.objects.length() {
    if is_text_style_kind(board.frame.objects[id].kind) {
      return id
    }
  }
  -1
}

///|
fn analyze_text_style(board : Board) -> TextStyleInfo {
  let info : TextStyleInfo = {
    paint_id: first_text_style_paint_id(board),
    has_machine: false,
    listens: false,
  }
  if info.paint_id < 0 {
    return info
  }
  guard board.machines.get(board.info.default_machine) is Some(m) else {
    return info
  }
  if m.unsupported != "" {
    return info
  }
  if !m.listener_defs.is_empty() {
    info.has_machine = true
  }
  for def in m.listener_defs {
    if def.target < 0 && listener_has_pointer_triggers(def) {
      info.listens = true
    }
  }
  for layer in m.layers {
    for state in layer.states {
      if state.kind != 62 && state.kind != 63 && state.kind != 64 {
        info.has_machine = true
      }
      for arc in state.edges {
        if !arc.vm_conditions.is_empty() ||
          !arc.fire_actions.is_empty() ||
          !arc.actions.is_empty() {
          info.has_machine = true
        }
      }
    }
  }
  info
}

///|
/// Whether `boards[idx]` is an artboard that carries a text style.
fn is_text_style_board(boards : Array[Board], idx : Int32) -> Bool {
  boards.get(idx) is Some(board) && board.style_info.paint_id > 0
}

///|
/// One live instance of a style artboard: its pose, its own view model
/// instance and its default state machine. A handle owns one, or one is made
/// for runs. Nothing in it is shared with another player or the source artboard.
priv struct StyleInstance {
  board_idx : Int32
  frame : Frame
  /// The style's own view model instance; -1 reads the host's data directly.
  vm_inst_id : Int32
  /// Whether dropping this instance also drops `vm_inst_id`. A handle lends
  /// its child instance to a style that shares its view model.
  owns_vm : Bool
  /// The list item between the style's view model and the host's data.
  item_inst_id : Int32
  applied_once : Set[Int32]
  bind_sync : Map[Int32, BindSync]
  machine : NestedMachineState?
  pointer : PointerState
}

///|
/// Create the instance of the style artboard `board_idx`. `vm_inst_id` is a
/// borrowed view model instance, -1 for none, or -2 to create the view model's
/// default instance (TextStyleGlobal::acquireStyle).
fn StyleInstance::new(
  boards : Array[Board],
  board_idx : Int32,
  store : VmStore,
  vm_inst_id~ : Int32 = -2,
  item_inst_id~ : Int32 = -1,
) -> StyleInstance {
  let board = boards[board_idx]
  let machine = match board.machines.get(board.info.default_machine) {
    Some(m) if m.unsupported == "" => {
      let eases : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([])
      Some({
        machine: m,
        cursors: m.layers.map(layer => Cursor::new(layer, eases~)),
        values: m.inputs.map(input => input.initial),
        vm_listener_consumed: Map([]),
        synced_inputs: Map([]),
      })
    }
    _ => None
  }
  let mut owns_vm = false
  let own_vm = if vm_inst_id == -2 {
    owns_vm = true
    if board.view_model_id >= 0 {
      store.instantiate_default(board.view_model_id)
    } else {
      -1
    }
  } else {
    vm_inst_id
  }
  {
    board_idx,
    frame: {
      ..board.frame,
      pose: {},
      text_overrides: {},
      template_once: {},
      styled_runs: {},
      eases: Map([]),
      triggers: TriggerChanges::new(),
    },
    vm_inst_id: own_vm,
    owns_vm,
    item_inst_id,
    applied_once: Set([]),
    bind_sync: Map([]),
    machine,
    pointer: PointerState::new(),
  }
}

///|
/// The data context of a style instance: its own view model, the list item it
/// reads, then the host's (`TextStyleInstance::bind`).
fn StyleInstance::context(
  self : StyleInstance,
  store : VmStore,
  host_ctx : Array[Int32],
) -> Array[Int32] {
  let ctx : Array[Int32] = []
  if self.vm_inst_id >= 0 && store.get_inst(self.vm_inst_id) is Some(_) {
    ctx.push(self.vm_inst_id)
  }
  if self.item_inst_id >= 0 && store.get_inst(self.item_inst_id) is Some(_) {
    ctx.push(self.item_inst_id)
  }
  for cid in host_ctx {
    if !ctx.contains(cid) {
      ctx.push(cid)
    }
  }
  ctx
}

///|
fn StyleInstance::apply_bindings(
  self : StyleInstance,
  boards : Array[Board],
  store : VmStore,
  host_ctx : Array[Int32],
) -> Unit {
  apply_board_bindings(
    boards[self.board_idx],
    self.frame,
    store,
    self.context(store, host_ctx),
    self.applied_once,
    self.bind_sync,
  )
}

///|
/// Run the style's default state machine for one step, then let transitions
/// it unblocked follow in the same tick (`advanceAndApply`).
fn StyleInstance::advance(
  self : StyleInstance,
  boards : Array[Board],
  store : VmStore,
  host_ctx : Array[Int32],
  queue : EventQueue?,
  dt : Double,
  source_path : String,
) -> Array[EventRecord] {
  let bubble_out : Array[EventRecord] = []
  guard self.machine is Some(sm) else { return bubble_out }
  let board = boards[self.board_idx]
  let ctx = self.context(store, host_ctx)
  let local_pending : Array[EventRecord] = []
  evaluate_nested_machine(
    board,
    self.frame,
    sm,
    [],
    source_path,
    Some(dt),
    false,
    store,
    ctx,
    queue,
    local_pending,
    bubble_out,
  )
  let mut pass = 0
  while pass < MAX_SETTLE_PASSES &&
        machine_can_transition(
          board,
          self.frame,
          sm.machine,
          sm.cursors,
          sm.values,
          board.clips,
          store,
          ctx,
        ) {
    evaluate_nested_machine(
      board,
      self.frame,
      sm,
      [],
      source_path,
      Some(0.0),
      false,
      store,
      ctx,
      queue,
      local_pending,
      bubble_out,
    )
    pass += 1
  }
  bubble_out
}

///|
fn StyleInstance::collect_vm_roots(
  self : StyleInstance,
  roots : Array[Int32],
) -> Unit {
  if self.vm_inst_id >= 0 {
    roots.push(self.vm_inst_id)
  }
}

///|
/// A TextStyleGlobal (1101) of the host board and the style artboard it draws.
priv struct TextStyleGlobalSlot {
  handle_id : Int32
  /// The Text the handle is a child of. Only its runs may draw the handle.
  text_id : Int32
  authored_board : Int32
  /// The artboard instanced; None until one resolves.
  mut instance : StyleInstance?
  /// The handle's child 437 ViewModelInstance: the exposed values of the
  /// authored style, kept in step with the host.
  mut local_vm : NestedVmRuntime?
  local_vm_spec : NestedVmSpec?
}

///|
/// An input of an on-demand style that follows the handle its values came
/// from (`TextStyleInstance::InputLink`).
priv struct StyleInputLink {
  /// The property in both view model instances.
  prop : Int32
  /// The `ViewModelInstanceValue` kind of the value both cells hold.
  kind : Int32
  /// The handle's value when it was last copied.
  mut seen : @rive.RivValue
}

///|
/// A style instanced for runs that bind to it or list it, because no handle
/// on their Text shows it (`TextStyleOnDemand`). Each Text has its own, as
/// upstream keeps them on the Text (`Text::m_onDemandStyles`).
priv struct OnDemandStyle {
  /// The Text whose runs draw the instance.
  text : Int32
  source : Int32
  /// The list item the instance reads, or -1.
  item : Int32
  /// The one run that owns the instance, or -1 when runs share it.
  owner : Int32
  mut used : Bool
  instance : StyleInstance
  /// The view model instance the instance's values started from: the one of
  /// the handle on the same Text that shows `source`. -1 for none.
  values_inst : Int32
  /// The inputs that still follow `values_inst`.
  inputs : Array[StyleInputLink]
}

///|
/// The global text styles of one artboard instance: the player's board, a
/// nested artboard or a list row.
priv struct TextStyles {
  boards : Array[Board]
  /// Board indices from this instance up to the root. A binding cannot select
  /// one of them as a style (`ArtboardReferencer::findArtboard`).
  ancestors : Array[Int32]
  handles : Array[TextStyleGlobalSlot]
  on_demand : Array[OnDemandStyle]
  /// Texts to resolve: those with a handle, a list source or a bound run.
  texts : Array[Int32]
  /// Text (134) and its binding to a list (property 932).
  list_binds : Array[(Int32, ComponentBindSpec)]
  /// Run (135), its Text and the binding of its styleId (272).
  run_binds : Array[(Int32, Int32, ComponentBindSpec)]
  /// A dropped instance left a view model instance for the caller to reclaim.
  mut dropped_vm : Bool
  /// Some instance has pointer listeners that watch the runs drawn with it.
  mut listens : Bool
}

///|
fn empty_text_styles() -> TextStyles {
  {
    boards: [],
    ancestors: [],
    handles: [],
    on_demand: [],
    texts: [],
    list_binds: [],
    run_binds: [],
    dropped_vm: false,
    listens: false,
  }
}

///|
fn is_text_style_global_parent_kind(kind : Int32) -> Bool {
  kind == 134 || kind == 569
}

///|
/// The handle's child 437 ViewModelInstance and the scalar values it overrides.
fn extract_text_style_global_vm(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  handle_id : Int32,
) -> NestedVmSpec? {
  for child_id in children[handle_id] {
    let child = objects[child_id]
    if child.kind != 437 {
      continue
    }
    let vm_id = int_field(child, 566, -1)
    if vm_id < 0 {
      continue
    }
    let props : Array[NestedVmPropSpec] = []
    for sub_id in children[child_id] {
      let sub = objects[sub_id]
      let prop_key = nested_vm_prop_key(sub.kind)
      if prop_key >= 0 {
        let prop_id = int_field(sub, 554, -1)
        if prop_id >= 0 {
          props.push({
            comp_id: sub_id,
            prop_id,
            kind: sub.kind,
            write_back: false,
          })
        }
      }
    }
    return Some({ vm_id, props, has_write_back: false, })
  }
  None
}

///|
fn TextStyles::new(
  boards : Array[Board],
  ancestors~ : Array[Int32] = [],
  board~ : Board,
) -> TextStyles {
  let objs = board.frame.objects
  let handles : Array[TextStyleGlobalSlot] = []
  let texts : Array[Int32] = []
  let list_binds : Array[(Int32, ComponentBindSpec)] = []
  let run_binds : Array[(Int32, Int32, ComponentBindSpec)] = []
  let add_text = fn(text_id : Int32) -> Unit {
    if !texts.contains(text_id) {
      texts.push(text_id)
    }
  }
  for id in 1..<objs.length() {
    if objs[id].kind == 1101 && handles.length() < MAX_TEXT_STYLE_HANDLES {
      handles.push({
        handle_id: id,
        text_id: int_field(objs[id], 5, 0),
        authored_board: int_field(objs[id], 493, -1),
        instance: None,
        local_vm: None,
        local_vm_spec: extract_text_style_global_vm(
          objs,
          board.frame.children,
          id,
        ),
      })
      add_text(int_field(objs[id], 5, 0))
    }
  }
  for bind in board.bindings {
    guard objs.get(bind.target) is Some(target) else { continue }
    if bind.property == 932 && target.kind == 134 {
      list_binds.push((bind.target, bind))
      add_text(bind.target)
    } else if bind.property == 272 && target.kind == 135 {
      let text_id = int_field(target, 5, 0)
      run_binds.push((bind.target, text_id, bind))
      add_text(text_id)
    }
  }
  if handles.is_empty() && list_binds.is_empty() && run_binds.is_empty() {
    return empty_text_styles()
  }
  {
    boards,
    ancestors,
    handles,
    on_demand: [],
    texts,
    list_binds,
    run_binds,
    dropped_vm: false,
    listens: false,
  }
}

///|
/// A handle's child 437 ViewModelInstance starts from the view model's default
/// instance so the properties it does not override keep their defaults
/// (`File::completeViewModelProperties`), then takes the host's values.
fn alloc_global_style_local_vm(
  spec : NestedVmSpec,
  host_frame : Frame,
  store : VmStore,
) -> NestedVmRuntime? {
  let inst_id = store.instantiate_default(spec.vm_id)
  if inst_id < 0 {
    return None
  }
  let rt : NestedVmRuntime = {
    spec,
    inst_id,
    synced_vals: Array::make(spec.props.length(), None),
    synced_seqs: Array::make(spec.props.length(), 0UL),
    synced_steps: Array::make(spec.props.length(), 0UL),
    wrote_parent: Array::make(spec.props.length(), false),
  }
  sync_nested_vm_from_parent(rt, host_frame, store)
  Some(rt)
}

///|
/// The artboard a handle's artboardId (493) names now: the bound value, or the
/// authored one when unbound or cleared. -1 is the cleared sentinel.
fn TextStyleGlobalSlot::requested_board(
  self : TextStyleGlobalSlot,
  host_frame : Frame,
) -> Int32 {
  guard host_frame.pose.get((self.handle_id, 493)) is Some(raw) else {
    return self.authored_board
  }
  if raw is @rive.Uint(0xFFFF_FFFFU) {
    return -1
  }
  let value = number(Some(raw), -1.0)
  if value < 0.0 || value > 2147483647.0 {
    -1
  } else {
    value.to_int()
  }
}

///|
/// Phase 1 of an update: forget the on-demand styles no run used last time and
/// instance whichever artboard each handle draws now. Returns true when a view
/// model instance was dropped and should be reclaimed before more are made.
fn TextStyles::resolve(
  self : TextStyles,
  host_frame : Frame,
  store : VmStore,
) -> Bool {
  if self.boards.is_empty() {
    return false
  }
  let mut dropped = self.dropped_vm
  self.dropped_vm = false
  if !self.on_demand.is_empty() {
    let kept : Array[OnDemandStyle] = []
    for od in self.on_demand {
      if od.used {
        kept.push(od)
      } else if od.values_inst >= 0 ||
        (od.instance.owns_vm && od.instance.vm_inst_id >= 0) {
        dropped = true
      }
    }
    self.on_demand.clear()
    for od in kept {
      self.on_demand.push(od)
    }
  }
  for slot in self.handles {
    if slot.resolve(self.boards, self.ancestors, host_frame, store) {
      dropped = true
    }
  }
  self.refresh_listens()
  dropped
}

///|
fn TextStyleGlobalSlot::resolve(
  self : TextStyleGlobalSlot,
  boards : Array[Board],
  ancestors : Array[Int32],
  host_frame : Frame,
  store : VmStore,
) -> Bool {
  if self.local_vm_spec is Some(spec) {
    match self.local_vm {
      Some(rt) => sync_nested_vm_from_parent(rt, host_frame, store)
      None =>
        self.local_vm = alloc_global_style_local_vm(spec, host_frame, store)
    }
  }
  let requested = self.requested_board(host_frame)
  let mut target = -1
  if requested == -1 {
    // Why: the cleared value is the property set to no artboard. A run cannot
    // shape without a paint, so it reverts to the authored style instead.
    target = self.authored_board
  } else if is_text_style_board(boards, requested) &&
    !ancestors.contains(requested) {
    target = requested
  } else if self.instance is None {
    // Why: onAddedClean instances the authored style before the first binding
    // runs, so a binding naming no text style keeps it. Later ones keep the
    // current style instead (TextStyleGlobal::updateArtboard).
    target = self.authored_board
  }
  if !is_text_style_board(boards, target) {
    target = -1
  }
  if target < 0 || (self.instance is Some(inst) && inst.board_idx == target) {
    return false
  }
  let mut dropped = false
  if self.instance is Some(old) && old.owns_vm && old.vm_inst_id >= 0 {
    dropped = true
  }
  // Why: the child instance only holds the exposed values of the style it was
  // authored for. Another style, or one with another view model, reads a
  // default instance of its own view model (TextStyleGlobal::acquireStyle).
  let vm_id = boards[target].view_model_id
  let own_vm = match self.local_vm {
    Some(rt) if vm_id >= 0 && rt.spec.vm_id == vm_id => rt.inst_id
    _ => -2
  }
  self.instance = Some(
    StyleInstance::new(boards, target, store, vm_inst_id=own_vm),
  )
  dropped
}

///|
fn TextStyles::refresh_listens(self : TextStyles) -> Unit {
  let mut listens = false
  for slot in self.handles {
    if slot.instance is Some(inst) &&
      self.boards[inst.board_idx].style_info.listens &&
      inst.machine is Some(_) {
      listens = true
    }
  }
  for od in self.on_demand {
    if self.boards[od.instance.board_idx].style_info.listens &&
      od.instance.machine is Some(_) {
      listens = true
    }
  }
  self.listens = listens
}

///|
/// Drop every instance so the next update builds them against the new store
/// (`Player::reset_view_model`).
fn TextStyles::release(self : TextStyles) -> Unit {
  if self.boards.is_empty() {
    return
  }
  for slot in self.handles {
    slot.instance = None
    slot.local_vm = None
  }
  self.on_demand.clear()
  self.dropped_vm = false
  self.listens = false
}

///|
fn TextStyles::collect_vm_roots(
  self : TextStyles,
  roots : Array[Int32],
) -> Unit {
  if self.boards.is_empty() {
    return
  }
  for slot in self.handles {
    if slot.instance is Some(inst) {
      inst.collect_vm_roots(roots)
    }
    if slot.local_vm is Some(rt) {
      roots.push(rt.inst_id)
    }
  }
  for od in self.on_demand {
    // Why: the values the instance still follows live in another view model
    // instance. It must stay alive as long as this one, or its slot could be
    // reused and read as the source.
    od.instance.collect_vm_roots(roots)
    if od.values_inst >= 0 {
      roots.push(od.values_inst)
    }
  }
}

///|
/// A resolved run before the values of its style were read.
priv struct PendingRun {
  text : String
  key : Int32
  run_id : Int32
}

///|
/// Phase 2 of an update: apply each style's bindings, resolve the runs of the
/// Texts that use one, advance the style machines on a tick, and publish the
/// resolved runs into the host frame. Reading a frame never gets here without
/// a tick, so the machines only move when time does.
fn TextStyles::evaluate(
  self : TextStyles,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
  queue : EventQueue?,
  tick : Double?,
  source_path : String,
) -> Unit {
  if self.boards.is_empty() {
    return
  }
  for slot in self.handles {
    if slot.instance is Some(inst) {
      inst.apply_bindings(self.boards, store, host_ctx)
    }
  }
  // Why: the handles' bindings just ran, so their inputs are current before
  // an instance that follows them applies its own (`updateHostedDataBinds`).
  for od in self.on_demand {
    od.sync_inputs(store)
    od.instance.apply_bindings(self.boards, store, host_ctx)
    od.used = false
  }
  let pending : Array[(Int32, Array[PendingRun])] = []
  for text_id in self.texts {
    if self.resolve_runs(text_id, host_frame, host_ctx, store) is Some(runs) {
      pending.push((text_id, runs))
    } else {
      host_frame.styled_runs.remove(text_id)
    }
  }
  if tick is Some(dt) {
    for slot in self.handles {
      if slot.instance is Some(inst) {
        ignore(
          inst.advance(self.boards, store, host_ctx, queue, dt, source_path),
        )
      }
    }
    for od in self.on_demand {
      ignore(
        od.instance.advance(
          self.boards,
          store,
          host_ctx,
          queue,
          dt,
          source_path,
        ),
      )
    }
  }
  for entry in pending {
    let (text_id, runs) = entry
    let out : Array[StyledRun] = []
    for run in runs {
      if self.style_draw(run.key, text_id, host_frame, host_ctx, store)
        is Some(style) {
        out.push({ text: run.text, style, key: run.key, run_id: run.run_id, })
      }
    }
    if out.is_empty() {
      host_frame.styled_runs.remove(text_id)
    } else {
      host_frame.styled_runs[text_id] = out
    }
  }
}

///|
fn TextStyles::instance_draw(
  self : TextStyles,
  inst : StyleInstance,
  key : Int32,
  host_ctx : Array[Int32],
  store : VmStore,
) -> TextStyleDraw? {
  let paint_id = self.boards[inst.board_idx].style_info.paint_id
  if paint_id <= 0 {
    return None
  }
  inst.apply_bindings(self.boards, store, host_ctx)
  // Why: the paint lives under the style artboard, not a Text: its shape
  // paints keep their own blend mode, so the owner is the artboard.
  Some({ ..inst.frame.resolve_text_style(paint_id, 0), id: key, })
}

///|
/// The paint values of the style a run's key names.
fn TextStyles::style_draw(
  self : TextStyles,
  key : Int32,
  text_id : Int32,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
) -> TextStyleDraw? {
  if key > 0 {
    if host_frame.objects.get(key) is Some(obj) && is_text_style_kind(obj.kind) {
      return Some(host_frame.resolve_text_style(key, text_id))
    }
    for slot in self.handles {
      if slot.handle_id == key && slot.instance is Some(inst) {
        return self.instance_draw(inst, key, host_ctx, store)
      }
    }
    return None
  }
  if key <= -2 && on_demand_index(key) < self.on_demand.length() {
    let od = self.on_demand[on_demand_index(key)]
    return self.instance_draw(od.instance, key, host_ctx, store)
  }
  None
}

///|
/// On-demand styles are keyed at or below -2, because -1 names no style.
fn on_demand_key(index : Int32) -> Int32 {
  -2 - index
}

///|
fn on_demand_index(key : Int32) -> Int32 {
  -2 - key
}

///|
/// The `ViewModelInstanceValue` kind of a cell's value when it is one both
/// `copyValuesFrom` and `syncInputs` handle: number, boolean, string, color,
/// enum, trigger or symbol list index. -1 for the other kinds.
fn style_value_kind(cell : VmCell) -> Int32 {
  match cell.prop_kind {
    431 => 442
    443 => 433
    448 => 449
    440 => 426
    439 | 509 | 511 => 432
    502 => 501
    564 => 566
    _ => -1
  }
}

///|
/// Start the instance's values from its values source
/// (`TextStyleInstance::copyValuesFrom`): each scalar of one kind both
/// instances hold takes the handle's value once, and an input then follows
/// the handle. Nothing is written back.
fn OnDemandStyle::copy_values(self : OnDemandStyle, store : VmStore) -> Unit {
  guard self.values_inst >= 0 &&
    store.get_inst(self.values_inst) is Some(from) &&
    store.get_inst(self.instance.vm_inst_id) is Some(to) &&
    store.catalog.models.get(to.vm_id) is Some(model) else {
    return
  }
  for i, from_cell in from.cells {
    let kind = style_value_kind(from_cell)
    guard kind >= 0 &&
      from_cell.present &&
      to.cells.get(i) is Some(to_cell) &&
      to_cell.present &&
      style_value_kind(to_cell) == kind &&
      read_cell_vm_prop_value(from_cell, kind) is Some(value) else {
      continue
    }
    // Why: the values are this instance's from its first frame, not a change
    // its machine or conditions should see.
    apply_parent_vm_prop_to_cell(store, to_cell, kind, value, bump_seq=false)
    if model.properties.get(i) is Some(prop) && prop.input {
      self.inputs.push({ prop: i, kind, seen: value, })
    }
  }
}

///|
/// Copy each input whose value in the values source changed since it was last
/// copied (`TextStyleInstance::syncInputs`). What this instance's own machine
/// wrote stays, until the handle's value itself changes.
fn OnDemandStyle::sync_inputs(self : OnDemandStyle, store : VmStore) -> Unit {
  guard !self.inputs.is_empty() &&
    self.values_inst >= 0 &&
    store.get_inst(self.values_inst) is Some(from) &&
    store.get_inst(self.instance.vm_inst_id) is Some(to) else {
    return
  }
  for link in self.inputs {
    guard from.cells.get(link.prop) is Some(from_cell) &&
      to.cells.get(link.prop) is Some(to_cell) &&
      read_cell_vm_prop_value(from_cell, link.kind) is Some(value) &&
      value != link.seen else {
      continue
    }
    link.seen = value
    apply_parent_vm_prop_to_cell(
      store,
      to_cell,
      link.kind,
      value,
      bump_seq=true,
    )
  }
}

///|
/// The style a list item or a bound run names: the Text's handle when it shows
/// that artboard without keeping state, else an on-demand instance that runs
/// sharing it share (`Text::globalStyleReference`). Returns -1 when the value
/// names no text style.
fn TextStyles::style_for(
  self : TextStyles,
  text_id : Int32,
  board_value : Int32,
  owner : Int32,
  item : Int32,
  store : VmStore,
) -> Int32 {
  if !is_text_style_board(self.boards, board_value) ||
    self.ancestors.contains(board_value) {
    return -1
  }
  let has_machine = self.boards[board_value].style_info.has_machine
  // The handle on this Text showing that style.
  let mut handle_vm = -1
  for slot in self.handles {
    if slot.text_id == text_id &&
      slot.instance is Some(inst) &&
      inst.board_idx == board_value {
      if !has_machine {
        return slot.handle_id
      }
      handle_vm = inst.vm_inst_id
      break
    }
  }
  // Why: a style with a state machine keeps state, so each item and each run
  // bound to it gets an instance of its own; others are shared by every run.
  // The Text is part of the key: the same list item drawn by two Texts gets
  // an instance each, started from the handle of its own Text.
  let key_item = if has_machine { item } else { -1 }
  let key_owner = if has_machine { owner } else { -1 }
  for i, od in self.on_demand {
    if od.text == text_id &&
      od.source == board_value &&
      od.item == key_item &&
      od.owner == key_owner {
      od.used = true
      return on_demand_key(i)
    }
  }
  if self.on_demand.length() >= MAX_ON_DEMAND_STYLES {
    return -1
  }
  let inst = StyleInstance::new(
    self.boards,
    board_value,
    store,
    item_inst_id=key_item,
  )
  // Why: a handle keeps the values its Text exposes for the style. A run that
  // needs an instance of its own starts from them, so it draws like one on
  // the handle until their state diverges.
  let od : OnDemandStyle = {
    text: text_id,
    source: board_value,
    item: key_item,
    owner: key_owner,
    used: true,
    instance: inst,
    values_inst: handle_vm,
    inputs: [],
  }
  od.copy_values(store)
  self.on_demand.push(od)
  self.refresh_listens()
  on_demand_key(self.on_demand.length() - 1)
}

///|
/// The first local paint of the Text, else its first handle
/// (`Text::firstStyleReference`); 0 when the Text has neither.
fn TextStyles::first_style_key(
  self : TextStyles,
  text_id : Int32,
  f : Frame,
) -> Int32 {
  for child in f.children[text_id] {
    if is_text_style_kind(f.objects[child].kind) {
      return child
    }
  }
  for child in f.children[text_id] {
    if f.objects[child].kind == 1101 && self.handle_key(child) > 0 {
      return child
    }
  }
  0
}

///|
/// A handle's key when it draws a style, else 0.
fn TextStyles::handle_key(self : TextStyles, handle_id : Int32) -> Int32 {
  for slot in self.handles {
    if slot.handle_id == handle_id {
      return if slot.instance is Some(_) { handle_id } else { 0 }
    }
  }
  0
}

///|
/// The Text's own style or handle that carries a name
/// (`Text::styleReferenceNamed`); 0 when there is none.
fn TextStyles::named_style_key(
  self : TextStyles,
  text_id : Int32,
  name : String,
  f : Frame,
) -> Int32 {
  for child in f.children[text_id] {
    let kind = f.objects[child].kind
    if !is_text_style_ref_kind(kind) || text(f.objects[child], 4) != name {
      continue
    }
    if kind == 1101 {
      let key = self.handle_key(child)
      if key > 0 {
        return key
      }
    } else {
      return child
    }
  }
  0
}

///|
/// The style of a run made from a list item (`Text::resolveListRunStyle`).
fn TextStyles::list_run_style(
  self : TextStyles,
  text_id : Int32,
  global : VmCell?,
  name : VmCell?,
  item_inst_id : Int32,
  f : Frame,
  store : VmStore,
) -> Int32 {
  if global is Some(g) {
    let value = g.number
    if value >= 0.0 && value <= 2147483647.0 {
      let key = self.style_for(text_id, value.to_int(), -1, item_inst_id, store)
      if key != -1 {
        return key
      }
    }
  }
  // An item with no style symbol keeps no style, as before.
  if global is None && name is None {
    return 0
  }
  if name is Some(n) && n.text != "" {
    let key = self.named_style_key(text_id, n.text, f)
    if key > 0 {
      return key
    }
  }
  self.first_style_key(text_id, f)
}

///|
/// The runs a list makes for a Text: one per item, with the item's text and
/// style (`Text::updateList`). None when the binding names no list.
fn TextStyles::list_runs(
  self : TextStyles,
  bind : ComponentBindSpec,
  host_ctx : Array[Int32],
  store : VmStore,
  f : Frame,
  text_id : Int32,
) -> Array[PendingRun]? {
  guard store.resolve_bind_path(host_ctx, bind.source_path, bind.flags)
    is Some((inst_id, prop_idx)) else {
    return None
  }
  guard store.get_inst(inst_id) is Some(list_inst) &&
    list_inst.cells.get(prop_idx) is Some(cell) &&
    cell.present &&
    cell.kind == "list" else {
    return None
  }
  let items = cell.list_items.copy()
  let runs : Array[PendingRun] = []
  for i, item in items {
    if runs.length() >= MAX_LIST_TEXT_RUNS {
      break
    }
    guard store.get_inst(item.inst_id) is Some(item_inst) else { continue }
    let mut content = ""
    let mut global : VmCell? = None
    let mut name : VmCell? = None
    for prop in item_inst.cells {
      if !prop.present {
        continue
      }
      if prop.symbol_type == SYMBOL_TEXT_CONTENT && prop.kind == "string" {
        content = prop.text
      } else if prop.symbol_type == SYMBOL_GLOBAL_TEXT_STYLE &&
        prop.kind == "artboard" {
        global = Some(prop)
      } else if prop.symbol_type == SYMBOL_TEXT_STYLE_NAME &&
        prop.kind == "string" {
        name = Some(prop)
      }
    }
    let key = self.list_run_style(text_id, global, name, item.inst_id, f, store)
    if key != 0 {
      runs.push({ text: content, key, run_id: -1 - i, })
    }
  }
  Some(runs)
}

///|
/// Resolve the runs of a Text. Some only when a run draws a style from another
/// artboard; otherwise the Text reads its own paints as before.
fn TextStyles::resolve_runs(
  self : TextStyles,
  text_id : Int32,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
) -> Array[PendingRun]? {
  for entry in self.list_binds {
    let (bound_text, bind) = entry
    if bound_text == text_id {
      return self.list_runs(bind, host_ctx, store, host_frame, text_id)
    }
  }
  let runs : Array[PendingRun] = []
  for child in host_frame.children[text_id] {
    if host_frame.objects[child].kind != 135 {
      continue
    }
    runs.push({
      text: host_frame.str(child, 268, ""),
      key: self.run_key(child, text_id, host_frame, host_ctx, store),
      run_id: child,
    })
  }
  for run in runs {
    if run.key <= -2 ||
      (run.key > 0 && host_frame.objects[run.key].kind == 1101) {
      return Some(runs)
    }
  }
  None
}

///|
/// The key of the style a component run draws. A binding on its styleId wins
/// over the authored style and falls back to it when naming no text style.
fn TextStyles::run_key(
  self : TextStyles,
  run_id : Int32,
  text_id : Int32,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
) -> Int32 {
  for entry in self.run_binds {
    let (bound_run, _, bind) = entry
    if bound_run != run_id {
      continue
    }
    if store.resolve_bind_path(host_ctx, bind.source_path, bind.flags)
      is Some((inst_id, prop_idx)) &&
      store.get_inst(inst_id) is Some(inst) &&
      inst.cells.get(prop_idx) is Some(cell) &&
      cell.present &&
      cell.kind == "artboard" {
      let value = cell.number
      if value >= 0.0 && value <= 2147483647.0 {
        let key = self.style_for(text_id, value.to_int(), run_id, -1, store)
        if key != -1 {
          return key
        }
      }
    }
  }
  let raw = host_frame.uint(run_id, 272, 0xFFFF_FFFFU)
  let requested = if raw <= 2147483647U { raw.reinterpret_as_int() } else { -1 }
  let valid = host_frame.objects.get(requested) is Some(style) &&
    is_text_style_ref_kind(style.kind)
  let style_id = if valid { requested } else { 0 }
  if style_id > 0 && host_frame.objects[style_id].kind == 1101 {
    return self.handle_key(style_id)
  }
  if style_id > 0 {
    return style_id
  }
  self.first_style_key(text_id, host_frame)
}

///|
/// Phase 1 over every artboard instance below the root. Returns true when a
/// view model instance was dropped anywhere.
fn resolve_text_styles_tree(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  store : VmStore,
) -> Bool {
  let mut dropped = false
  for inst in nested {
    if inst.text_styles.resolve(inst.frame, store) {
      dropped = true
    }
    if resolve_text_styles_tree(inst.nested, inst.lists, store) {
      dropped = true
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        if row.inst.text_styles.resolve(row.inst.frame, store) {
          dropped = true
        }
        if resolve_text_styles_tree(row.inst.nested, row.inst.lists, store) {
          dropped = true
        }
      }
    }
  }
  dropped
}

///|
/// Phase 2 over every artboard instance below the root, each with the view
/// model context of its host.
fn evaluate_text_styles_tree(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  parent_ctx : Array[Int32],
  store : VmStore,
  queue : EventQueue?,
  tick : Double?,
  parent_path : String,
) -> Unit {
  for inst in nested {
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    let path = join_source_path(parent_path, nested_path_label(inst))
    inst.text_styles.evaluate(inst.frame, child_ctx, store, queue, tick, path)
    evaluate_text_styles_tree(
      inst.nested,
      inst.lists,
      child_ctx,
      store,
      queue,
      tick,
      path,
    )
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
        row.inst.text_styles.evaluate(
          row.inst.frame,
          row_ctx,
          store,
          queue,
          tick,
          parent_path,
        )
        evaluate_text_styles_tree(
          row.inst.nested,
          row.inst.lists,
          row_ctx,
          store,
          queue,
          tick,
          parent_path,
        )
      }
    }
  }
}

///|
/// Whether any artboard instance below the root owns global text styles.
fn tree_uses_text_styles(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
) -> Bool {
  for inst in nested {
    if !inst.text_styles.boards.is_empty() {
      return true
    }
    if tree_uses_text_styles(inst.nested, inst.lists) {
      return true
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) &&
        (
          !row.inst.text_styles.boards.is_empty() ||
          tree_uses_text_styles(row.inst.nested, row.inst.lists)
        ) {
        return true
      }
    }
  }
  false
}

///|
fn collect_text_styles_tree_roots(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  roots : Array[Int32],
) -> Unit {
  for inst in nested {
    inst.text_styles.collect_vm_roots(roots)
    collect_text_styles_tree_roots(inst.nested, inst.lists, roots)
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        row.inst.text_styles.collect_vm_roots(roots)
        collect_text_styles_tree_roots(row.inst.nested, row.inst.lists, roots)
      }
    }
  }
}

///|
/// Validate the authored TextStyleGlobal (1101) references of every artboard
/// when the file loads, so a handle that names no text style, or itself, is
/// reported once rather than silently drawing nothing.
fn validate_text_style_globals(
  boards : Array[Board],
  extra_warnings : Array[Array[String]],
) -> Unit {
  let count = boards.length()
  for i in 0..<count {
    let objs = boards[i].frame.objects
    let mut seen = 0
    for id in 1..<objs.length() {
      if objs[id].kind != 1101 {
        continue
      }
      seen += 1
      let target = int_field(objs[id], 493, -1)
      if seen > MAX_TEXT_STYLE_HANDLES || !is_text_style_board(boards, target) {
        extra_warnings[i].push("TextStyleGlobal")
      }
    }
  }
}

///|
/// Estimated advance of one character: what a Text is measured with when no
/// font metrics reach the core.
fn estimated_char_advance(
  ch : Char,
  font_size : Double,
  letter_spacing : Double,
) -> Double {
  let cp = ch.to_int()
  let ratio = if cp == 0x20 {
    0.32
  } else if (cp >= 0x2E80 && cp <= 0x9FFF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xFF00 && cp <= 0xFFEF) {
    1.0
  } else {
    0.58
  }
  font_size * ratio + letter_spacing
}

///|
/// The style instances whose runs contain a point of a Text. The core does not
/// shape text, so each character takes the advance the Text is measured with;
/// the host's real glyphs can differ slightly at the ends of a run.
fn collect_text_run_hits(
  f : Frame,
  text_id : Int32,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  world_pt : Point,
  hits : Set[Int32],
) -> Unit {
  guard f.styled_runs.get(text_id) is Some(runs) else { return }
  let (local_world, _) = f.world_with(text_id, identity(), overrides)
  let draw_transform = content_transform.concat(local_world)
  let det = draw_transform.a * draw_transform.d -
    draw_transform.b * draw_transform.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return
  }
  let local_p = draw_transform.invert_or_identity().apply(world_pt)
  let (tw, th) = text_hit_box(f, text_id, layout)
  let left = -tw * f.num(text_id, 366, 0.0)
  let top = -th * f.num(text_id, 367, 0.0)
  let wrap = f.num(text_id, 284, 0.0).to_int() != 0 &&
    f.num(text_id, 683, 0.0).to_int() == 0 &&
    tw > 0.0
  let mut x = left
  let mut y = top
  for run in runs {
    let size = run.style.font_size.max(1.0)
    let raw_lh = run.style.line_height
    let line_h = if raw_lh >= 0.0 { raw_lh } else { size * 1.2 }
    let chars = run.text.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if ch == '\r' || ch == '\n' {
        x = left
        y += line_h
        if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
        continue
      }
      if ch == '\u{2028}' {
        x = left
        y += line_h
        i += 1
        continue
      }
      let advance = estimated_char_advance(ch, size, run.style.letter_spacing)
      if wrap && x > left && x + advance > left + tw {
        x = left
        y += line_h
      }
      if run.key != 0 &&
        local_p.x >= x &&
        local_p.x < x + advance &&
        local_p.y >= y &&
        local_p.y < y + line_h {
        hits.insert(run.key)
      }
      x += advance
      i += 1
    }
  }
}

///|
/// Run the listeners of one style machine that have no target. They take the
/// runs drawn with the style as one target, so hovering stays while the pointer
/// moves between them. Returns true when a listener ran.
fn TextStyles::dispatch_style_pointer(
  self : TextStyles,
  inst : StyleInstance,
  hovered : Bool,
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  overrides : Map[Int32, Matrix],
  host_ctx : Array[Int32],
  store : VmStore,
  queue : EventQueue,
  source_path : String,
  bubble_out : Array[EventRecord],
) -> Bool {
  guard inst.machine is Some(sm) &&
    self.boards[inst.board_idx].style_info.listens else {
    return false
  }
  let pass = PointerPass::new()
  for idx, def in sm.machine.listener_defs {
    if def.phase == 0 && def.target < 0 && listener_has_pointer_triggers(def) {
      pass.order.push(idx)
    }
  }
  if pass.order.is_empty() {
    return false
  }
  if hovered {
    pass.hovered.insert(-1)
  }
  // Presses are tracked like the artboard's: a click needs the same button
  // down and up over the runs.
  let pressed : Set[Int32]? = match action_kind {
    2 => {
      inst.pointer.pressed[button] = pass.hovered
      None
    }
    3 =>
      match inst.pointer.pressed.get(button) {
        Some(held) => {
          inst.pointer.pressed.remove(button)
          Some(held)
        }
        None => None
      }
    1 => {
      inst.pointer.pressed.clear()
      None
    }
    _ => None
  }
  let local_pending : Array[EventRecord] = []
  dispatch_pointer_groups(
    self.boards[inst.board_idx],
    inst.frame,
    sm.machine,
    sm.values,
    [],
    inst.pointer,
    source_path,
    pass,
    content_p,
    action_kind,
    button,
    pressed,
    false,
    false,
    overrides,
    store,
    inst.context(store, host_ctx),
    queue,
    local_pending,
    bubble_out,
    fn(_, _) { () },
  )
}

///|
/// Deliver a pointer event to every style machine that listens to runs, with
/// the keys of the instances whose runs are under the pointer. Returns true
/// when a listener ran, which the caller settles with a zero-length tick.
fn TextStyles::dispatch_pointer(
  self : TextStyles,
  hit_keys : Set[Int32],
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  overrides : Map[Int32, Matrix],
  host_ctx : Array[Int32],
  store : VmStore,
  queue : EventQueue,
  source_path : String,
  bubble_out : Array[EventRecord],
) -> Bool {
  if !self.listens {
    return false
  }
  let mut fired = false
  for slot in self.handles {
    if slot.instance is Some(inst) &&
      self.dispatch_style_pointer(
        inst,
        hit_keys.contains(slot.handle_id),
        content_p,
        action_kind,
        button,
        overrides,
        host_ctx,
        store,
        queue,
        source_path,
        bubble_out,
      ) {
      fired = true
    }
  }
  for i, od in self.on_demand {
    let key = on_demand_key(i)
    if self.dispatch_style_pointer(
        od.instance,
        hit_keys.contains(key),
        content_p,
        action_kind,
        button,
        overrides,
        host_ctx,
        store,
        queue,
        source_path,
        bubble_out,
      ) {
      fired = true
    }
  }
  fired
}
