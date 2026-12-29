///|
#derive(@json.FromJson, Eq)
priv struct MeasuredDifference {
  index : Int32
  op : String
  field : String
  left : String
  right : String
  description : String
  targets : Array[String]
}

///|
#derive(@json.FromJson, Eq)
priv struct MeasuredEndpoint {
  events : Array[String]
  values : Array[(String, String)]
  inputs : Array[String]
  selected : Array[String]
  focus : Bool
  nodes : Int32
}

///|
#derive(Eq)
priv enum MeasuredFrame {
  Waiting
  Drawn(String, MeasuredEndpoint?)
  Failed(String)
}

///|
#derive(Eq)
priv enum MeasuredReport {
  Empty(String)
  Pair(CompareReport)
  Search(SearchReport)
  History(HistoryReport)
}

///|
#derive(Eq)
priv struct ResultPage {
  token : Int32
  report : MeasuredReport
  left : MeasuredFrame
  right : MeasuredFrame
}

///|
priv enum ResultChange {
  Replace(Int32, MeasuredReport)
  Paint(Int32, Int32, MeasuredFrame)
}

///|
fn MeasuredReport::read(mode : String, raw : String) -> MeasuredReport {
  if raw == "" {
    return Empty(mode)
  }
  let json = try! @json.parse(raw)
  match mode {
    "compare" => Pair(try! @json.from_json(json))
    "history" => History(try! @json.from_json(json))
    _ => Search(try! @json.from_json(json))
  }
}

///|
fn ResultPage::view(self : ResultPage) -> @html.Html {
  let content = match self.report {
    Empty(mode) =>
      return result_note(
        match mode {
          "compare" => "运行对比后，可查看差异和复现步骤。"
          "goal" =>
            "运行目标搜索后，可查看目标是否可达和复现步骤。"
          "coverage" =>
            "运行覆盖检查后，可查看观察状态和未覆盖的操作。"
          _ => "重放当前记录后，可查看终点的事件和属性。"
        },
      )
    Pair(report) => report.view(self.left, self.right, self.token)
    Search(report) => report.view(self.left, self.right, self.token)
    History(report) => report.view(self.token)
  }
  @html.div(class="grid min-w-0 gap-2 wrap-anywhere", [
    @html.p(
      class="wb-stale hidden group-data-[stale=true]/result:block",
      "结果属于上一个文件/步骤，重新运行",
    ),
    content,
  ])
}

///|
type ResultReplace = (Int32, String, String) -> Unit

///|
type ResultPaint = (Int32, Int32, String, String, String) -> Unit

///|
/// Mount a result island. Canvas work starts after Rabbita has placed its nodes.
#export_name("mountWorkbenchResult")
pub fn mount_workbench_result(
  id : String,
  mode : String,
  subscribe : (ResultReplace, ResultPaint) -> Unit,
  ready : (Int32) -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    let (page, _) = @rabbita.create_state_with_init(
      init=fn(emit) {
        let initial : ResultPage = {
          token: 0,
          report: Empty(mode),
          left: Waiting,
          right: Waiting,
        }
        (
          initial,
          @cmd.custom_cmd(fn(scheduler) {
            subscribe(
              (token, mode, raw) => {
                scheduler.add(
                  emit(Replace(token, MeasuredReport::read(mode, raw))),
                )
              },
              fn(token, slot, size, raw, error) {
                let frame = if error != "" {
                  Failed(error)
                } else {
                  let endpoint : MeasuredEndpoint? = if raw == "" {
                    None
                  } else {
                    Some(try! @json.from_json(@json.parse(raw)))
                  }
                  Drawn(size, endpoint)
                }
                scheduler.add(emit(Paint(token, slot, frame)))
              },
            )
          }),
        )
      },
      update=fn(page, change, _) {
        match change {
          Replace(token, report) =>
            (
              { token, report, left: Waiting, right: Waiting, },
              @cmd.custom_cmd(_ => ready(token), kind=@cmd.after_render),
            )
          Paint(token, slot, frame) if token == page.token =>
            (
              if slot == 0 {
                { ..page, left: frame, }
              } else {
                { ..page, right: frame, }
              },
              @cmd.none,
            )
          Paint(_, _, _) => (page, @cmd.none)
        }
      },
    )
    page.view(page => page.view())
  }).mount(id)
}

///|
fn result_note(text : String) -> @html.Html {
  @html.p(class="text-caption text-muted", text)
}

///|
fn result_join(values : Array[String], sep~ : String = "、") -> String {
  if values.is_empty() {
    "无"
  } else {
    values.join(sep)
  }
}

///|
fn result_heading(
  title : String,
  status : String,
  tags : Array[String],
  local_pair~ : Bool = false,
) -> @html.Html {
  let (label, style) = match status {
    "different" => ("存在差异", "border-bad-edge bg-bad-soft text-bad")
    "equal" | "no-difference" =>
      (
        if local_pair {
          "限定范围内未发现差异"
        } else {
          "限定范围内一致"
        },
        "border-ok-edge bg-ok-soft text-ok",
      )
    "replayed" => ("重放完成", "border-ok-edge bg-ok-soft text-ok")
    "reached" => ("已找到", "border-ok-edge bg-ok-soft text-ok")
    "not-found" => ("未找到", "border-warn-edge bg-warn-soft text-warn")
    "inconclusive" =>
      ("本轮未得出结论", "border-warn-edge bg-warn-soft text-warn")
    _ => (status, "border-warn-edge bg-warn-soft text-warn")
  }
  @html.div(
    class="flex min-w-0 flex-wrap items-center gap-[5px]",
    [
      @html.h3(class="text-label leading-[1.35] font-bold", title),
      @html.span(class="wb-chip " + style, label),
      ..tags.map(tag => @html.span(class="wb-chip", tag)),
    ],
  )
}

///|
fn result_fact(
  label : String,
  value : String,
  mono~ : Bool = false,
) -> @html.Html {
  @html.fragment([
    @html.dt(label),
    @html.dd(class=if mono { "wb-mono" } else { "" }, value),
  ])
}

///|
fn MeasuredDifference::raw(
  self : MeasuredDifference,
  left : String,
  right : String,
) -> @html.Html {
  @html.details(class="wb-details", [
    @html.summary("原始差异"),
    @html.div(
      class="grid min-w-0 gap-1.5 pt-[7px] group-data-[stale=true]/result:opacity-55",
      [
        @html.strong("第 \{self.index} 步 · \{self.op} · \{self.field}"),
        @html.p(class="wb-mono", "\{left}：\{self.left}"),
        @html.p(class="wb-mono", "\{right}：\{self.right}"),
        if !self.targets.is_empty() {
          result_note("目标：" + self.targets.join(" | "))
        } else {
          @html.text("")
        },
      ],
    ),
  ])
}

///|
fn result_steps(title : String, steps : Array[String]) -> @html.Html {
  @html.details(class="wb-details", [
    @html.summary("\{title}（\{steps.length()} 步）"),
    @html.ol(
      class="wb-steps",
      steps.map(step => @html.li(class="wb-mono", step)),
    ),
  ])
}

///|
fn MeasuredFrame::figure(
  self : MeasuredFrame,
  slot : Int32,
  caption : String,
) -> @html.Html {
  let title = match self {
    Drawn(size, _) => "\{caption} · \{size}"
    _ => caption
  }
  @html.figure(
    class="grid min-w-0 content-start gap-[5px] rounded-md border border-line bg-surface p-[7px] group-data-[stale=true]/result:opacity-55",
    [
      @html.figcaption(class="text-caption leading-[1.4] text-muted", title),
      @html.canvas(
        class="h-auto max-w-full cursor-default rounded-sm border border-line bg-paper",
        hidden=!(self is Drawn(_, _)),
        attrs=@html.Attrs::build()
          .aria_label(caption)
          .attribute("data-outcome", slot.to_string()),
        "",
      ),
      match self {
        Waiting => result_note("正在回放画面…")
        Failed(error) =>
          @html.p(
            class="text-caption text-bad",
            "画面回放失败：\{error}",
          )
        Drawn(_, Some(endpoint)) =>
          result_note("到达时的状态：" + endpoint.summary())
        Drawn(_, None) => @html.text("")
      },
    ],
  )
}

///|
fn result_figures(
  left : MeasuredFrame,
  left_title : String,
  right : MeasuredFrame,
  right_title : String,
) -> @html.Html {
  @html.div(
    class="grid min-w-0 grid-cols-[repeat(auto-fit,minmax(min(100%,220px),1fr))] gap-2",
    [left.figure(0, left_title), right.figure(1, right_title)],
  )
}
