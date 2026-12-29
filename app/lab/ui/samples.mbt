///|
#derive(@json.FromJson)
priv struct Sample {
  id : String
  name : String
  topic : String
  image : String
  featured : Bool
}

///|
fn Sample::button(
  self : Sample,
  current : String,
  select : (String) -> Unit,
) -> @html.Html {
  let style = if self.featured {
    "min-h-[62px] gap-3 rounded-sm border-transparent bg-transparent px-2 py-1.5 text-paper " +
    "aria-pressed:border-paper aria-pressed:bg-frame-active aria-[pressed=false]:hover:bg-frame-active " +
    "focus-visible:outline-2 focus-visible:outline-offset-0 focus-visible:outline-action " +
    "min-[1320px]:pr-6 narrow:gap-2 mobile:min-h-0 mobile:flex-col mobile:items-stretch mobile:gap-[5px] mobile:p-1"
  } else {
    "min-h-[60px] gap-2.5 bg-transparent p-1.5 enabled:hover:bg-accent-soft aria-pressed:border-accent aria-pressed:bg-accent-soft mobile:gap-1"
  }
  let thumbnail = "aspect-[16/10] w-auto flex-none bg-subtle object-cover text-ink mobile:h-11 " +
    (if self.featured {
      "max-w-[88px] basis-[30%] rounded-xs narrow:max-w-[70px] mobile:w-full mobile:max-w-none mobile:basis-auto"
    } else {
      "max-w-[76px] basis-[26%] rounded-md mobile:max-w-16 mobile:basis-[28%]"
    })
  let mark = if self.featured {
    "top-1 left-1 min-[1320px]:top-2 min-[1320px]:right-2 min-[1320px]:left-auto mobile:top-[3px] mobile:left-[3px]"
  } else {
    "top-1.5 left-1.5 outline-2 outline-surface"
  }
  @html.button(
    type_="button",
    class="sample group relative flex w-full min-w-0 items-center overflow-hidden text-left " +
      style,
    attrs=@html.Attrs::build()
      .attribute("data-id", self.id)
      .aria_label(self.name + " · " + self.topic)
      .aria_pressed((current == self.id).to_string()),
    on_click=@cmd.custom_cmd(_ => select(self.id)),
    [
      if self.image == "" {
        @html.span(
          class=thumbnail +
            " grid min-w-[88px] place-items-center font-mono text-label narrow:min-w-[70px] mobile:min-w-0",
          ".riv",
        )
      } else {
        @html.img(
          class=thumbnail +
            " motion-safe:transition-transform motion-safe:duration-160 motion-safe:ease-out motion-safe:group-hover:scale-104",
          src=self.image,
          alt="",
        )
      },
      @html.span(
        class="check-mark pointer-events-none absolute z-1 grid size-4 place-items-center rounded-full bg-action text-action-ink " +
          "opacity-0 before:h-1 before:w-2 group-aria-pressed:opacity-100 motion-safe:scale-60 motion-safe:group-aria-pressed:scale-100 " +
          "motion-safe:[transition:opacity_110ms,scale_180ms_var(--ease-out)] " +
          mark,
        attrs=@html.Attrs::build().aria_hidden("true"),
        @html.nothing,
      ),
      @html.span(class="grid min-w-0 gap-[3px]", [
        @html.b(
          class="line-clamp-2 text-body leading-[1.3] font-semibold wrap-anywhere mobile:line-clamp-1 mobile:text-caption mobile:leading-tight",
          self.name,
        ),
        @html.small(
          class="truncate text-caption font-normal mobile:hidden" +
            (if self.featured { " text-frame-muted" } else { "" }),
          self.topic,
        ),
      ]),
    ],
  )
}

///|
fn sample_heading(
  total : String,
  expanded : Bool,
  toggle : @cmd.Cmd,
) -> @html.Html {
  @html.div(
    class="mb-2 flex flex-wrap items-center gap-x-2.5 gap-y-[5px] mobile:mb-1.5 mobile:gap-x-2 mobile:gap-y-1",
    [
      @html.h2(id="samplesHeading", class="flex-none", "精选样本"),
      @html.small(id="total", class="mr-auto whitespace-nowrap", total),
      @html.button(
        id="moreSamples",
        type_="button",
        class="group ml-auto inline-flex min-h-7 items-center gap-1.5 rounded-full border-0 bg-transparent px-[9px] py-1 text-caption " +
          "font-medium whitespace-nowrap text-muted enabled:hover:bg-subtle enabled:hover:text-ink " +
          "compact:min-h-[26px] compact:gap-[5px] compact:px-2 compact:py-[3px]",
        attrs=@html.Attrs::build()
          .aria_expanded(expanded.to_string())
          .aria_controls("classicList"),
        on_click=toggle,
        [
          @html.span("更多样本"),
          @html.i(
            class="-mt-[3px] inline-block size-[7px] rotate-45 border-r-[1.6px] border-b-[1.6px] border-current " +
              "motion-safe:transition-[rotate,margin-top] motion-safe:duration-140 group-aria-expanded:mt-[3px] group-aria-expanded:-rotate-135",
            attrs=@html.Attrs::build().aria_hidden("true"),
            @html.nothing,
          ),
        ],
      ),
    ],
  )
}

///|
/// Local files stay in the host. Only a successful selection changes the mark.
#export_name("mountSamples")
pub fn mount_samples(
  catalog : String,
  subscribe : ((String, String, String) -> Unit) -> Unit,
  select : (String) -> Unit,
) -> Unit {
  let samples : Array[Sample] = try! @json.from_json(@json.parse(catalog))
  let featured = samples.filter(item => item.featured)
  let classic = samples.filter(item => !item.featured)
  let total = "\{featured.length()} 个精选 · \{classic.length()} 个经典"
  @rabbita.new(fn() {
    let (disclosed, toggle) = @rabbita.create_pure_state(false, update=fn(
      expanded,
      _,
    ) {
      !expanded
    })
    let selection = observe_host(("", "", ""), fn(emit) {
      subscribe((id, name, topic) => emit((id, name, topic)))
    })
    disclosed.view2(selection, fn(expanded, selected) {
      let (current, name, topic) = selected
      let has_file = name != ""
      let cards = featured.map(item => item.button(current, select))
      if has_file {
        let file = Sample::{
          id: "local",
          name,
          topic,
          image: "",
          featured: true,
        }
        cards.insert(0, file.button(current, select))
      }
      @html.fragment([
        sample_heading(
          total + (if has_file { " · 本地文件" } else { "" }),
          expanded,
          toggle(()),
        ),
        @html.div(id="samples", class="grid gap-2", [
          @html.div(
            id="featured",
            class="grid gap-1 rounded-panel bg-frame p-1.5 mobile:gap-0.5 mobile:p-1 " +
              (if has_file {
                "grid-cols-4 narrow:grid-cols-2 stacked:grid-cols-4"
              } else {
                "grid-cols-3"
              }),
            attrs=@html.Attrs::build().aria_label("精选样本"),
            cards,
          ),
          @html.div(
            id="classicList",
            class="grid grid-cols-[repeat(auto-fit,minmax(190px,1fr))] gap-2 pt-0.5 motion-safe:animate-unfold mobile:grid-cols-2",
            hidden=!expanded,
            classic.map(item => item.button(current, select)),
          ),
        ]),
      ])
    })
  }).mount("sampleShelf")
}
