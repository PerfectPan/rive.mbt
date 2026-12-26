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
  has_machine : Bool
  /// The default state machine has pointer listeners with no target.
  listens : Bool
}

///|
fn analyze_text_style(paint_id : Int32, machine : Machine?) -> TextStyleInfo {
  guard paint_id > 0 && machine is Some(m) && m.unsupported.is_empty() else {
    return { paint_id, has_machine: false, listens: false, }
  }
  let listens = m.listener_defs.any(def => {
    def.target < 0 && listener_has_pointer_triggers(def)
  })
  let has_machine = !m.listener_defs.is_empty() ||
    m.layers.any(layer => {
      layer.states.any(state => {
        !(state.kind is (62 | 63 | 64)) ||
        state.edges.any(arc => {
          !arc.vm_conditions.is_empty() ||
          !arc.fire_actions.is_empty() ||
          !arc.actions.is_empty()
        })
      })
    })
  { paint_id, has_machine, listens, }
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
  board : Board
  board_idx : Int32
  frame : Frame
  /// The style's own view model instance; -1 reads the host's data directly.
  vm_inst_id : Int32
  /// Whether dropping this instance also drops `vm_inst_id`. A handle lends
  /// its child instance to a style that shares its view model.
  owns_vm : Bool
  /// The list item between the style's view model and the host's data.
  item_inst_id : Int32
  machine : MachineInstance?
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
    Some(m) if m.unsupported == "" => Some(m.instantiate())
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
    board,
    board_idx,
    frame: board.frame.instantiate(),
    vm_inst_id: own_vm,
    owns_vm,
    item_inst_id,
    machine,
    pointer: Default::default(),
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
  store : VmStore,
  host_ctx : Array[Int32],
) -> Unit {
  self.frame.apply_bindings(self.board, store, self.context(store, host_ctx))
}

///|
/// Run the style's default state machine for one step, then let transitions
/// it unblocked follow in the same tick (`advanceAndApply`).
fn StyleInstance::advance(
  self : StyleInstance,
  store : VmStore,
  host_ctx : Array[Int32],
  queue : EventQueue?,
  dt : Double,
  source_path : String,
) -> Unit {
  guard self.machine is Some(sm) else { return }
  let board = self.board
  let ctx = self.context(store, host_ctx)
  let step = EventPass::new(board, self.frame, [], source_path, queue).machine(
    sm, store, ctx,
  )
  step.advance_hosted(dt)
  for _ in 0..<MAX_SETTLE_PASSES {
    guard step.can_transition() else { break }
    step.advance_hosted(0.0)
  }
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
priv struct StyleHandle {
  id : Int32
  text_id : Int32
  authored_board : Int32
  /// The handle's child 437 ViewModelInstance defines its exposed values.
  child : NestedVmSpec?
}

///|
/// Targets in first-use order. A Text's first list binding takes precedence
/// over its runs. Run bindings are tried in file order until one resolves.
#derive(Default)
priv struct TextStylePlan {
  handles : Array[StyleHandle]
  texts : Map[Int32, ComponentBindSpec?]
  run_binds : Map[Int32, Array[ComponentBindSpec]]
}

///|
priv struct TextStyleGlobalSlot {
  handle : StyleHandle
  mut instance : StyleInstance?
  mut local_vm : NestedVmRuntime?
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
#derive(Default)
priv struct TextStyles {
  boards : Array[Board]
  /// Board indices from this instance up to the root. A binding cannot select
  /// one of them as a style (`ArtboardReferencer::findArtboard`).
  ancestors : Array[Int32]
  plan : TextStylePlan
  handles : Map[Int32, TextStyleGlobalSlot]
  on_demand : Array[OnDemandStyle]
  /// Some instance has pointer listeners that watch the runs drawn with it.
  mut listens : Bool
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
    guard child.kind == 437 else { continue }
    let vm_id = int_field(child, 566, -1)
    guard vm_id >= 0 else { continue }
    return Some(
      nested_vm_spec_from_child(objects, children, child_id, vm_id, None),
    )
  }
  None
}

///|
/// The plan is shared by every mount. Only the slots created below own live
/// state, so swapping a row or rebinding one player cannot affect another.
fn Board::plan_styles(
  self : Board,
  boards : Array[Board],
  warnings : Array[String],
) -> TextStylePlan? {
  let objects = self.frame.objects
  let plan : TextStylePlan = Default::default()
  for id in 1..<objects.length() {
    guard objects[id].kind == 1101 else { continue }
    let authored_board = int_field(objects[id], 493, -1)
    let over_limit = plan.handles.length() >= MAX_TEXT_STYLE_HANDLES
    if over_limit || !is_text_style_board(boards, authored_board) {
      warnings.push("TextStyleGlobal")
    }
    if over_limit {
      continue
    }
    let text_id = self.frame.parents[id]
    plan.handles.push({
      id,
      text_id,
      authored_board,
      child: extract_text_style_global_vm(objects, self.frame.children, id),
    })
    plan.texts[text_id] = None
  }
  for bind in self.bindings {
    guard objects.get(bind.target) is Some(target) else { continue }
    match (bind.property, target.kind) {
      (932, 134) =>
        if !(plan.texts.get(bind.target) is Some(Some(_))) {
          plan.texts[bind.target] = Some(bind)
        }
      (272, 135) => {
        plan.run_binds.get_or_init(bind.target, () => []).push(bind)
        ignore(
          plan.texts.get_or_init(self.frame.parents[bind.target], () => None),
        )
      }
      _ => ()
    }
  }
  if plan.texts.is_empty() {
    None
  } else {
    Some(plan)
  }
}

///|
fn TextStyles::new(
  boards : Array[Board],
  ancestors~ : Array[Int32] = [],
  board~ : Board,
) -> TextStyles {
  guard board.style_plan is Some(plan) else { return Default::default() }
  let handles : Map[Int32, TextStyleGlobalSlot] = Map([])
  for handle in plan.handles {
    handles[handle.id] = { handle, instance: None, local_vm: None, }
  }
  { boards, ancestors, plan, handles, on_demand: [], listens: false, }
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
  Some(nested_vm_runtime(spec, inst_id, host_frame, store))
}

///|
/// The artboard a handle's artboardId (493) names now: the bound value, or the
/// authored one when unbound or cleared. -1 is the cleared sentinel.
fn TextStyleGlobalSlot::requested_board(
  self : TextStyleGlobalSlot,
  host_frame : Frame,
) -> Int32 {
  guard host_frame.pose.get((self.handle.id, 493)) is Some(raw) else {
    return self.handle.authored_board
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
  let mut dropped = false
  self.on_demand.retain(od => {
    if !od.used &&
      (
        od.values_inst >= 0 ||
        (od.instance.owns_vm && od.instance.vm_inst_id >= 0)
      ) {
      dropped = true
    }
    od.used
  })
  for _, slot in self.handles {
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
  if self.handle.child is Some(spec) {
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
    target = self.handle.authored_board
  } else if is_text_style_board(boards, requested) &&
    !ancestors.contains(requested) {
    target = requested
  } else if self.instance is None {
    // Why: onAddedClean instances the authored style before the first binding
    // runs, so a binding naming no text style keeps it. Later ones keep the
    // current style instead (TextStyleGlobal::updateArtboard).
    target = self.handle.authored_board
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
  fn listens(inst : StyleInstance) -> Bool {
    inst.board.style_info.listens && inst.machine is Some(_)
  }
  self.listens = self.handles
    .values()
    .any(slot => slot.instance is Some(inst) && listens(inst)) ||
    self.on_demand.any(od => listens(od.instance))
}

///|
/// Drop every instance so the next update builds them against the new store
/// (`Player::reset_view_model`).
fn TextStyles::release(self : TextStyles) -> Unit {
  if self.boards.is_empty() {
    return
  }
  for _, slot in self.handles {
    slot.instance = None
    slot.local_vm = None
  }
  self.on_demand.clear()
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
  for _, slot in self.handles {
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
  for _, slot in self.handles {
    if slot.instance is Some(inst) {
      inst.apply_bindings(store, host_ctx)
    }
  }
  // Why: the handles' bindings just ran, so their inputs are current before
  // an instance that follows them applies its own (`updateHostedDataBinds`).
  for od in self.on_demand {
    od.sync_inputs(store)
    od.instance.apply_bindings(store, host_ctx)
    od.used = false
  }
  let pending : Array[(Int32, Array[PendingRun])] = []
  for text_id, list in self.plan.texts {
    if self.resolve_runs(text_id, list, host_frame, host_ctx, store)
      is Some(runs) {
      pending.push((text_id, runs))
    } else {
      host_frame.styled_runs.remove(text_id)
    }
  }
  if tick is Some(dt) {
    for _, slot in self.handles {
      if slot.instance is Some(inst) {
        inst.advance(store, host_ctx, queue, dt, source_path)
      }
    }
    for od in self.on_demand {
      od.instance.advance(store, host_ctx, queue, dt, source_path)
    }
  }
  for (text_id, runs) in pending {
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
/// The paint values of the style a run's key names.
fn TextStyles::style_draw(
  self : TextStyles,
  key : Int32,
  text_id : Int32,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
) -> TextStyleDraw? {
  if key > 0 &&
    host_frame.objects.get(key) is Some(obj) &&
    is_text_style_kind(obj.kind) {
    return Some(host_frame.resolve_text_style(key, text_id))
  }
  let inst = if key <= -2 {
    guard self.on_demand.get(on_demand_index(key)) is Some(od) else {
      return None
    }
    od.instance
  } else {
    guard self.handles.get(key) is Some({ instance: Some(inst), .. }) else {
      return None
    }
    inst
  }
  let paint_id = inst.board.style_info.paint_id
  guard paint_id > 0 else { return None }
  inst.apply_bindings(store, host_ctx)
  // The paint belongs to its style artboard and inherits its blend mode.
  Some({ ..inst.frame.resolve_text_style(paint_id, 0), id: key, })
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
  for _, slot in self.handles {
    if slot.handle.text_id == text_id &&
      slot.instance is Some(inst) &&
      inst.board_idx == board_value {
      guard has_machine else { return slot.handle.id }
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
  let first = first_text_style_child(f, text_id)
  if first >= 0 {
    return first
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
  if self.handles.get(handle_id) is Some({ instance: Some(_), .. }) {
    handle_id
  } else {
    0
  }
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
  guard bind.source.resolve(store, host_ctx) is Some((_, _, cell)) &&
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
      guard prop.present else { continue }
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
  list : ComponentBindSpec?,
  host_frame : Frame,
  host_ctx : Array[Int32],
  store : VmStore,
) -> Array[PendingRun]? {
  if list is Some(bind) {
    return self.list_runs(bind, host_ctx, store, host_frame, text_id)
  }
  let runs : Array[PendingRun] = []
  for child in host_frame.children[text_id] {
    guard host_frame.objects[child].kind == 135 else { continue }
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
  if self.plan.run_binds.get(run_id) is Some(binds) {
    for bind in binds {
      guard bind.source.resolve(store, host_ctx) is Some((_, _, cell)) else {
        continue
      }
      if cell.kind == "artboard" &&
        cell.number >= 0.0 &&
        cell.number <= 2147483647.0 {
        let key = self.style_for(
          text_id,
          cell.number.to_int(),
          run_id,
          -1,
          store,
        )
        if key != -1 {
          return key
        }
      }
    }
  }
  let raw = host_frame.uint(run_id, 272, 0xFFFF_FFFFU)
  let requested = uint_field_int(raw, -1)
  let valid = host_frame.objects.get(requested) is Some(style) &&
    is_text_style_ref_kind(style.kind)
  let style_id = if valid { requested } else { 0 }
  if style_id > 0 {
    return if host_frame.objects[style_id].kind == 1101 {
      self.handle_key(style_id)
    } else {
      style_id
    }
  }
  self.first_style_key(text_id, host_frame)
}

///|
fn Scene::uses_text_styles(self : Scene) -> Bool {
  !self.text_styles.boards.is_empty() ||
  self.any_child(inst => inst.scene.uses_text_styles())
}

///|
/// Estimated advance of one character: what a Text is measured with when no
/// font metrics reach the core.
fn estimated_char_advance(
  ch : Char,
  font_size : Double,
  letter_spacing : Double,
) -> Double {
  font_size * estimated_char_ratio(ch) + letter_spacing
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
  guard transform_point(draw_transform, world_pt) is Some(local_p) else {
    return
  }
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
      if ch == '\r' || ch == '\n' || ch == '\u{2028}' {
        x = left
        y += line_h
        i += if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          2
        } else {
          1
        }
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
  scope : InputScope,
  bubble_out : Array[EventRecord],
) -> Bool {
  let { context: host_ctx, store, queue, path: source_path, .. } = scope
  fn dispatch_one(inst : StyleInstance, hovered : Bool) -> Bool {
    guard inst.machine is Some(sm) && inst.board.style_info.listens else {
      return false
    }
    let order = sm.machine.pointers.style
    if order.is_empty() {
      return false
    }
    // Targetless style listeners see every run drawn by this instance as one target.
    let pass : PointerPass = { order, seen: Set([]), hovered: Set([]), }
    if hovered {
      pass.hovered.insert(-1)
    }
    if action_kind == 2 {
      inst.pointer.pressed[button] = pass.hovered
    }
    let ctx = EventPass::new(
      inst.board,
      inst.frame,
      [],
      source_path,
      Some(queue),
      bubble_out~,
    ).machine(sm, store, inst.context(store, host_ctx))
    dispatch_pointer_groups(
      ctx,
      inst.pointer,
      pass,
      content_p,
      action_kind,
      button,
      false,
      false,
      overrides,
      fn(_, _) { () },
    )
  }
  let mut fired = false
  for _, slot in self.handles {
    if slot.instance is Some(inst) &&
      dispatch_one(inst, hit_keys.contains(slot.handle.id)) {
      fired = true
    }
  }
  for i, od in self.on_demand {
    if dispatch_one(od.instance, hit_keys.contains(on_demand_key(i))) {
      fired = true
    }
  }
  fired
}
