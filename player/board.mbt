///|
/// Keyframe positions for one property on an artboard-local target. Frame numbers
/// use the owning timeline's frame rate.
#derive(ToJson)
pub struct TrackInfo {
  target : Int32
  property : Int32
  label : String
  frames : Array[Int32]
}

///|
/// Authored timing in frames. Use `fps` to convert frame distances to seconds and
/// the work area bounds to locate playable content.
#derive(ToJson)
pub struct TimelineInfo {
  name : String
  fps : Int32
  duration : Int32
  loop_mode : Int32
  speed : Double
  start_frame : Int32
  end_frame : Int32
  quantize : Bool
  tracks : Array[TrackInfo]
}

///|
/// A state machine declared on an artboard. A nonempty `unsupported` explains why
/// selecting this machine fails.
#derive(ToJson)
pub struct MachineInfo {
  name : String
  layers : Int32
  inputs : Array[InputInfo]
  listeners : Array[Listener]
  unsupported : String
}

///|
/// Selection metadata for one artboard. A default machine of `-1` means the file
/// names no default. Check each machine separately for unsupported features.
#derive(ToJson)
pub struct BoardInfo {
  name : String
  width : Double
  height : Double
  components : Int32
  shapes : Int32
  texts : Int32
  text_styles : Int32
  text_runs : Array[TextRunInfo]
  timelines : Array[TimelineInfo]
  machines : Array[MachineInfo]
  events : Array[EventInfo]
  default_machine : Int32
  view_model_id : Int32
  nested_playing : Bool
  warnings : Array[String]
}

///|
priv struct Board {
  frame : Frame
  clips : Array[@rive.Clip]
  clip_key_binds : Array[ClipKeyBinds]
  callbacks : Array[Array[@rive.CallbackTrack]]
  machines : Array[Machine]
  nested : Array[NestedSpec]
  /// Includes unassigned hosts, which have no static edge in `nested`.
  swaps : Array[NestedSpec]
  lists : Array[ComponentListSpec]
  events : Map[Int32, EventSpec]
  media : Media
  order : DrawOrderPlan
  bindings : Array[ComponentBindSpec]
  /// Whether a binding of this artboard writes a property into a view model.
  binds_to_source : Bool
  scrolls : Array[ScrollSpec]
  scroll_bars : Array[ScrollBarSpec]
  joysticks : Array[JoystickSpec]
  joystick_remaps : Set[Int32]
  joysticks_before_update : Bool
  artboard_interpolators : Map[Int32, @rive.Interpolator]
  has_layout_anim : Bool
  view_model_id : Int32
  global_vm_ids : Array[Int32]
  manifest : Manifest
  nested_vms : Map[Int32, NestedHostVmSpec]
  nested_vm_writeback_targets : Set[(Int32, Int32)]
  has_nested_vm_writeback : Bool
  nested_path_relative : Set[Int32]
  info : BoardInfo
  /// What this artboard is as a text style; not one unless it has a paint.
  style_info : TextStyleInfo
}

///|
/// File metadata available before playback. Artboard and asset indices refer to
/// the same movie for the lifetime of its players.
#derive(ToJson)
pub struct Info {
  version : String
  objects : Int32
  fonts : Array[FontAssetInfo]
  boards : Array[BoardInfo]
  assets : Array[AssetInfo]
  view_models : Array[ViewModelInfo]
}

///|
/// Parsed artboards are immutable during playback. Each player owns its input
/// values, clock and pose so multiple views can use one source file.
pub struct Movie {
  priv boards : Array[Board]
  priv font_assets : Map[Int32, FontAssetData]
  priv vm_catalog : VmCatalog
  info : Info
}

///|
fn is_supported_converter_kind(kind : Int32) -> Bool {
  kind == 177 ||
  kind == 489 ||
  kind == 490 ||
  kind == 499 ||
  kind == 500 ||
  kind == 514 ||
  kind == 515 ||
  kind == 516 ||
  kind == 517 ||
  kind == 519 ||
  kind == 530 ||
  kind == 531 ||
  kind == 532 ||
  kind == 534 ||
  kind == 535 ||
  kind == 536 ||
  kind == 591 ||
  kind == 617
}

///|
/// Whether a converter's chain can be evaluated as authored. A chain that
/// reaches a missing or unsupported converter, or an interpolator that only a
/// script can ease with, keeps its warning.
fn converter_supported(conv : VmConverterDef) -> Bool {
  is_supported_converter_kind(conv.kind) &&
  !conv.chain_unsupported &&
  !conv.ease_unsupported
}

///|
/// Matches rive::BlendMode (include/rive/shapes/paint/blend_mode.hpp) and
/// Drawable::onAddedDirty (src/drawable.cpp): srcOver (3), additive (12),
/// screen..luminosity (14..=28). Checks raw UInt32 without silent fallback.
fn is_valid_blend_mode(v : UInt32) -> Bool {
  v == 3U || v == 12U || (v >= 14U && v <= 28U)
}

///|
/// Core types inheriting rive::Drawable (property 23 blendModeValue).
fn is_drawable_base_kind(kind : Int32) -> Bool {
  match kind {
    1
    | 3
    | 13
    | 92
    | 100
    | 134
    | 409
    | 451
    | 452
    | 513
    | 559
    | 569
    | 570
    | 571
    | 572
    | 574
    | 603 => true
    _ => false
  }
}

///|
/// Reject invalid Drawable blendMode (23) matching Drawable::onAddedDirty.
/// Omitted property defaults to srcOver (3); inherit sentinel 127 is not valid
/// on a Drawable (only on ShapePaint 747).
fn validate_drawable_blend(obj : @rive.RivObject) -> Unit raise {
  match obj.props.get(23) {
    None => ()
    Some(@rive.Uint(v)) if is_valid_blend_mode(v) => ()
    _ => fail("invalid blend mode")
  }
}

///|
/// ShapePaint (Fill 20 / Stroke 24) blendModeValue (747) does not fail import
/// in rive-runtime: omitted or 127 inherits from the owner Drawable, valid
/// BlendModes override it, and unknown values warn and fall back to srcOver.
fn check_paint_blend(obj : @rive.RivObject, warnings : Set[String]) -> Unit {
  match obj.props.get(747) {
    None | Some(@rive.Uint(127U)) => ()
    Some(@rive.Uint(v)) if is_valid_blend_mode(v) => ()
    _ => warnings.insert("PaintBlendMode")
  }
}

///|
/// Reject invalid TrimPath (47) modeValue (117) matching TrimPath::onAddedDirty:
/// default 0 is invalid; only sequential (1) and synchronized (2) are allowed.
fn validate_trim_mode(obj : @rive.RivObject) -> Unit raise {
  match obj.props.get(117) {
    Some(@rive.Uint(1U)) | Some(@rive.Uint(2U)) => ()
    _ => fail("invalid trim path mode")
  }
}

///|
fn board_from(
  records : Array[@rive.RivObject],
  clips : Array[@rive.Clip],
  clip_key_binds~ : Array[ClipKeyBinds] = [],
  callbacks~ : Array[Array[@rive.CallbackTrack]] = [],
  assets~ : Array[FileAsset] = [],
  vm_catalog~ : VmCatalog = empty_vm_catalog(),
  global_vm_ids~ : Array[Int32] = [],
  manifest~ : Manifest = empty_manifest(),
  physics~ : Array[ScrollPhysicsSpec] = [],
  file_minor~ : Int32 = 0,
) -> Board raise {
  let objects : Array[@rive.RivObject] = []
  let bone_ids : Array[Int32] = []
  let machines : Array[Machine] = []
  let bindings : Array[ComponentBindSpec] = []
  let length_binds : Array[ComponentBindSpec] = []
  let clip_sources : Set[Int32] = Set([])
  let nested_paths : Map[Int32, Array[Int32]] = Map([])
  let nested_path_relative : Set[Int32] = Set([])
  let mut pending_nested_path : (Array[Int32], Bool)? = None
  let artboard_interpolators : Map[Int32, @rive.Interpolator] = Map([])
  let warnings : Set[String] = Set([])
  let mut shape_count = 0
  let mut list_path_count = 0
  let mut has_solo = false
  let mut components = true
  let mut reading_machine = false
  for obj in records {
    if obj.kind == 53 {
      components = false
      reading_machine = true
      machines.push(Machine::new(obj))
    } else if obj.kind == 31 {
      components = false
      reading_machine = false
    } else if reading_machine {
      let machine = machines[machines.length() - 1]
      if machine.unsupported.is_empty() {
        machine.read(obj)
      }
    } else if components {
      // Data binding directives attach to the previous object. They do not
      // take component slots.
      if obj.kind == 446 || obj.kind == 447 {
        pending_nested_path = None
        let target = objects.length() - 1
        let property = int_field(obj, 586, -1)
        let flags = int_field(obj, 587, 0)
        let converter_id = int_field(obj, 660, -1)
        let source_path = data_bind_source_path(obj, flags)
        let is_list_source_bind = objects.get(target) is Some(t) &&
          t.kind == 559 &&
          property == 800
        let path_ok = is_valid_bind_source_path(manifest, source_path, flags)
        if target >= 0 && property >= 0 && path_ok {
          let bind : ComponentBindSpec = {
            target,
            property,
            flags,
            converter_id,
            source_path,
          }
          if bind.targets_shape_length(objects) {
            if bind.writes_source() {
              length_binds.push(bind)
            }
          } else {
            bindings.push(bind)
          }
          if bind.targets_list_path(objects) && bind.writes_target() {
            if converter_id < 0 {
              list_path_count += 1
            } else {
              warnings.insert("ListPath")
            }
          }
          if converter_id >= 0 {
            let conv_ok = if is_list_source_bind {
              is_supported_list_converter(vm_catalog, converter_id, 0)
            } else {
              match vm_catalog.converters.get(converter_id) {
                Some(c) => converter_supported(c)
                _ => false
              }
            }
            if !conv_ok {
              warnings.insert("DataConverter")
            }
          }
        } else {
          warnings.insert("DataBind")
        }
        continue
      }
      if obj.kind == 643 {
        let p = prop_path_bytes(obj, 920)
        let is_rel = number(obj.props.get(921), 0.0) != 0.0
        if !p.is_empty() {
          pending_nested_path = Some((p, is_rel))
        } else {
          pending_nested_path = None
        }
        continue
      }
      objects.push(obj)
      let cur_id = objects.length() - 1
      if is_nested_host_kind(obj.kind) {
        if pending_nested_path is Some((p, is_rel)) {
          nested_paths[cur_id] = p
          if is_rel {
            nested_path_relative.insert(cur_id)
          }
        }
      }
      pending_nested_path = None
      if @rive.parse_interpolator(obj) is Some(interp) {
        artboard_interpolators[objects.length() - 1] = interp
      }
      if obj.kind == 40 || obj.kind == 41 {
        bone_ids.push(objects.length() - 1)
      } else if obj.kind == 147 {
        has_solo = true
      }
      if is_drawable_base_kind(obj.kind) {
        validate_drawable_blend(obj)
      }
      match obj.kind {
        3 => shape_count += 1
        20 | 24 => check_paint_blend(obj, warnings)
        47 => validate_trim_mode(obj)
        // Checked with their paints once the child lists are complete.
        1069 | 207 => ()
        // Checked with its parent once the child lists are complete.
        533 => ()
        // Validate slice ownership and axis counts after building the tree.
        491 | 493 | 494 | 495 | 508 => ()
        1
        | 2
        | 4
        | 5
        | 6
        | 7
        | 8
        | 16
        | 17
        | 18
        | 19
        | 22
        | 28
        | 34
        | 35
        | 40
        | 41
        | 42
        | 43
        | 44
        | 45
        | 46
        | 48
        | 49
        | 51
        | 52
        | 81
        | 82
        | 83
        | 87
        | 88
        | 89
        | 92
        | 95
        | 96
        | 98
        | 100
        | 108
        | 109
        | 111
        | 122
        | 123
        | 124
        | 127
        | 128
        | 129
        | 130
        | 131
        | 134
        | 135
        | 137
        | 138
        | 144
        | 147
        | 148
        | 158
        | 159
        // A TextModifier or TextTargetModifier by itself changes no glyph.
        | 160
        | 162
        | 163
        | 164
        | 165
        | 174
        | 407
        | 409
        | 420
        | 451
        | 452
        | 506
        | 507
        | 513
        | 546
        | 547
        | 548
        | 569
        | 571
        | 572
        | 573
        | 574
        | 592
        | 613
        | 616
        | 619
        | 653
        | 668
        | 1039
        | 1058
        | 1066
        | 1068
        | 1101 => ()
        // The constraints stay in the component slots so parent and target
        // references resolve. extract_scroll / extract_scroll_bars own their warnings.
        521 | 522 => ()
        // extract_component_lists owns 559 / 606 / 625 / 648 validation and warnings.
        559 | 606 | 625 | 648 => ()
        // Artboard-local ViewModelInstance (437) and scalar overrides are validated
        // against their NestedArtboard parent below.
        426 | 432 | 433 | 437 | 442 | 449 | 501 | 566 | 587 => ()
        v => {
          let kind = @rive.type_name(v)
          warnings.insert(
            if kind == "" {
              "Type " + v.to_string()
            } else {
              kind
            },
          )
        }
      }
    }
  }
  guard !objects.is_empty() && objects.length() <= 20000 else {
    fail("invalid component count")
  }
  // Why: a shape can precede the bindings that supply its path. Read
  // lengths after those writes, before the next pass consumes them.
  bindings.append(length_binds)
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let parent = int_field(objects[i], 5, 0)
    guard parent < objects.length() else { fail("missing parent component") }
    if objects[i].kind == 42 {
      let source = int_field(objects[i], 92, -1)
      if !(source > 0 &&
        objects.get(source) is Some(s) &&
        is_clip_source_kind(s.kind)) {
        warnings.insert("GroupClip")
      } else {
        clip_sources.insert(source)
      }
      if int_field(objects[i], 93, 0) > 2 {
        warnings.insert("FillRule")
      }
    } else if objects[i].kind == 20 && int_field(objects[i], 40, 0) > 2 {
      warnings.insert("FillRule")
    } else if objects[i].kind == 506 &&
      objects[parent].kind != 24 &&
      objects[parent].kind != 20 {
      warnings.insert("DashPath")
    } else if objects[i].kind == 507 && objects[parent].kind != 506 {
      warnings.insert("Dash")
    } else if objects[i].kind == 533 &&
      !feather_supported(objects[i], objects[parent].kind) {
      warnings.insert("Feather")
    } else if objects[i].kind == 513 && objects[parent].kind != 409 {
      warnings.insert("ForegroundLayoutDrawable")
    } else if (
        objects[i].kind == 571 ||
        objects[i].kind == 572 ||
        objects[i].kind == 574
      ) &&
      objects[parent].kind != 569 {
      warnings.insert(@rive.type_name(objects[i].kind))
    } else if objects[i].kind is (592 | 613 | 616) &&
      objects[parent].kind is (128 | 131 | 407) {
      // Why: event payloads expose only number, boolean and string fields.
      warnings.insert(@rive.type_name(objects[i].kind))
    } else if is_slice_part_kind(objects[i].kind) {
      let pk = objects[parent].kind
      let hosted = match objects[i].kind {
        493 => pk is (100 | 92)
        _ => pk is (493 | 508)
      }
      if !hosted {
        warnings.insert(@rive.type_name(objects[i].kind))
      }
    } else if objects[i].kind == 1039 {
      let pk = objects[parent].kind
      if pk != 92 && pk != 409 && pk != 451 && pk != 452 {
        warnings.insert("ComponentOrigin")
      }
    } else if objects[i].kind == 1058 {
      let pk = objects[parent].kind
      if pk != 1 && pk != 409 {
        warnings.insert("GridTrack")
      }
    } else if objects[i].kind == 1101 {
      if !is_text_style_global_parent_kind(objects[parent].kind) {
        warnings.insert("TextStyleGlobal")
      }
    } else if objects[i].kind == 437 {
      if !is_nested_host_kind(objects[parent].kind) &&
        objects[parent].kind != 1101 {
        warnings.insert("ViewModelInstance")
      }
    } else if is_supported_nested_vm_prop_kind(objects[i].kind) {
      let gp = int_field(objects[parent], 5, 0)
      let valid_parent = objects[parent].kind == 437 &&
        gp > 0 &&
        gp < objects.length() &&
        (is_nested_host_kind(objects[gp].kind) || objects[gp].kind == 1101)
      if !valid_parent {
        warnings.insert(@rive.type_name(objects[i].kind))
      }
    }
    children[parent].push(i)
    // Parents may appear later in a .riv stream. Validate the entire chain
    // once, including cycles, before any frame walks it.
    let mut at = parent
    let mut depth = 0
    while at > 0 {
      guard at < objects.length() && depth < 96 && at != i else {
        fail("invalid component ancestry")
      }
      at = int_field(objects[at], 5, 0)
      depth += 1
    }
  }
  validate_text_adornment_warnings(objects, children, warnings)
  validate_text_glyph_effect_warnings(objects, children, warnings)
  let text_targets = index_text_modifiers(objects, children, warnings)
  validate_layout_warnings(objects, warnings)
  validate_participant_warnings(objects, warnings)
  let constraints = build_constraints(objects, children, warnings)
  let scrolls = extract_scroll(objects, children, physics, warnings)
  let scroll_bars = extract_scroll_bars(objects, scrolls, warnings)
  for kb in clip_key_binds {
    if kb.has_unsupported {
      warnings.insert("DataBind")
    }
    for conv_id in kb.converter_ids {
      match vm_catalog.converters.get(conv_id) {
        Some(c) if converter_supported(c) => ()
        _ => warnings.insert("DataConverter")
      }
    }
  }
  let (joysticks, joysticks_before_update, joystick_remaps) = extract_joysticks(
    objects, clips, warnings,
  )
  let list_path_limit = MAX_LIST_PATH_VERTICES / list_path_count.max(1)
  if list_path_limit < MAX_VM_LIST_ITEMS {
    warnings.insert("ListPathLimit")
  }
  let frame = Frame::new(
    objects,
    children,
    constraints~,
    bone_ids~,
    has_solo~,
    list_path_limit~,
    clip_sources~,
    text_targets~,
    file_minor~,
  )
  frame.index_node_slices(warnings)
  let raw_w = objects[0].props.get(7)
  let raw_h = objects[0].props.get(8)
  if raw_w is Some(@rive.Float32(v)) && !v.is_finite() {
    fail("invalid artboard size")
  }
  if raw_h is Some(@rive.Float32(v)) && !v.is_finite() {
    fail("invalid artboard size")
  }
  let width = frame.num(0, 7, 0)
  let height = frame.num(0, 8, 0)
  guard width.is_finite() &&
    height.is_finite() &&
    width >= 0.0 &&
    height >= 0.0 &&
    width <= 65536.0 &&
    height <= 65536.0 else {
    fail("invalid artboard size")
  }
  // Components precede animations and state machines in a .riv stream, so by
  // the first machine record the whole board is known.
  let mut is_text_style = false
  for obj in objects {
    if is_text_style_kind(obj.kind) {
      is_text_style = true
      break
    }
  }
  for m in machines {
    if !is_text_style {
      m.drop_targetless_listeners()
    }
    m.resolve_interpolators(objects, artboard_interpolators)
    m.validate(clips.length())
    for conv_id in m.converter_ids {
      match vm_catalog.converters.get(conv_id) {
        Some(c) if converter_supported(c) => ()
        _ => warnings.insert("DataConverter")
      }
    }
    if m.unsupported_listener {
      warnings.insert("Listener")
    }
    if m.has_fire_trigger {
      warnings.insert("StateMachineFireTrigger")
    }
  }
  let timelines : Array[TimelineInfo] = []
  for c in clips {
    guard c.fps > 0 &&
      c.fps <= 10000 &&
      c.duration >= 0 &&
      c.start_frame >= 0 &&
      c.end_frame >= c.start_frame &&
      c.end_frame <= c.duration &&
      c.speed.is_finite() else {
      fail("invalid animation clock")
    }
    let tracks : Array[TrackInfo] = []
    for track in c.tracks {
      guard objects.get(track.target) is Some(target) else {
        fail("invalid animation target")
      }
      let name = text(target, 4)
      let label = (if name == "" { @rive.type_name(target.kind) } else { name }) +
        " · " +
        @rive.property_name(track.property)
      tracks.push({
        target: track.target,
        property: track.property,
        label,
        frames: track.keys.map(k => k.frame),
      })
    }
    timelines.push({
      name: c.name,
      fps: c.fps,
      duration: c.duration,
      loop_mode: c.loop_mode,
      speed: c.speed,
      start_frame: c.start_frame,
      end_frame: c.end_frame,
      quantize: c.quantize,
      tracks,
    })
  }
  let meshes = mesh_plans(frame, assets, warnings)
  let order = build_draw_order(objects, children, warnings)
  let (nested_vms, nested_vm_writeback_targets) = extract_nested_vms(
    objects, children, global_vm_ids, bindings,
  )
  let (nested, swaps) = extract_nested(
    objects, children, nested_paths, nested_vms, bindings, warnings,
  )
  let lists = extract_component_lists(
    objects, children, bindings, vm_catalog, warnings,
  )
  let (events, event_infos) = extract_events(objects, children)
  let (texts, text_styles, text_runs) = collect_text_runs(objects)
  let view_model_id = int_field(objects[0], 583, -1)
  if vm_catalog.has_truncated_list(view_model_id) {
    warnings.insert("ViewModelListLimit")
  }
  let has_layout_anim = board_declares_layout_anim(objects, clips, bindings)
  let info : BoardInfo = {
    name: text(objects[0], 4),
    width,
    height,
    components: objects.length(),
    default_machine: int_field(objects[0], 236, -1),
    view_model_id,
    shapes: shape_count,
    texts,
    text_styles,
    text_runs,
    timelines,
    machines: machines.map(m => {
      (
        {
          name: m.name,
          layers: m.layers.length(),
          inputs: m.inputs,
          listeners: m.listeners,
          unsupported: m.unsupported,
        } : MachineInfo)
    }),
    events: event_infos,
    nested_playing: false,
    warnings: warnings.to_array(),
  }
  {
    frame,
    clips,
    clip_key_binds,
    callbacks,
    machines,
    nested,
    swaps,
    lists,
    events,
    bindings,
    binds_to_source: bindings.exists(b => b.writes_source()),
    view_model_id,
    global_vm_ids,
    manifest,
    nested_vms,
    nested_vm_writeback_targets,
    has_nested_vm_writeback: !nested_vm_writeback_targets.is_empty(),
    nested_path_relative,
    media: { assets, meshes, },
    order,
    scrolls,
    scroll_bars,
    joysticks,
    joystick_remaps,
    joysticks_before_update,
    artboard_interpolators,
    has_layout_anim,
    info,
    style_info: empty_text_style_info(),
  }
}

///|
const MAX_FILE_BYTES : Int32 = 16_777_216

///|
const MAX_ARTBOARDS : Int32 = 512

///|
const MAX_TOTAL_COMPONENTS : Int32 = 100_000

///|
/// Load standard .riv bytes without executing scripts or resolving external assets.
pub fn load(data : Bytes) -> Movie raise {
  guard data.length() <= MAX_FILE_BYTES else {
    fail("maximum file size is 16 MiB")
  }
  let source = @rive.decode(data)
  let assets = collect_assets(source.objects)
  let (font_list, font_assets) = extract_font_assets(assets)
  let vm_catalog = extract_vm_catalog(source.objects)
  let global_vm_ids = extract_global_vm_ids(source.objects)
  let manifest = extract_manifest(source.objects)
  // Backboard scroll physics never claim an artboard slot. One that follows a
  // board belongs to the file, not to the board before it.
  let physics : Array[ScrollPhysicsSpec] = []
  for obj in source.objects {
    if is_scroll_physics_kind(obj.kind) {
      physics.push(scroll_physics_spec(obj))
    }
  }
  let groups : Array[Array[@rive.RivObject]] = []
  let mut in_board = false
  for obj in source.objects {
    if obj.kind == 1 {
      groups.push([])
      in_board = true
    } else if obj.kind == 435 ||
      obj.kind == 438 ||
      is_scroll_physics_kind(obj.kind) ||
      is_data_converter_kind(obj.kind) ||
      obj.kind == 498 ||
      obj.kind == 157 ||
      obj.kind == 176 {
      in_board = false
      continue
    }
    // File assets and their contents belong to the file, not to an artboard,
    // and never claim a component slot.
    if in_board &&
      groups.last() is Some(records) &&
      !is_file_asset_record(obj.kind) {
      records.push(obj)
    }
  }
  guard !groups.is_empty() && groups.length() <= MAX_ARTBOARDS else {
    fail("invalid artboard count")
  }
  let all : Array[Array[@rive.Clip]] = Array::makei(groups.length(), fn(_) {
    []
  })
  let all_key_binds : Array[Array[ClipKeyBinds]] = Array::makei(
    groups.length(),
    fn(_) { [] },
  )
  let (decoded_clips, decoded_key_sources) = @rive.animations_with_key_sources(
    source,
  )
  for i, c in decoded_clips {
    guard all.get(c.artboard) is Some(clips) else {
      fail("invalid artboard reference")
    }
    clips.push(c)
    all_key_binds[c.artboard].push(
      extract_clip_key_binds(source.objects, decoded_key_sources[i], manifest~),
    )
  }
  let all_callbacks : Array[Array[Array[@rive.CallbackTrack]]] = Array::makei(
    groups.length(),
    fn(i) { Array::makei(all[i].length(), fn(_) { [] }) },
  )
  for cb in @rive.callbacks(source) {
    if all_callbacks.get(cb.artboard) is Some(board_cbs) &&
      board_cbs.get(cb.clip) is Some(clip_cbs) {
      clip_cbs.push(cb)
    }
  }
  let boards : Array[Board] = []
  let mut total_components = 0
  for i, records in groups {
    let b = board_from(
      records,
      all[i],
      clip_key_binds=all_key_binds[i],
      assets~,
      vm_catalog~,
      global_vm_ids~,
      manifest~,
      callbacks=all_callbacks[i],
      physics~,
      file_minor=source.minor,
    )
    total_components += b.info.components
    guard total_components <= MAX_TOTAL_COMPONENTS else {
      fail("invalid total component count")
    }
    boards.push(b)
  }
  // What each artboard is as a text style is fixed once all of them exist.
  for i in 0..<boards.length() {
    boards[i] = { ..boards[i], style_info: analyze_text_style(boards[i]), }
  }
  let (nested_flags, extra_warnings) = validate_nesting(boards)
  validate_list_override_boards(boards, extra_warnings)
  validate_text_style_globals(boards, extra_warnings)
  let mut any_nested_vm_writeback = false
  let mut any_layout_anim = false
  for b in boards {
    if b.has_nested_vm_writeback {
      any_nested_vm_writeback = true
    }
    if b.has_layout_anim {
      any_layout_anim = true
    }
  }
  for i in 0..<boards.length() {
    let b = boards[i]
    let merged : Set[String] = Set::from_array(b.info.warnings)
    for w in extra_warnings[i] {
      merged.insert(w)
    }
    boards[i] = {
      ..b,
      has_nested_vm_writeback: any_nested_vm_writeback,
      has_layout_anim: b.has_layout_anim ||
      (
        any_layout_anim &&
        (!b.nested.is_empty() || !b.lists.is_empty() || !b.swaps.is_empty())
      ),
      info: {
        ..b.info,
        nested_playing: nested_flags[i],
        warnings: merged.to_array(),
      },
    }
  }
  let info : Info = {
    version: source.major.to_string() + "." + source.minor.to_string(),
    objects: source.objects.length(),
    fonts: font_list.map(f => f.info),
    boards: boards.map(b => b.info),
    view_models: vm_catalog.to_info(),
    assets: assets.map(a => a.info),
  }
  { boards, font_assets, vm_catalog, info, }
}

///|
/// Raw in-band bytes for an image asset, or None for non-images, referenced
/// assets or out-of-range indices.
pub fn Movie::asset_bytes(self : Movie, index : Int32) -> Bytes? {
  match self.boards.get(0) {
    Some(board) =>
      match board.media.assets.get(index) {
        Some(asset) if asset.info.image && !asset.data.is_empty() =>
          Some(asset.data)
        _ => None
      }
    None => None
  }
}
