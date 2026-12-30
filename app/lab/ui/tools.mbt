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
  @html.div(
    id="wbToolbar",
    class="tool-tabs",
    attrs=@html.Attrs::build().role("tablist").aria_label("开发工具"),
    tools.map(fn(tool) {
      let selected = active == tool
      @html.button(
        id="wbTab-" + tool.key(),
        class="tool-tab",
        type_="button",
        attrs=@html.Attrs::build()
          .role("tab")
          .aria_controls("wbPanel")
          .aria_selected(selected.to_string())
          .tabindex(if selected { 0 } else { -1 })
          .attribute("data-wb-tool", tool.key()),
        on_click=@cmd.custom_cmd(_ => action("tab", tool.key())),
        [
          icon(
            match tool {
              Compile =>
                "M6.6 5.8 2 10l4.6 4.2m6.8-8.4L18 10l-4.6 4.2M11.6 3 8.4 17"
              Compare =>
                "M7.4 3.2H3.8c-.9 0-1.6.7-1.6 1.6v10.4c0 .9.7 1.6 1.6 1.6h3.6M12.6 3.2h3.6c.9 0 1.6.7 1.6 1.6v10.4c0 .9-.7 1.6-1.6 1.6h-3.6M10 1.8v16.4"
              Coverage =>
                "M17.5 10a7.5 7.5 0 1 1-7.5-7.5M14 10a4 4 0 1 1-4-4m0 4 7-7m-3 0v3h3"
              History =>
                "M2.4 7.2A7.6 7.6 0 1 1 2.8 13M2 3.4v4.3h4.2M10 5.7v4.6l3.2 1.9"
            },
          ),
          @html.text(tool.label()),
        ],
      )
    }),
  )
}
