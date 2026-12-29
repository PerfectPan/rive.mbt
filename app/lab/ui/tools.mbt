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
  let position = match active {
    Compile => "before:translate-x-0"
    Compare => "before:translate-x-full"
    Coverage => "before:translate-x-[200%]"
    History => "before:translate-x-[300%]"
  }
  @html.div(
    id="wbToolbar",
    class="relative isolate -mx-1.5 -mt-2 mb-[18px] grid grid-cols-4 compact:mb-3 " +
      "before:absolute before:inset-y-0 before:left-0 before:-z-1 before:w-1/4 before:rounded-control before:bg-accent-soft " +
      "motion-safe:before:transition-transform motion-safe:before:duration-210 motion-safe:before:ease-out motion-reduce:before:hidden " +
      position,
    attrs=@html.Attrs::build().role("tablist").aria_label("开发工具"),
    tools.map(fn(tool) {
      let selected = active == tool
      @html.button(
        id="wbTab-" + tool.key(),
        class="min-h-[42px] appearance-none border-0 bg-transparent px-0.5 py-1.5 font-[620] whitespace-nowrap text-muted " +
          "aria-[selected=false]:hover:bg-[#c54f2d]/6 aria-[selected=false]:hover:text-ink aria-selected:text-accent-text " +
          "aria-selected:transition-none motion-reduce:aria-selected:bg-accent-soft compact:px-0 compact:text-caption pointer-coarse:min-h-10",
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
        @html.h2(class="mb-2 text-[21px]", active.title()),
      ])
    },
  ).mount("wbHeader")
}
