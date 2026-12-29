///|
#derive(@json.FromJson)
priv struct TimingPoint {
  ms : Int32
  missing : Bool
  difference : String
}

///|
#derive(@json.FromJson)
priv struct TimingScan {
  session : Int32
  targets : Array[String]
  probe : String
  points : Array[TimingPoint]?
  selected : Int32?
}

///|
fn scan_fields() -> @html.Html {
  fn field(id : String, label : String, initial : String, min : Int32) {
    @html.label(class="grid min-w-0 gap-[3px] text-caption text-muted", [
      @html.span(label),
      @html.input(
        id~,
        input_type=Number,
        min~,
        class="w-full min-w-0 px-1.5 py-1",
        attrs=@html.Attrs::build().attribute("value", initial),
      ),
    ])
  }
  @html.div(class="grid grid-cols-3 gap-1.5", [
    field("scanStart", "起点 ms", "1450", 0),
    field("scanEnd", "终点 ms", "1550", 0),
    field("scanInterval", "间隔 ms", "2", 1),
  ])
}

///|
fn timing_result(
  points : Array[TimingPoint],
  selected : Int32?,
  act : AnalysisAction,
) -> @html.Html {
  let heat = []
  let mut missing = 0
  let mut changed = 0
  let mut first = -1
  for i, point in points {
    let caption = "\{point.ms} ms" +
      (if point.missing {
        " 缺少目标"
      } else if point.difference == "" {
        " 一致"
      } else {
        " 有差异"
      })
    if point.missing {
      missing += 1
    }
    if point.difference != "" {
      changed += 1
      if first == -1 {
        first = i
      }
    }
    heat.push(
      @html.button(
        type_="button",
        title=caption,
        disabled=point.missing,
        attrs=@html.Attrs::build()
          .aria_label(caption)
          .aria_current((selected == Some(i)).to_string()),
        on_click=@cmd.custom_cmd(_ => act("point", i)),
        class="min-h-[34px] min-w-0 flex-1 rounded-[3px] border-0 p-0 outline-offset-1 outline-ink hover:z-1 hover:outline-2 aria-[current=true]:z-1 aria-[current=true]:outline-2 disabled:bg-line " +
          (if point.difference != "" { "bg-accent" } else { "bg-scan-match" }),
        "",
      ),
    )
  }
  let detail = if selected is Some(i) && points.get(i) is Some(point) {
    "\{point.ms} ms · " +
    (if point.difference == "" {
      "可比结果一致"
    } else {
      point.difference
    })
  } else if changed == 0 && missing == 0 {
    "当前范围内没有发现可观察差异。"
  } else {
    ""
  }
  @html.fragment([
    analysis_title("\{points.length()} 个时点，\{changed} 处差异"),
    @html.div(class="flex min-w-0 gap-px", heat),
    if detail == "" {
      @html.nothing
    } else {
      @html.p(detail)
    },
    @html.small(
      "橙色为有差异的时点，绿色为一致的时点。点击时点载入操作。" +
      (if missing == 0 {
        ""
      } else {
        "有 \{missing} 个时点缺少目标。"
      }),
    ),
    if first >= 0 {
      analysis_button(
        act,
        "point",
        "重放到首个差异（\{points[first].ms} ms）",
        index=first,
        class="primary-action justify-self-start",
      )
    } else {
      @html.nothing
    },
  ])
}

///|
fn TimingScan::view(self : TimingScan, act : AnalysisAction) -> @html.Html {
  let options = []
  for i, name in self.targets {
    options.push(
      @html.option(
        value=i.to_string(),
        if name == "" {
          "控件 \{i + 1}"
        } else {
          name
        },
      ),
    )
  }
  let methods = [
    ("pointer", "指针点击"),
    ("hold", "按住 16 ms"),
    ("semantic", "语义点击"),
  ]
  @html.fragment([
    if options.length() > 1 {
      @html.div(
        class="min-w-0 [&_button]:w-full [&_button]:min-w-0",
        @html.select(
          id="scanTarget",
          class="min-w-0 max-w-full",
          attrs=@html.Attrs::build().aria_label("扫描对象"),
          options,
        ),
      )
    } else {
      @html.nothing
    },
    @html.div(
      class="segmented *:min-w-0 *:px-0.5 *:py-[5px] *:text-caption",
      attrs=@html.Attrs::build().role("group").aria_label("扫描方式"),
      methods.map(fn(item) {
        let (key, caption) = item
        @html.button(
          type_="button",
          attrs=@html.Attrs::build().aria_pressed(
            (self.probe == key).to_string(),
          ),
          on_click=@cmd.custom_cmd(_ => act(key, 0)),
          caption,
        )
      }),
    ),
    scan_fields(),
    analysis_button(act, "scan", "重新扫描", class="justify-self-start"),
    if self.points is Some(points) {
      timing_result(points, self.selected, act)
    } else {
      @html.nothing
    },
  ])
}
