///|
fn icon(path : String) -> @html.Html {
  @svg.svg(view_box="0 0 20 20", [@svg.path(d=path)])
}

///|
fn lab_logo() -> @html.Html {
  @svg.svg(
    width=30,
    height=30,
    view_box="0 0 36 36",
    class="mobile:size-[27px] tiny:hidden",
    [
      @svg.rect(class="fill-frame", x=1, y=1, width=34, height=34, rx=6),
      @svg.path(class="fill-action", d="M6 24 17 7v17Z"),
      @svg.path(class="fill-paper", d="M20 10 30 24H20Z"),
      @svg.path(
        class="stroke-action",
        d="M7 27q4-2 10 0t12 0",
        fill="none",
        stroke_width=2,
        attrs=@svg.Attrs::build().stroke_linecap("round"),
      ),
    ],
  )
}

///|
fn site_home() -> @html.Html {
  @html.a(
    id="siteHome",
    class="group inline-flex min-h-9 items-center gap-4 rounded-md whitespace-nowrap text-inherit no-underline mobile:gap-2.5 tiny:gap-[7px]",
    href="https://perfectpan.github.io/rive.mbt/",
    rel="noreferrer",
    attrs=@html.Attrs::build().aria_label("返回 rive.mbt 首页"),
    [
      @html.span(
        class="inline-flex items-center gap-1 text-label font-medium text-muted motion-safe:transition-colors " +
          "motion-safe:duration-140 group-hover:text-accent group-focus-visible:text-accent",
        [
          @svg.svg(
            class="fill-none stroke-current stroke-[1.7] [stroke-linecap:round] [stroke-linejoin:round] " +
              "motion-safe:transition-transform motion-safe:duration-160 motion-safe:ease-out " +
              "motion-safe:group-hover:-translate-x-[3px] motion-safe:group-focus-visible:-translate-x-[3px]",
            view_box="0 0 20 20",
            width=18,
            height=18,
            [@svg.path(d="M16 10H4m6-6-6 6 6 6")],
          ),
          @html.text("首页"),
        ],
      ),
      @html.span(
        class="flex items-center gap-[9px] text-[22px] font-[750] tracking-[-.04em] mobile:gap-1.5 mobile:text-[18px] tiny:text-[17px]",
        [lab_logo(), @html.text("Rive Lab")],
      ),
    ],
  )
}

///|
fn lab_header() -> @html.Html {
  @html.header(
    class="sticky top-0 z-2 flex items-center gap-3.5 border-b border-line bg-paper px-gutter py-2.5 " +
      "mobile:gap-2 mobile:px-3 mobile:py-2 compact:py-[7px] tiny:gap-1 tiny:px-2",
    [
      site_home(),
      @html.span(
        class="border-l border-line pl-3.5 text-label text-muted mobile:hidden",
        "控件开发工作台",
      ),
      @html.div(class="ml-auto flex items-center gap-2 mobile:gap-1", [
        @html.span(
          class="mr-1 flex items-center gap-1.5 text-caption text-muted before:size-1.5 before:rounded-full before:bg-ok mobile:hidden",
          "本地运行",
        ),
        @html.button(
          id="help",
          class="border-transparent bg-transparent text-muted mobile:px-2 mobile:py-[5px] mobile:text-caption tiny:px-1.5",
          "使用说明",
        ),
        @html.button(
          id="pick",
          class="inline-flex items-center gap-[7px] px-3.5 font-medium enabled:hover:border-muted enabled:hover:bg-subtle " +
            "enabled:hover:text-ink mobile:px-2.5 mobile:py-1.5 tiny:px-1.5 tiny:text-caption tiny:[&>svg]:hidden",
          [icon("M2 6V4h6l2 2h8v10H2zM2 9h16"), @html.text("打开 .riv")],
        ),
      ]),
    ],
  )
}
