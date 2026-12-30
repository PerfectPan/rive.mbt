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
  @html.main_(class="lab-workspace", [
    @html.div(class="studio-column", [
      scene_panel(),
      @html.section(
        id="sampleShelf",
        class="min-w-0 pb-0.5",
        attrs=@html.Attrs::build().aria_labelledby("samplesHeading"),
        @html.nothing,
      ),
      @html.section(
        id="history",
        hidden=true,
        class="min-w-0 stacked:order-last",
        attrs=@html.Attrs::build().aria_labelledby("historyTitle"),
        @html.nothing,
      ),
    ]),
    @html.div(class="tool-column", [
      @html.section(
        id="workbench",
        class="min-w-0 wrap-anywhere",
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
  ])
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
