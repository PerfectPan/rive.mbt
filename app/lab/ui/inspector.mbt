///|
fn inspector_toggle(
  id : String,
  caption : String,
  container? : String,
) -> @html.Html {
  @html.label(
    id?=container,
    hidden=container is Some(_),
    class="check-option mt-2.5",
    [@html.input(id~, input_type=Checkbox), @html.text(caption)],
  )
}

///|
fn inspector_keys() -> @html.Html {
  @html.details(
    id="extra",
    class="mt-[11px] text-caption text-muted [&>small]:mt-[5px] [&>small]:block",
    [
      @html.summary("键盘与输入"),
      @html.small(
        "点击画布后可录制实体按键。Tab 留给页面导航。文字输入请用下方输入框。",
      ),
      @html.div(
        id="keys",
        class="heading mt-2 flex-wrap *:min-w-[70px] *:flex-1 *:p-[5px]",
        [
          @html.button(id="focusBack", type_="button", "上一焦点"),
          @html.button(id="focusForward", type_="button", "下一焦点"),
          @html.button(id="blur", type_="button", "取消焦点"),
        ],
      ),
      @html.form(id="entry", class="heading mt-2 flex-wrap", [
        @html.input(
          id="text",
          class="min-w-0 flex-1",
          input_type=Text,
          placeholder="输入测试文字",
          maxlength=1024,
          auto_complete="off",
          attrs=@html.Attrs::build().aria_label("输入测试文字"),
        ),
        @html.button(type_="submit", "发送文字"),
      ]),
      @html.small(
        "输入的文字会保存在导出的操作记录和复现页中。",
      ),
    ],
  )
}

///|
fn inspector_checks() -> @html.Html {
  fn check(id : String, label : String, glyph : @html.Html) -> @html.Html {
    @html.button(id~, type_="button", class="analysis-button", [
      glyph,
      @html.text(label),
    ])
  }
  @html.section(class="min-w-0", [
    @html.div(class="heading mb-3", [
      @html.h2("交互检查"),
      @html.span(
        id="busy",
        class="text-caption text-ok",
        attrs=@html.Attrs::build().role("status"),
        "",
      ),
    ]),
    @html.div(
      id="checks",
      class="grid grid-cols-3 gap-1.5 compact:grid-cols-1",
      [
        check(
          "explore",
          "探索路径",
          icon(
            "M6.4 10a2.4 2.4 0 1 1-4.8 0 2.4 2.4 0 1 1 4.8 0m11-5a2.4 2.4 0 1 1-4.8 0 2.4 2.4 0 1 1 4.8 0m0 10a2.4 2.4 0 1 1-4.8 0 2.4 2.4 0 1 1 4.8 0M6 10h2q2 0 2-2V7q0-2 2-2h1M8 10q2 0 2 2v1q0 2 2 2h1",
          ),
        ),
        check("sweep", "扫描时序", icon("M2 11h3L8 3l4 14 3-6h3")),
        check(
          "compare",
          "定位分歧",
          icon("M4 3v14M16 3v14M4 10h12M8 6l-4 4 4 4M12 6l4 4-4 4"),
        ),
      ],
    ),
    inspector_toggle("everyStep", "定位时也比较输入后的瞬时状态"),
    @html.div(
      id="results",
      class="mt-3 min-w-0 text-caption wrap-anywhere text-muted",
      attrs=@html.Attrs::build().aria_live("polite"),
      "",
    ),
  ])
}

///|
fn inspector() -> @html.Html {
  @html.aside(
    id="inspector",
    hidden=true,
    class="mx-5.5 grid min-w-0 border-t border-line narrow:mx-4 stacked:mx-0 stacked:rounded-panel stacked:border-0 stacked:bg-surface stacked:px-4.5 mobile:px-3.5 [&>section]:py-4.5 stacked:[&>section]:py-[15px] [&>section+section]:border-t [&>section+section]:border-line",
    attrs=@html.Attrs::build().aria_label("交互与运行时"),
    [
      @html.section(id="response", class="min-w-0", [
        @html.div(id="responseFacts", inspector_facts([], "", false)),
        @html.div(
          id="controls",
          class="mt-[11px]",
          attrs=@html.Attrs::build().role("group").aria_label("语义操作"),
          "",
        ),
        @html.div(id="inputs", ""),
        inspector_toggle(
          "settle",
          "操作后播放过渡",
          container="settleControl",
        ),
        inspector_toggle(
          "hover",
          "记录悬停和移出",
          container="hoverControl",
        ),
        inspector_keys(),
      ]),
      @html.section(
        id="runtimePane",
        class="min-w-0",
        inspector_runtime("moonbit", "", ""),
      ),
      inspector_checks(),
    ],
  )
}

///|
fn inspector_runtime(
  runtime : String,
  note : String,
  size : String,
) -> @html.Html {
  fn engine(id : String, name : String) -> @html.Html {
    let attrs = @html.Attrs::build()
      .attribute("data-engine", id)
      .aria_pressed((id == runtime).to_string())
    if id == "official" {
      attrs.aria_label("官方 SDK") |> ignore
    }
    @html.button(type_="button", attrs~, name)
  }
  @html.fragment([
    @html.div(class="heading mb-3", @html.h2("运行时")),
    @html.div(
      id="engines",
      class="segmented",
      attrs=@html.Attrs::build().role("group").aria_label("切换运行时"),
      [
        engine("moonbit", "MoonBit"),
        engine("official", "官方"),
        engine("aot", "AOT"),
      ],
    ),
    @html.div(
      id="engineNote",
      class="mt-[9px] text-caption whitespace-pre-line wrap-anywhere text-muted",
      attrs=@html.Attrs::build().role("status"),
      note,
    ),
    @html.div(
      id="moduleBox",
      class="heading mt-[9px] flex-wrap text-caption wrap-anywhere text-muted [&_button]:border-0 [&_button]:bg-accent-soft [&_button]:text-caption",
      hidden=runtime != "aot",
      [
        @html.span(id="moduleSize", size),
        @html.div(class="flex flex-wrap gap-[5px]", [
          @html.button(id="saveModule", type_="button", "下载 .mjs"),
          @html.button(id="saveControl", type_="button", "导出控件页"),
        ]),
      ],
    ),
  ])
}

///|
/// Keep runtime buttons mounted as the selected backend changes.
#export_name("mountRuntimePane")
pub fn mount_runtime_pane(
  subscribe : ((String, String, String) -> Unit) -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host(("moonbit", "", ""), fn(emit) {
      subscribe((runtime, note, size) => emit((runtime, note, size)))
    }).view(fn(data) {
      let (runtime, note, size) = data
      inspector_runtime(runtime, note, size)
    })
  }).mount("runtimePane")
}
