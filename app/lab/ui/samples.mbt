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
  let thumbnail = "sample-thumb"
  @html.button(
    type_="button",
    class="sample",
    attrs=@html.Attrs::build()
      .attribute("data-id", self.id)
      .aria_label(self.name + " · " + self.topic)
      .aria_pressed((current == self.id).to_string()),
    on_click=@cmd.custom_cmd(_ => select(self.id)),
    [
      if self.image == "" {
        @html.span(
          class=thumbnail + " grid place-items-center font-mono text-label",
          ".riv",
        )
      } else {
        @html.img(class=thumbnail, src=self.image, alt="")
      },
      @html.span(
        class="check-mark sample-selected",
        attrs=@html.Attrs::build().aria_hidden("true"),
        @html.nothing,
      ),
      @html.span(class="grid min-w-0 gap-[3px]", [
        @html.b(
          class="line-clamp-2 text-body leading-[1.3] font-semibold wrap-anywhere mobile:line-clamp-1 mobile:text-caption mobile:leading-tight",
          self.name,
        ),
        @html.small(
          class="truncate text-caption font-normal mobile:hidden",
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
  @html.div(class="shelf-heading", [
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
  ])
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
            class="sample-strip " +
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
            class="classic-strip",
            hidden=!expanded,
            classic.map(item => item.button(current, select)),
          ),
        ]),
      ])
    })
  }).mount("sampleShelf")
}
