///|
#derive(Eq)
priv enum Tool {
  Compile
  Compare
  Coverage
  History
}

///|
fn Tool::key(self : Tool) -> String {
  match self {
    Compile => "aot"
    Compare => "compare"
    Coverage => "coverage"
    History => "history"
  }
}

///|
fn Tool::label(self : Tool) -> String {
  match self {
    Compile => "静态编译"
    Compare => "版本对照"
    Coverage => "覆盖检查"
    History => "记录复现"
  }
}

///|
fn Tool::title(self : Tool) -> String {
  match self {
    Compile => "编译为独立控件"
    Compare => "比较两个版本"
    Coverage => "检查交互覆盖"
    History => "重放与分享"
  }
}

///|
fn tabs(active : Tool, select : (Tool) -> @cmd.Cmd) -> @html.Html {
  let tools = [Compile, Compare, Coverage, History]
  @html.div(
    id="wbToolbar",
    class="grid grid-cols-4 gap-1",
    attrs=@html.Attrs::build().role("tablist").aria_label("开发工具"),
    tools.map(fn(tool) {
      let selected = active == tool
      @html.button(
        id="wbTab-" + tool.key(),
        class="wb-tab",
        type_="button",
        attrs=@html.Attrs::build()
          .role("tab")
          .aria_controls("wbPanel")
          .aria_selected(selected.to_string())
          .tabindex(if selected { 0 } else { -1 })
          .attribute("data-wb-tool", tool.key()),
        on_click=select(tool),
        tool.label(),
      )
    }),
  )
}

///|
/// Mount the task selector independently of the canvas and persistent tool forms.
#export_name("mountTools")
pub fn mount_tools(select : (String) -> Unit) -> Unit {
  @rabbita.elmish(
    model=Compile,
    update=fn(_, next, _) { (next, @cmd.custom_cmd(_ => select(next.key()))) },
    view=fn(active, emit) {
      @html.div([
        tabs(active, tool => emit(tool)),
        @html.h2(class="wb-title", active.title()),
      ])
    },
  ).mount("wbHeader")
}
