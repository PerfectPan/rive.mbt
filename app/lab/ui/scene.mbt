///|
fn stage_template() -> @html.Html {
  @html.template(id="stageTemplate", [
    @html.figure(
      class="grid h-full min-h-0 min-w-0 grid-rows-[auto_minmax(0,1fr)_auto]",
      [
        @html.figcaption(
          class="flex w-full flex-wrap justify-between gap-1.5 text-caption",
          [
            @html.b(""),
            @html.span(class="max-w-full truncate text-caption", ""),
          ],
        ),
        @html.canvas(
          class="h-full cursor-crosshair outline-offset-[3px] focus-visible:outline-action",
          @html.nothing,
        ),
        @html.p(
          class="text-caption",
          hidden=true,
          attrs=@html.Attrs::build().role("status"),
          "当前帧没有可绘制的图形",
        ),
      ],
    ),
  ])
}

///|
fn scene_panel() -> @html.Html {
  @html.section(
    id="scene",
    hidden=true,
    class="min-w-0",
    attrs=@html.Attrs::build().aria_labelledby("title"),
    [
      @html.div(id="sceneHeader", @html.nothing),
      @html.section(
        class="panel overflow-hidden",
        attrs=@html.Attrs::build().aria_label("交互画布"),
        [
          @html.div(
            id="screens",
            class="grid h-[clamp(330px,47dvh,550px)] min-h-0 items-stretch gap-3.5 bg-stage p-4.5 text-frame-muted " +
              "data-dual:grid-cols-2 data-dual:p-3 data-dual:*:gap-1.5 stacked:h-[clamp(160px,26dvh,210px)] stacked:p-2.5 compact:h-[clamp(160px,calc(100dvh-628px),210px)] " +
              "stacked:data-dual:gap-[7px] stacked:data-dual:px-[9px] stacked:data-dual:py-2 " +
              "max-[520px]:data-dual:h-[clamp(340px,calc(100vw+52px),520px)] max-[520px]:data-dual:grid-cols-1 max-[520px]:data-dual:grid-rows-2",
            @html.nothing,
          ),
          @html.div(id="transport", @html.nothing),
        ],
      ),
    ],
  )
}

///|
#derive(@json.FromJson)
priv struct SceneHeader {
  title : String
  digest : String
  meta : String
  boards : Array[String]
  board : Int32
  machines : Array[(String, String)]
  clips : Array[String]
  mode : String
  notice : String
  pair : Bool
}

///|
fn SceneHeader::options(self : SceneHeader) -> Array[@html.Html] {
  let items = self.machines.mapi(fn(i, machine) {
    let (name, problem) = machine
    let title = if name == "" { "状态机 \{i+1}" } else { name }
    let suffix = if problem == "" {
      ""
    } else {
      "（\{problem}，暂不可用）"
    }
    @html.option(
      value="m\{i}",
      selected=self.mode == "m\{i}",
      disabled=problem != "",
      "状态机 · \{title}\{suffix}",
    )
  })
  for i, name in self.clips {
    items.push(
      @html.option(
        value="c\{i}",
        selected=self.mode == "c\{i}",
        "时间线 · " + name,
      ),
    )
  }
  items.push(
    @html.option(value="static", selected=self.mode == "static", "静态画板"),
  )
  items
}

///|
fn SceneHeader::view(self : SceneHeader) -> @html.Html {
  let single = self.boards.length() <= 1
  @html.fragment([
    @html.div(
      class="mb-2.5 flex flex-wrap items-end justify-between gap-[9px] mobile:mb-[7px] mobile:items-start mobile:gap-[5px]",
      [
        @html.div(
          class="flex min-w-0 flex-1 basis-[270px] flex-wrap items-baseline gap-x-3 gap-y-1 mobile:basis-full",
          [
            file_label(
              self.title,
              identity=self.digest,
              label=@html.h1(
                id="title",
                class="text-[25px] leading-[1.23] font-[680] tracking-tight wrap-anywhere mobile:text-[21px] " +
                  "group-open/file:text-label group-open/file:leading-normal group-open/file:tracking-normal",
                self.title,
              ),
            ),
            @html.span(
              id="meta",
              class="font-mono text-caption whitespace-nowrap text-muted",
              self.meta,
            ),
            @html.span(
              id="phase",
              class="text-caption font-[650] text-ok empty:hidden",
              @html.nothing,
            ),
          ],
        ),
        @html.div(
          class="flex max-w-full flex-wrap items-center gap-[7px] mobile:w-full mobile:gap-[5px]",
          [
            @html.label(class="check-option min-h-9 whitespace-nowrap", [
              @html.input(id="split", input_type=Checkbox, checked=self.pair),
              @html.text("并排对照"),
            ]),
            @html.div(id="boardField", class="picker-slot", hidden=single, [
              @html.select(
                id="board",
                hidden=single,
                attrs=@html.Attrs::build().aria_label("画板"),
                self.boards.mapi(fn(i, name) {
                  @html.option(
                    value=i.to_string(),
                    selected=i == self.board,
                    if name == "" {
                      "画板 \{i+1}"
                    } else {
                      name
                    },
                  )
                }),
              ),
            ]),
            @html.div(id="modeField", class="picker-slot", [
              @html.select(
                id="mode",
                attrs=@html.Attrs::build().aria_label("播放模式"),
                self.options(),
              ),
            ]),
          ],
        ),
      ],
    ),
    @html.p(
      id="modeNotice",
      class="mb-2.5 rounded-panel border border-warn-edge bg-warn-soft px-[11px] py-2 text-caption leading-[1.55] wrap-anywhere text-warn",
      attrs=@html.Attrs::build().role("status"),
      hidden=self.notice == "",
      self.notice,
    ),
  ])
}

///|
/// Sync the enhanced selects once the native option lists have been patched.
#export_name("mountSceneHeader")
pub fn mount_scene_header(
  subscribe : ((String) -> Unit) -> Unit,
  sync : () -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host("", subscribe, after_render=sync).view(fn(raw) {
      let scene : SceneHeader = if raw == "" {
        {
          title: "正在载入",
          digest: "",
          meta: "",
          boards: [],
          board: 0,
          machines: [],
          clips: [],
          mode: "",
          notice: "",
          pair: false,
        }
      } else {
        try! @json.from_json(@json.parse(raw))
      }
      scene.view()
    })
  }).mount("sceneHeader")
}
