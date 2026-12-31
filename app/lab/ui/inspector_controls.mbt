///|
#derive(@json.FromJson)
priv struct SemanticOperation {
  id : String
  name : String
  action : String
  disabled : Bool
  pressed : Bool?
  expanded : Bool?
  inferred : Bool
}

///|
fn semantic_controls(operations : Array[SemanticOperation]) -> @html.Html {
  if operations.is_empty() {
    return @html.p(
      class="semantic-empty",
      "当前没有可操作的语义控件",
    )
  }
  let children : Map[String, @html.Html] = Map([])
  for op in operations {
    let attrs = @html.Attrs::build()
      .attribute("data-semantic", op.id)
      .attribute("data-action", op.action)
    if op.pressed is Some(pressed) {
      attrs.aria_pressed(pressed.to_string()) |> ignore
    }
    if op.expanded is Some(expanded) {
      attrs.aria_expanded(expanded.to_string()) |> ignore
    }
    let prefix = match op.action {
      "focus" => "聚焦 "
      "increase" => "增加 "
      "decrease" => "减少 "
      _ => ""
    }
    children[op.id] = @html.button(
      type_="button",
      class="semantic-control min-w-0 max-w-full",
      attrs~,
      disabled=op.disabled,
      title?=if op.inferred {
        Some("运行时未列出可用动作，按角色尝试点击")
      } else {
        None
      },
      prefix + op.name,
    )
  }
  @html.div(class="flex flex-wrap gap-1.5", children)
}

///|
/// Observe keyed semantic operations; playback bindings stay in the host.
#export_name("mountSemanticPanel")
pub fn mount_semantic_panel(
  id : String,
  subscribe : ((String) -> Unit) -> Unit,
  restore_focus : () -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host("[]", subscribe, after_render=restore_focus).view(fn(raw) {
      if raw == "" {
        return @html.nothing
      }
      semantic_controls(try! @json.from_json(@json.parse(raw)))
    })
  }).mount(id)
}

///|
#derive(@json.FromJson)
priv struct InspectorInput {
  name : String
  kind : String
  value : String
  range : Array[String]
  options : Int32?
  swatch : String?
}

///|
fn inspector_inputs(inputs : Array[InspectorInput]) -> @html.Html {
  if inputs.is_empty() {
    return @html.nothing
  }
  let children = []
  for index, spec in inputs {
    let slot = index.to_string()
    if spec.kind == "number" {
      let attrs = @html.Attrs::build()
        .attribute("data-slot", slot)
        .attribute("step", "any")
        .attribute("value", spec.value)
      let range = spec.range.length() == 2
      if range {
        attrs.attribute("min", spec.range[0]).attribute("max", spec.range[1])
        |> ignore
      }
      children.push(
        @html.label(
          class="grid min-w-0 grid-cols-[fit-content(42%)_minmax(0,1fr)] items-center gap-[13px] text-label wrap-anywhere",
          [
            @html.span(spec.name),
            @html.input(
              class="w-full min-w-0 accent-accent",
              input_type=if range { Range } else { Number },
              attrs~,
            ),
          ],
        ),
      )
    } else if spec.kind == "boolean-property" {
      let attrs = @html.Attrs::build().attribute("data-boolean-path", spec.name)
      attrs.aria_pressed(if spec.value == "true" { "true" } else { "false" })
      |> ignore
      children.push(
        @html.button(
          type_="button",
          class="min-w-0 wrap-anywhere",
          attrs~,
          "切换 " + spec.name,
        ),
      )
    } else if spec.kind == "number-property" {
      let label_text = match spec.options {
        Some(count) => spec.name + " 0–" + (count - 1).to_string()
        None => spec.name
      }
      let attrs = @html.Attrs::build()
        .attribute("data-number-path", spec.name)
        .attribute("aria-label", spec.name)
        .attribute("value", spec.value)
        .attribute("step", if spec.options is Some(_) { "1" } else { "any" })
      if spec.options is Some(_) {
        attrs.attribute("min", "0") |> ignore
      }
      children.push(
        @html.label(
          class="grid min-w-0 grid-cols-[fit-content(42%)_minmax(0,1fr)] items-center gap-[13px] text-label wrap-anywhere",
          [
            @html.span(label_text),
            @html.input(
              class="w-full min-w-0 accent-accent",
              input_type=Number,
              attrs~,
            ),
          ],
        ),
      )
    } else if spec.kind == "color-property" {
      let swatch = match spec.swatch {
        Some(value) => value
        None => ""
      }
      let text_attrs = @html.Attrs::build()
        .attribute("data-color-path", spec.name)
        .attribute("value", spec.value)
        .attribute("spellcheck", "false")
        .attribute("autocomplete", "off")
        .attribute("aria-label", spec.name + " 颜色值")
      let swatch_attrs = @html.Attrs::build()
        .attribute("data-color-swatch", spec.name)
        .attribute("value", swatch)
        .attribute("aria-label", spec.name + " 颜色")
      children.push(
        @html.div(
          class="grid min-w-0 grid-cols-[fit-content(42%)_auto_minmax(0,1fr)] items-center gap-[13px] text-label",
          attrs=@html.Attrs::build().role("group").aria_label(spec.name),
          [
            @html.span(class="min-w-0 wrap-anywhere", spec.name),
            @html.input(
              class="size-9 shrink-0 appearance-none rounded-control border border-line bg-surface p-0 [&::-webkit-color-swatch-wrapper]:p-0 [&::-webkit-color-swatch]:rounded-[6px] [&::-webkit-color-swatch]:border-0 [&::-moz-color-swatch]:rounded-[6px] [&::-moz-color-swatch]:border-0",
              input_type=Color,
              attrs=swatch_attrs,
            ),
            @html.input(
              class="w-full min-w-0 accent-accent",
              input_type=Text,
              attrs=text_attrs,
            ),
          ],
        ),
      )
    } else {
      children.push(
        @html.button(
          type_="button",
          class="min-w-0 wrap-anywhere",
          attrs=@html.Attrs::build().attribute("data-input", slot),
          (if spec.kind == "trigger" { "触发 " } else { "切换 " }) +
          spec.name,
        ),
      )
    }
  }
  @html.div(class="mt-[11px] grid min-w-0 gap-2", children)
}

///|
/// Render the native input fields without controlling the current editing value.
#export_name("mountInputFields")
pub fn mount_input_fields(subscribe : ((String) -> Unit) -> Unit) -> Unit {
  @rabbita.new(fn() {
    observe_host("[]", subscribe).view(fn(raw) {
      inspector_inputs(try! @json.from_json(@json.parse(raw)))
    })
  }).mount("inputs")
}

///|
fn inspector_facts(
  rows : Array[(String, String)],
  status : String,
  different : Bool,
) -> @html.Html {
  @html.fragment([
    @html.div(class="heading mb-3 flex-wrap", [
      @html.h2("语义与输入"),
      @html.span(
        id="indicator",
        class="min-w-0 text-caption wrap-anywhere " +
          (if different { "text-bad" } else { "text-ok" }),
        attrs=if different {
          @html.Attrs::build().role("status").attribute("data-diff", "")
        } else {
          @html.Attrs::build().role("status")
        },
        status,
      ),
    ]),
    @html.div(
      id="readouts",
      class="grid gap-[5px]",
      rows.map(fn(row) {
        let (label, value) = row
        @html.div(
          class="flex items-baseline justify-between gap-[7px] text-caption wrap-anywhere text-muted",
          [
            @html.span(class="min-w-0", label),
            @html.b(
              class="min-w-0 max-w-[65%] text-right font-[620] text-ink",
              value,
            ),
          ],
        )
      }),
    ),
  ])
}

///|
/// Render the current frame's readouts independently of native fields.
#export_name("mountResponseFacts")
pub fn mount_response_facts(
  subscribe : ((String, String, Bool) -> Unit) -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host(("[]", "", false), fn(emit) {
      subscribe((rows, note, diff) => emit((rows, note, diff)))
    }).view(fn(data) {
      let (raw, note, diff) = data
      inspector_facts(try! @json.from_json(@json.parse(raw)), note, diff)
    })
  }).mount("responseFacts")
}
