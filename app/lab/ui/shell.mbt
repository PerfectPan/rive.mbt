///|
fn lab_alert() -> @html.Html {
  @html.div(
    id="alert",
    hidden=true,
    attrs=@html.Attrs::build().role("alert"),
    class="flex items-center justify-between gap-3.5 border-b border-bad-edge bg-bad-soft px-gutter py-2 text-label wrap-anywhere text-bad",
    [
      @html.span(id="errorText", ""),
      @html.button(
        id="dismiss",
        class="shrink-0 border-0 bg-transparent text-inherit",
        "关闭",
      ),
    ],
  )
}

///|
fn lab_workspace() -> @html.Html {
  @html.main_(
    class="mx-auto mt-[25px] mb-[42px] grid w-[min(1500px,calc(100%-56px))] grid-cols-[minmax(0,1fr)_clamp(370px,32vw,460px)] items-start gap-6.5 " +
      "narrow:w-[calc(100%-32px)] narrow:grid-cols-[minmax(0,1fr)_360px] narrow:gap-4.5 " +
      "stacked:mt-2.5 stacked:w-[calc(100%-24px)] stacked:grid-cols-1 stacked:gap-2.5",
    [
      @html.div(class="grid min-w-0 gap-5.5 stacked:contents", [
        @html.section(
          id="sampleShelf",
          class="min-w-0 pb-0.5",
          attrs=@html.Attrs::build().aria_labelledby("samplesHeading"),
          @html.nothing,
        ),
        scene_panel(),
        @html.section(
          id="history",
          hidden=true,
          class="min-w-0 px-px stacked:order-last mobile:mt-2.5",
          attrs=@html.Attrs::build().aria_labelledby("historyTitle"),
          @html.nothing,
        ),
      ]),
      @html.div(class="panel grid stacked:contents", [
        @html.section(
          id="workbench",
          class="panel px-5.5 pt-5 pb-5.5 wrap-anywhere narrow:px-4 stacked:px-5 stacked:pt-4.5 stacked:pb-5 compact:px-3.5 compact:pt-3 compact:pb-4",
          attrs=@html.Attrs::build().aria_label("开发工具"),
          @html.nothing,
        ),
        @html.p(
          id="workbenchFailure",
          class="rounded-panel border border-bad-edge bg-bad-soft px-[13px] py-[11px] text-label wrap-anywhere text-bad",
          attrs=@html.Attrs::build().role("alert"),
          hidden=true,
          "",
        ),
        inspector(),
      ]),
    ],
  )
}

///|
/// Pre-render the shared, recording-free Lab shell during the offline build.
#export_name("renderLab")
pub fn render_lab() -> String {
  @html.fragment([
    lab_header(),
    @html.input(id="file", input_type=File, hidden=true, accept=".riv"),
    @html.input(
      id="traceFile",
      input_type=File,
      hidden=true,
      accept=".json,application/json",
    ),
    lab_alert(),
    lab_workspace(),
    stage_template(),
    guide_dialog(),
    pixels_dialog(),
    save_dialog(),
  ]).render_to_string()
}
