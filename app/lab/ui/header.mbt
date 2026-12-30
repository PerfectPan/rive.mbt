///|
fn icon(path : String) -> @html.Html {
  @svg.svg(view_box="0 0 20 20", [@svg.path(d=path)])
}

///|
fn lab_logo() -> @html.Html {
  @svg.svg(width=34, height=34, view_box="0 0 36 36", class="lab-mark", [
    @svg.path(class="sail", d="M5 23.6 16.9 5v18.6Z"),
    @svg.path(class="jib", d="M20 9.4 30.8 23.6H20Z"),
    @svg.path(
      class="wake",
      d="M6 27.7q4-2 11 0t13 0",
      fill="none",
      stroke_width=2,
      attrs=@svg.Attrs::build().stroke_linecap("round"),
    ),
  ])
}

///|
fn site_home() -> @html.Html {
  @html.a(
    id="siteHome",
    class="lab-brand",
    href="https://perfectpan.github.io/rive.mbt/",
    rel="noreferrer",
    title="返回 rive.mbt 首页",
    attrs=@html.Attrs::build().aria_label("返回 rive.mbt 首页"),
    [lab_logo(), @html.text("Rive Lab")],
  )
}

///|
fn lab_header() -> @html.Html {
  @html.header(class="lab-header sticky top-0 z-20", [
    @html.div(class="lab-header-inner", [
      site_home(),
      @html.span(class="app-purpose", "控件开发工作台"),
      @html.span(class="local-status", "本地运行"),
      @html.label(class="theme-switch", title="切换深色外观", [
        @html.input(
          id="night",
          input_type=Checkbox,
          attrs=@html.Attrs::build().aria_label("深色外观"),
        ),
        icon("M16.9 12.4A7.3 7.3 0 0 1 7.6 3.1a7.4 7.4 0 1 0 9.3 9.3Z"),
        icon(
          "M13.6 10a3.6 3.6 0 1 0-7.2 0 3.6 3.6 0 1 0 7.2 0M10 1v2m0 14v2M1 10h2m14 0h2M3.7 3.7l1.4 1.4m9.8 9.8 1.4 1.4M3.7 16.3l1.4-1.4m9.8-9.8 1.4-1.4",
        ),
      ]),
      @html.button(
        id="help",
        class="chrome-action",
        title="使用说明",
        attrs=@html.Attrs::build()
          .aria_label("使用说明")
          .aria_controls("guide")
          .attribute("aria-haspopup", "dialog"),
        [
          icon(
            "M18 10a8 8 0 1 0-16 0 8 8 0 1 0 16 0M7.6 7.5a2.4 2.4 0 0 1 4.8 0C12.4 9.4 10 9.5 10 11.3M10 14v.1",
          ),
          @html.span("使用说明"),
        ],
      ),
      @html.button(id="pick", class="chrome-action", [
        icon(
          "M1.6 6.2V4.7c0-.8.6-1.4 1.4-1.4h4l2.1 2H16c.8 0 1.5.6 1.5 1.5v1.4M1.6 6.2v8.7c0 1 .7 1.8 1.7 1.8h12.1c.8 0 1.5-.5 1.7-1.3l1.5-6c.2-.7-.2-1.2-1-1.2H5.1L3 15.9",
        ),
        @html.text("打开 .riv"),
      ]),
    ]),
  ])
}
