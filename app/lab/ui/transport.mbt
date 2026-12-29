///|
#derive(Eq)
priv struct Transport {
  total : Int32
  position : Int32
  playing : Bool
  clock : String
  pair : Bool
  interactions : Int32
}

///|
fn transport_button(
  id : String,
  title : String,
  path : String,
  disabled~ : Bool = false,
) -> @html.Html {
  @html.button(
    id~,
    title~,
    disabled~,
    class="transport-button",
    attrs=@html.Attrs::build().aria_label(title),
    [@svg.svg(view_box="0 0 24 24", [@svg.path(d=path)])],
  )
}

///|
fn play_button(playing : Bool) -> @html.Html {
  let label = if playing { "暂停" } else { "播放" }
  let path = if playing {
    "M7 5h3v14H7zM14 5h3v14h-3z"
  } else {
    "M8 5l11 7-11 7Z"
  }
  @html.button(
    id="play",
    title=label,
    attrs=@html.Attrs::build().aria_label(label),
    class="transport-button inline-flex h-[38px] w-auto min-w-[38px] items-center justify-center gap-1.5 rounded-control " +
      "bg-frame px-2.5 text-surface enabled:hover:bg-frame-active enabled:hover:text-surface " +
      "mobile:h-[34px] mobile:min-w-12 mobile:px-2 compact:min-w-11 compact:px-1.5",
    [
      @svg.svg(class="fill-current", view_box="0 0 24 24", [@svg.path(d=path)]),
      @html.span(
        id="playLabel",
        class="text-caption leading-none font-[650] whitespace-nowrap",
        label,
      ),
    ],
  )
}

///|
fn Transport::view(self : Transport) -> @html.Html {
  let first = self.position == 0
  @html.div(
    class="flex flex-wrap items-center gap-[5px] px-[13px] py-[9px] mobile:gap-1 mobile:px-2 mobile:py-[5px]",
    [
      transport_button(
        "home",
        "回到开头",
        "M5 8V3M5 8h5M5 8a8 8 0 1 1-1 8",
        disabled=first,
      ),
      transport_button(
        "back",
        "上一步",
        "M6 6v12M18 6l-9 6 9 6z",
        disabled=first,
      ),
      play_button(self.playing),
      transport_button(
        "forward",
        if self.position == self.total {
          "推进一帧并记录"
        } else {
          "下一步"
        },
        "M18 6v12M6 6l9 6-9 6z",
      ),
      @html.input(
        id="cursor",
        input_type=Range,
        min=0,
        max=self.total.max(1),
        value=self.position.to_string(),
        attrs=@html.Attrs::build()
          .aria_label("回放到第几步")
          .disabled(self.total == 0),
        class="playhead mx-2.5 my-0 min-w-9 flex-1 mobile:mx-[5px] mobile:min-w-[22px] compact:order-1 compact:basis-full tiny:basis-[55%]",
      ),
      @html.output(
        id="clock",
        class="min-w-16 text-right font-mono text-caption mobile:min-w-[52px]",
        for_="cursor",
        self.clock + " s",
      ),
      @html.button(
        id="pixels",
        class="ml-1 whitespace-nowrap text-accent",
        title="查看当前帧的像素差异",
        hidden=!self.pair,
        "像素差异",
      ),
      @html.span(
        id="responseHint",
        class="ml-auto hidden items-center text-caption whitespace-nowrap stacked:inline-flex tiny:order-2",
        hidden=self.interactions == 0,
        [
          @html.a(
            id="responseJump",
            class="inline-flex items-center gap-0.5 px-1 py-2.5 font-[650] text-accent no-underline",
            href="#response",
            escape=true,
            attrs=@html.Attrs::build().aria_label(
              "查看语义与输入（\{self.interactions} 项）",
            ),
            [
              @html.text("交互 \{self.interactions}"),
              @svg.svg(
                class="size-3 fill-none stroke-current stroke-[1.8] [stroke-linecap:round] [stroke-linejoin:round]",
                view_box="0 0 16 16",
                [@svg.path(d="M8 2v12m-5-5 5 5 5-5")],
              ),
            ],
          ),
        ],
      ),
    ],
  )
}

///|
/// Keep the playhead and its native input target mounted while the clock runs.
#export_name("mountTransport")
pub fn mount_transport(
  subscribe : ((Int32, Int32, Bool, String, Bool, Int32) -> Unit) -> Unit,
) -> Unit {
  let initial = Transport::{
    total: 0,
    position: 0,
    playing: false,
    clock: "0.000",
    pair: false,
    interactions: 0,
  }
  @rabbita.new(fn() {
    observe_host(initial, fn(emit) {
      subscribe(fn(total, position, playing, clock, pair, interactions) {
        emit(Transport::{ total, position, playing, clock, pair, interactions, })
      })
    }).view(t => t.view())
  }).mount("transport")
}
