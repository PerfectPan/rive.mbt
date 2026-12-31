///|
#derive(@json.FromJson)
priv struct RoutePath {
  edge : Int32
  from : Int32
  via : String
  target : String
  end : String
}

///|
#derive(@json.FromJson)
priv struct RouteCell {
  edge : Int32
  selected : Bool
}

///|
#derive(@json.FromJson)
priv struct RouteMatrix {
  headers : Array[String]
  rows : Array[(String, Array[RouteCell])]
}

///|
#derive(@json.FromJson)
priv struct RouteResults {
  states : Int32
  edges : Int32
  matrix : RouteMatrix?
  paths : Array[RoutePath]
  limited : Bool
}

///|
#derive(@json.FromJson)
priv struct AnalysisDifference {
  sides : String
  witness : DifferenceWitness?
}

///|
#derive(@json.FromJson)
priv struct DifferenceWitness {
  detail : String
  observation : String
  original : Int32
  reduced : Int32
  minimal : Bool
}

///|
#derive(@json.FromJson)
priv struct AnalysisPage {
  id : Int32
  hint : String?
  no_targets : Bool?
  routes : RouteResults?
  scan : TimingScan?
  difference : AnalysisDifference?
}

///|
type AnalysisAction = (String, Int32) -> Unit

///|
fn analysis_button(
  action : AnalysisAction,
  name : String,
  label : String,
  index~ : Int32 = 0,
  caption? : String,
  class~ : String = "",
) -> @html.Html {
  let attrs = @html.Attrs::build()
  if caption is Some(value) {
    attrs.aria_label(value) |> ignore
  }
  @html.button(
    type_="button",
    class="min-w-0 max-w-full wrap-anywhere " + class,
    title?=caption,
    attrs~,
    on_click=@cmd.custom_cmd(_ => action(name, index)),
    label,
  )
}

///|
fn analysis_title(title : String) -> @html.Html {
  @html.h3(class="text-body text-ink", title)
}

///|
fn route_matrix(matrix : RouteMatrix, act : AnalysisAction) -> @html.Html {
  fn label(text : String) {
    @html.span(class="truncate text-caption", title=text, text)
  }
  let cells = [label("起点")]
  for header in matrix.headers {
    cells.push(label(header))
  }
  for row in matrix.rows {
    let (name, entries) = row
    cells.push(label(name))
    for i, cell in entries {
      let caption = name +
        " → " +
        matrix.headers[i] +
        (if cell.selected {
          "，两条路径都选中目标"
        } else {
          "，未全部选中"
        })
      cells.push(
        analysis_button(
          act,
          "edge",
          if cell.selected {
            "✓"
          } else {
            "!"
          },
          index=cell.edge,
          caption~,
          class="min-h-[30px] border-transparent p-1 text-caption " +
            (if cell.selected {
              "bg-ok-soft text-ok"
            } else {
              "bg-bad-soft text-bad"
            }),
        ),
      )
    }
  }
  @html.fragment([
    @html.p(
      "行是起点，列是目标。点击格子重放实际指针操作。",
    ),
    @html.div(
      class="grid min-w-0 grid-cols-4 items-center gap-1 text-center",
      cells,
    ),
    @html.small("✓ 表示语义操作和指针操作后都选中了目标。"),
  ])
}

///|
fn RouteResults::view(self : RouteResults, act : AnalysisAction) -> @html.Html {
  @html.fragment([
    analysis_title("\{self.states} 个状态，\{self.edges} 条操作"),
    if self.matrix is Some(matrix) {
      route_matrix(matrix, act)
    } else if self.paths.is_empty() {
      @html.p(
        "本轮没有观察到变化。可尝试其他控件或指定时序。",
      )
    } else {
      @html.div(
        class="grid gap-[5px]",
        self.paths.map(fn(path) {
          let via = match path.via {
            "pointer" => "指针"
            "semantic" => "语义"
            "tap" => "点击"
            "input" => "输入"
            "grid" => "网格"
            "wait" => "等待"
            other => other
          }
          analysis_button(
            act,
            "edge",
            "\{path.from} · \{via} \{path.target} → \{path.end}",
            index=path.edge,
            class="px-2 py-1.5 text-left",
          )
        }),
      )
    },
    if self.limited {
      @html.small("已达到本轮探索上限，仍可能有其他路径。")
    } else {
      @html.nothing
    },
  ])
}

///|
fn AnalysisDifference::view(
  self : AnalysisDifference,
  act : AnalysisAction,
) -> @html.Html {
  let body = if self.witness is Some(witness) {
    @html.fragment([
      @html.p(witness.detail),
      @html.small(witness.observation),
      @html.p(
        "复现从 \{witness.original} 步缩到 \{witness.reduced} 步。" +
        (if witness.minimal {
          "逐项删除后无法保持同一差异。"
        } else {
          "已达到本次尝试上限。"
        }),
      ),
      analysis_button(
        act,
        "reduce",
        "载入缩减记录",
        class="primary-action justify-self-start",
      ),
    ])
  } else {
    @html.p(
      "当前记录的绑定、语义状态、焦点、输入和事件未发现差异。此处不比较像素。",
    )
  }
  @html.fragment([analysis_title(self.sides), body])
}

///|
fn analysis_hint(id : String) -> String {
  match id {
    "aurora" =>
      "点击画面里的光幕模式按钮，观察状态切换。可在「静态编译」中生成独立控件。"
    "reef" => "点击平静、涌流、风暴或投喂，观察画面变化。"
    "foundry" =>
      "调整速度或切换点火、停机，再用「静态编译」下载独立模块。"
    "tide" =>
      "切到 AOT，在「语义与输入」里点色块换色。把「水母」从 0 改为 1，光会移到右边。"
    "atlas" =>
      "点击「编译当前控件」，展开「布局框」查看六张图的位置。下载 HTML 后可以逐个查看边界。"
    "florist" =>
      "切到 AOT，点「播放」。轻触亮窗或把鼠标移上去，窗光和招牌花心会变绿。每 1.5 秒换一扇窗。"
    "sky" =>
      "点击画面下方的图标，或探索三种天色之间的切换路径。"
    "pulse" =>
      "点击「扫描时序」，找出同一位置在 MoonBit 与官方 SDK 中结果不同的时刻。"
    "radio" =>
      "调整频率，再切到 AOT。重放记录，检查调频动画和指针。"
    "airship" =>
      "点击艇身切换昼夜，按播放查看过渡。飞行和光照使用独立的时钟。"
    "signal" =>
      "点击开关，再按播放查看过渡。可切到 AOT 下载独立模块。"
    "orbit" =>
      "按播放查看旋转与星光。可以在任意记录位置切换运行时。"
    "koi" =>
      "切到 AOT，与官方 SDK 并排查看三条鱼的动作，或导出独立模块。"
    _ =>
      "探索路径会从起点尝试可用控件和有限的点击位置。定位分歧会从头重放当前记录。"
  }
}

///|
/// Keep analysis results and the editable scan range in their own region.
#export_name("mountAnalysisPane")
pub fn mount_analysis_pane(
  subscribe : ((String) -> Unit) -> Unit,
  action : (Int32, String, Int32) -> Unit,
  sync_picker : () -> Unit,
) -> Unit {
  @rabbita.new(fn() {
    observe_host("{\"id\":0}", subscribe, after_render=sync_picker).view(fn(
      raw,
    ) {
      let page : AnalysisPage = try! @json.from_json(@json.parse(raw))
      let act = (name, index) => action(page.id, name, index)
      let content = if page.routes is Some(routes) {
        routes.view(act)
      } else if page.scan is Some(scan) {
        scan.view(act)
      } else if page.difference is Some(difference) {
        difference.view(act)
      } else if page.hint is Some(hint) {
        @html.p(analysis_hint(hint))
      } else if page.no_targets == Some(true) {
        @html.p(
          "没有可按名称定位的点击目标，请用脉冲信标或其他带语义按钮的文件。",
        )
      } else {
        @html.nothing
      }
      // Keep a draft for rescans, but reset it when a new scan starts with the defaults.
      let key = if page.scan is Some(scan) {
        scan.session.to_string()
      } else {
        "result"
      }
      let children : Map[String, @html.Html] = Map([(key, content)])
      @html.div(class="grid min-w-0 gap-[9px] [&>p]:leading-[1.65]", children)
    })
  }).mount("results")
}
