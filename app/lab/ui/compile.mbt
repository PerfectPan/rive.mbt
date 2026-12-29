///|
#derive(Eq)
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
}

///|
fn Target::view(self : Target, action : (String) -> Unit) -> @html.Html {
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
      class="wb-btn group min-h-[42px] text-center text-body " + style,
      disabled=self.busy || self.name == "",
      attrs=@html.Attrs::build().attribute("data-wb-action", key),
      on_click=@cmd.custom_cmd(_ => action(key)),
      [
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
        class="min-w-[54px] rounded-sm bg-paper p-1 text-center font-mono text-caption leading-[normal] font-semibold text-ink",
        extension,
      ),
      @html.span(description),
    ])
  }

  @html.div(class="grid gap-4", [
    @html.p(
      class="text-label leading-[1.6] text-muted",
      "把当前画板和播放模式编译成 JavaScript。生成的控件无需加载 .riv 文件或 Rive 运行时。",
    ),
    @html.div(class="grid gap-1 rounded-lg bg-paper px-3.5 py-3", [
      @html.div(class="flex items-center justify-between gap-2", [
        @html.strong(self.name),
        @html.span(class="wb-mono whitespace-nowrap", self.size),
      ]),
      @html.p(class="text-label leading-[1.6] text-muted", self.mode),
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
      @html.div(class="grid gap-3", [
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
        @html.details(class="wb-details", [
          @html.summary("编译信息"),
          @html.pre(
            class="mx-0 mt-1.5 mb-0 rounded-md border border-line bg-paper px-2 py-[7px] font-mono text-fine leading-[1.45] whitespace-pre-wrap",
            self.info,
          ),
        ]),
      ])
    } else {
      @html.div(class="grid min-h-28 gap-3 text-label", [
        @html.div(attrs=@html.Attrs::build().role("status"), [
          @html.strong("输出格式"),
        ]),
        format(".mjs", "集成到应用的独立模块"),
        format(".html", "双击即可运行的控件页"),
      ])
    },
  ])
}

///|
type Observe = (
  String,
  String,
  String,
  Bool,
  Bool,
  Bool,
  Bool,
  String,
  String,
  String,
) -> Unit

///|
/// Subscribe once to presentation data. Compiled code stays in the host.
#export_name("mountCompiler")
pub fn mount_compiler(
  subscribe : (Observe) -> Unit,
  action : (String) -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    let (state, _) = @rabbita.create_state_with_init(
      init=fn(emit) {
        let empty = Target::{
          name: "",
          mode: "",
          size: "",
          busy: true,
          failed: false,
          example: false,
          stale: false,
          output: "",
          elapsed: "",
          info: "",
        }
        (
          empty,
          @cmd.custom_cmd(fn(scheduler) {
            subscribe(fn(
              name,
              mode,
              size,
              busy,
              failed,
              example,
              stale,
              output,
              elapsed,
              info,
            ) {
              scheduler.add(
                emit(Target::{
                  name,
                  mode,
                  size,
                  busy,
                  failed,
                  example,
                  stale,
                  output,
                  elapsed,
                  info,
                }),
              )
            })
          }),
        )
      },
      update=fn(_, target, _) { (target, @cmd.none) },
    )
    state.view(target => target.view(action))
  }).mount("wbCompile")
}
