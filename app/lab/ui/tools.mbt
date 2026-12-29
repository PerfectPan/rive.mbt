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
fn tabs(active : Tool, action : (String, String) -> Unit) -> @html.Html {
  let tools = [Compile, Compare, Coverage, History]
  let position = match active {
    Compile => "before:translate-x-0"
    Compare => "before:translate-x-full"
    Coverage => "before:translate-x-[200%]"
    History => "before:translate-x-[300%]"
  }
  @html.div(
    id="wbToolbar",
    class="relative isolate mb-[22px] grid grid-cols-4 rounded-control bg-subtle mobile:mb-3 " +
      "before:absolute before:inset-y-0 before:left-0 before:-z-1 before:w-1/4 before:rounded-control before:bg-selected " +
      "motion-safe:before:transition-transform motion-safe:before:duration-210 motion-safe:before:ease-out motion-reduce:before:hidden " +
      position,
    attrs=@html.Attrs::build().role("tablist").aria_label("开发工具"),
    tools.map(fn(tool) {
      let selected = active == tool
      @html.button(
        id="wbTab-" + tool.key(),
        class="min-h-10 appearance-none rounded-control border-0 bg-transparent px-0.5 py-1.5 font-medium whitespace-nowrap text-muted " +
          "aria-[selected=false]:hover:bg-subtle aria-[selected=false]:hover:text-ink aria-selected:font-[650] aria-selected:text-surface aria-selected:enabled:hover:bg-transparent aria-selected:enabled:hover:text-surface " +
          "aria-selected:transition-none motion-reduce:aria-selected:bg-selected motion-reduce:aria-selected:enabled:hover:bg-selected mobile:text-caption compact:px-0",
        type_="button",
        attrs=@html.Attrs::build()
          .role("tab")
          .aria_controls("wbPanel")
          .aria_selected(selected.to_string())
          .tabindex(if selected { 0 } else { -1 })
          .attribute("data-wb-tool", tool.key()),
        on_click=@cmd.custom_cmd(_ => action("tab", tool.key())),
        tool.label(),
      )
    }),
  )
}
