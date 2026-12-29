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
    @html.button(
      type_="button",
      class=if key == "aot-compile" {
        "wb-btn wb-btn-primary w-full"
      } else {
        "wb-btn flex-1"
      },
      disabled=self.busy || self.name == "",
      attrs=@html.Attrs::build().attribute("data-wb-action", key),
      on_click=@cmd.custom_cmd(_ => action(key)),
      [@html.span(label)],
    )
  }
  @html.div(class="grid gap-4", [
    @html.p(
      class="wb-note",
      "把当前画板和播放模式编译成 JavaScript。生成的控件无需加载 .riv 文件或 Rive 运行时。",
    ),
    @html.div(class="wb-target grid gap-1", [
      @html.div(class="flex items-center justify-between gap-2", [
        @html.strong(self.name),
        @html.span(class="wb-mono", self.size),
      ]),
      @html.p(class="wb-note", self.mode),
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
      @html.div(class="wb-artifacts grid gap-3", [
        @html.div(
          class="flex flex-wrap items-center justify-between gap-2",
          attrs=@html.Attrs::build().role("status"),
          [
            @html.strong("编译完成"),
            @html.span(class="wb-mono", self.output + " · " + self.elapsed),
          ],
        ),
        @html.div(class="flex gap-2", [
          button("下载 .mjs", "aot-download"),
          button("下载 .html", "aot-html"),
        ]),
        @html.details(class="wb-details", [
          @html.summary("编译信息"),
          @html.pre(class="wb-code", self.info),
        ]),
      ])
    } else {
      @html.div(class="wb-formats grid min-h-28 gap-3", [
        @html.div(attrs=@html.Attrs::build().role("status"), [
          @html.strong("输出格式"),
        ]),
        @html.p([
          @html.code(".mjs"),
          @html.span("集成到应用的独立模块"),
        ]),
        @html.p([
          @html.code(".html"),
          @html.span("双击即可运行的控件页"),
        ]),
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
