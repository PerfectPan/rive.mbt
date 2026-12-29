///|
#derive(@json.FromJson)
priv struct Workbench {
  active : String
  status : String
  error : String
  loaded : Bool
  busy : Bool
  name : String
  mode : String
  position : Int32
  total : Int32
  runtime : String
  backup : Bool
  digest : String
  compare_running : Bool
  local_pending : Bool
  old_file : LocalFile?
  new_file : LocalFile?
  coverage_running : Bool
  goal_mode : Bool
  goal_kind : String
  goal_path : String
  watch : Array[WatchChip]
  targets : Array[String]
  events : Array[String]
  coverage_stale : Bool
  history_stale : Bool
  history_running : Bool
  compiler : Target
}

///|
#derive(@json.FromJson)
priv struct WatchChip {
  path : String
  kind : String
}

///|
type WorkbenchAction = (String, String) -> Unit

///|
let workbench_row = "flex min-w-0 flex-wrap items-center gap-1.5"

///|
fn workbench_note(text : String) -> @html.Html {
  @html.p(class="text-caption text-muted", text)
}

///|
fn wb_button(
  action : WorkbenchAction,
  key : String,
  label : String,
  primary~ : Bool = false,
  disabled~ : Bool = false,
  hidden~ : Bool = false,
  pressed? : Bool,
  style~ : String = "",
) -> @html.Html {
  let attrs = @html.Attrs::build().attribute("data-wb-action", key)
  let style = if pressed is Some(selected) {
    ignore(attrs.aria_pressed(selected.to_string()))
    "aria-pressed:border-accent aria-pressed:bg-accent-soft aria-pressed:text-accent-text " +
    style
  } else if primary {
    "primary-action " + style
  } else {
    style
  }
  @html.button(
    type_="button",
    class="wb-btn " + style,
    disabled~,
    hidden~,
    attrs~,
    on_click=@cmd.custom_cmd(_ => action(key, "")),
    label,
  )
}

///|
fn Workbench::view(self : Workbench, action : WorkbenchAction) -> @html.Html {
  let active : Tool = match self.active {
    "compare" => Compare
    "coverage" => Coverage
    "history" => History
    _ => Compile
  }
  fn form(tool : Tool, child : @html.Html) {
    @html.div(
      class="grid min-w-0 gap-[7px]",
      hidden=active != tool,
      attrs=@html.Attrs::build().attribute("data-wb-view", tool.key()),
      child,
    )
  }
  fn actions(tool : Tool, buttons : Array[@html.Html]) {
    @html.div(class=workbench_row, hidden=active != tool, buttons)
  }
  @html.fragment([
    @html.div(id="wbHeader", [
      tabs(active, action),
      @html.h2(
        class="mb-2.5 text-[22px] leading-[1.25] font-[650] tracking-[-.02em] mobile:text-xl",
        active.title(),
      ),
    ]),
    @html.div(
      id="wbPanel",
      class="grid min-w-0 content-start gap-2 [overflow-clip-margin:5px] motion-safe:data-resizing:animate-panel",
      attrs=@html.Attrs::build()
        .role("tabpanel")
        .aria_labelledby("wbTab-" + active.key())
        .attribute("data-wb-active", active.key()),
      [
        @html.p(
          id="wbStatus",
          class=(if active == Compile { "order-1 " } else { "" }) +
            "min-h-[1.45em] text-caption leading-[1.45] text-muted",
          hidden=self.status == "" || self.status == "就绪",
          attrs=@html.Attrs::build().role("status").aria_live("polite"),
          self.status,
        ),
        @html.p(
          id="wbError",
          class="rounded-md border border-bad-edge bg-bad-soft px-2.5 py-2 text-caption whitespace-pre-wrap text-bad",
          hidden=self.error == "",
          attrs=@html.Attrs::build().role("alert"),
          self.error,
        ),
        @html.div(class="grid min-w-0 gap-[7px]", [
          form(
            Compile,
            @html.div(
              id="wbCompile",
              self.compiler.view(self.digest, key => action(key, "")),
            ),
          ),
          form(
            Compare,
            workbench_note(
              "独立示例使用两版结账控件，与当前画布无关。在进度达到 75% 时提交，查看哪一版触发 Success 事件。",
            ),
          ),
          form(Coverage, self.coverage_form(action)),
          form(History, self.history_summary()),
        ]),
        @html.div(id="wbActions", hidden=active == Compile, [
          actions(Compare, [
            wb_button(
              action,
              "compare-run",
              "对比内置示例",
              primary=true,
              disabled=self.compare_running || self.local_pending,
            ),
          ]),
          actions(Coverage, [
            wb_button(
              action,
              "coverage-run",
              if self.goal_mode {
                "运行目标搜索"
              } else {
                "运行覆盖检查"
              },
              primary=true,
              disabled=self.coverage_running || self.busy || !self.loaded,
            ),
            wb_button(
              action,
              "coverage-cancel",
              "取消",
              disabled=!self.coverage_running,
              hidden=!self.coverage_running,
              style="border-bad-edge text-bad",
            ),
          ]),
          actions(History, [
            wb_button(
              action,
              "history-replay",
              "重放记录",
              primary=true,
              disabled=self.busy || !self.loaded || self.history_running,
            ),
            wb_button(
              action,
              "history-restore",
              "切回原分支",
              disabled=self.busy || !self.loaded || !self.backup,
            ),
            wb_button(
              action,
              "history-export-trace",
              "导出 JSON",
              disabled=self.busy || !self.loaded,
            ),
            wb_button(
              action,
              "history-export-page",
              "保存复现页",
              disabled=self.busy || !self.loaded,
            ),
          ]),
        ]),
        @html.div(
          id="wbResult",
          class="grid min-w-0 gap-2 has-[>:not([hidden]):empty]:hidden",
          hidden=active == Compile,
          [Compare, Coverage, History].map(tool => {
            @html.div(
              id="wbResult-" + tool.key(),
              class="group/result grid min-w-0 gap-2 empty:hidden",
              hidden=active != tool,
              attrs=@html.Attrs::build().attribute(
                "data-stale",
                (match tool {
                  Coverage => self.coverage_stale
                  History => self.history_stale
                  _ => false
                }).to_string(),
              ),
              ([] : Array[@html.Html]),
            )
          }),
        ),
        self.local_pair(action),
      ],
    ),
  ])
}

///|
/// Mount the tool controls once; file pickers, drafts and result islands keep their DOM identity.
#export_name("mountWorkbenchForms")
pub fn mount_workbench_forms(
  id : String,
  initial : String,
  subscribe : ((String) -> Unit) -> Unit,
  action : (String, String) -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host(initial, subscribe).view(fn(raw) {
      let state : Workbench = try! @json.from_json(@json.parse(raw))
      state.view(action)
    })
  }).mount(id)
}
