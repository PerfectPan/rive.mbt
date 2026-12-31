///|
#derive(@json.FromJson)
priv struct CompiledBox {
  id : Int32
  name : String
  x : Double
  y : Double
  width : Double
  height : Double
}

///|
#derive(@json.FromJson)
priv struct Target {
  name : String
  mode : String
  size : String
  busy : Bool
  failed : Bool
  example : Bool
  stale : Bool
  output : String
  elapsed : String
  info : String
  layout_count : Int32
  layouts : Array[CompiledBox]
  layout_only : Bool
}

///|
fn Target::layout_boxes(self : Target) -> @html.Html {
  if self.layouts.is_empty() {
    return @html.text("")
  }
  @html.details(class="wb-details layout-boxes", [
    @html.summary(
      if self.layout_only {
        "布局框（\{self.layout_count}）· 原画板无绘制内容"
      } else {
        "布局框（\{self.layout_count}）"
      },
    ),
    @html.ul(
      class="mx-0 mt-2 mb-0 grid max-h-72 min-w-0 list-none gap-1.5 overflow-auto overscroll-contain p-0",
      self.layouts.map(box => {
        @html.li(
          class="flex flex-wrap items-center justify-between gap-x-2 rounded-md bg-paper px-2 py-1.5 text-caption",
          [
            @html.strong(
              class="min-w-0 wrap-anywhere",
              "#\{box.id} \{box.name}",
            ),
            @html.span(
              class="wb-mono text-muted wrap-anywhere",
              "x \{box.x}   y \{box.y}    \{box.width} × \{box.height}",
            ),
          ],
        )
      }),
    ),
    @html.p(
      class="mt-1.5 text-caption text-muted",
      if self.layouts.length() < self.layout_count {
        "这里只显示前 \{self.layouts.length()} 项。下载 HTML 后可查看所有布局框。"
      } else {
        "坐标以画板为准。下载 HTML 后可逐个查看边界。"
      },
    ),
  ])
}

///|
fn Target::view(
  self : Target,
  digest : String,
  action : (String) -> Unit,
) -> @html.Html {
  fn button(label : String, key : String) {
    let (style, motion) = match key {
      "aot-compile" => ("primary-action w-full", "")
      "aot-download" =>
        ("flex-1", "motion-safe:compiled:animate-download [--from-center:12px]")
      "aot-html" =>
        (
          "flex-1", "motion-safe:compiled:animate-download [--from-center:-12px]",
        )
      _ => ("flex-1", "")
    }
    @html.button(
      type_="button",
      class="wb-btn group min-h-11 text-center text-body mobile:min-h-[42px] " +
        style,
      disabled=self.busy || self.name == "",
      attrs=@html.Attrs::build().attribute("data-wb-action", key),
      on_click=@cmd.custom_cmd(_ => action(key)),
      [
        if key == "aot-compile" {
          icon(
            "m10 1.8 7.1 4v8.3l-7.1 4-7.1-4V5.8L10 1.8Zm0 8.2 7-4M10 10 3 6m7 4v8M6.5 3.8l7 4",
          )
        } else if key == "aot-download" || key == "aot-html" {
          icon("M10 2v10m-4-4 4 4 4-4M3 12v3a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-3")
        } else {
          @html.nothing
        },
        @html.span(
          class="inline-block motion-safe:transition-transform motion-safe:duration-120 motion-safe:ease-out motion-safe:group-active:scale-96 " +
            motion,
          label,
        ),
      ],
    )
  }
  fn format(extension : String, description : String) {
    @html.p(class="flex items-center gap-3 text-muted", [
      @html.code(
        class="min-w-[54px] rounded-[3px] bg-subtle p-1 text-center font-mono text-caption leading-[normal] font-semibold text-ink",
        extension,
      ),
      @html.span(description),
    ])
  }

  @html.div(class="build-recipe", [
    @html.p(
      class="compile-description text-label leading-[1.75] text-muted",
      "将当前画板和播放模式编译为独立 JavaScript，无需原始 .riv 文件或 Rive 运行时。",
    ),
    @html.div(class="compile-source", [
      @html.div(class="flex flex-wrap items-center justify-between gap-2", [
        file_label(
          self.name,
          identity=digest,
          label=@html.strong(class="text-label font-semibold", self.name),
        ),
        @html.span(class="wb-mono whitespace-nowrap", self.size),
      ]),
      @html.p(class="text-caption leading-[1.6] text-muted", self.mode),
    ]),
    button("编译当前控件", "aot-compile"),
    if self.failed {
      @html.div(class="flex flex-wrap gap-2", [
        button("继续使用 MoonBit", "aot-continue-moonbit"),
        if self.example {
          button("打开可编译示例「铸造车间」", "aot-example")
        } else {
          @html.text("")
        },
      ])
    } else if self.stale {
      @html.p(
        class="wb-stale",
        "素材或播放模式已更改，请重新编译。",
      )
    } else if self.output != "" {
      @html.div(class="output-ready", [
        @html.div(
          class="flex flex-wrap items-center justify-between gap-2",
          attrs=@html.Attrs::build().role("status"),
          [
            @html.strong(
              class="check-mark inline-flex items-center gap-[7px] whitespace-nowrap text-ok " +
                "before:-mt-[3px] before:ml-px before:h-[7px] before:w-[13px] motion-safe:compiled:before:animate-check",
              "编译完成",
            ),
            @html.span(class="wb-mono", self.output + " · " + self.elapsed),
          ],
        ),
        @html.div(class="flex gap-2", [
          button("下载 .mjs", "aot-download"),
          button("下载 .html", "aot-html"),
        ]),
        self.layout_boxes(),
        @html.details(class="wb-details", [
          @html.summary("编译信息"),
          @html.pre(
            class="mx-0 mt-1.5 mb-0 rounded-md border border-line bg-paper px-2 py-[7px] font-mono text-caption leading-[1.45] whitespace-pre-wrap",
            self.info,
          ),
        ]),
      ])
    } else {
      @html.div(class="output-formats", [
        @html.div(attrs=@html.Attrs::build().role("status"), [
          @html.strong(class="font-semibold", "输出格式"),
        ]),
        format(".mjs", "集成到应用的独立模块"),
        format(".html", "双击即可运行的控件页"),
      ])
    },
  ])
}
