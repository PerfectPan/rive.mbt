///|
#derive(@json.FromJson, Eq)
priv struct GoalSummary {
  kind : String
  name : String
  value : String
  negative : Bool
}

///|
fn GoalSummary::label(self : GoalSummary) -> String {
  let verb = match self.kind {
    "event" => if self.negative { "不触发事件" } else { "触发事件" }
    "value" => return "属性「\{self.name}」为 \{self.value}"
    "visible" => if self.negative { "隐藏" } else { "显示" }
    "focused" => if self.negative { "未聚焦" } else { "聚焦" }
    _ => if self.negative { "未选中" } else { "选中" }
  }
  "\{verb}「\{self.name}」"
}

///|
#derive(@json.FromJson, Eq)
priv struct ReachedStep {
  index : Int32
  op : String
}

///|
#derive(@json.FromJson, Eq)
priv struct ActionSummary {
  name : String
  action : String
}

///|
#derive(@json.FromJson, Eq)
priv struct UncoveredItem {
  reason : String
  via : String
  name : String
  error : String
}

///|
fn UncoveredItem::description(self : UncoveredItem) -> String {
  let via = match self.via {
    "semantic" => "语义操作"
    "pointer" => "指针操作"
    "grid" => "指针网格"
    "input" => "输入"
    "wait" => "等待"
    "edge" => "边缘采样"
    "tap" => "点击"
    "" => "路径"
    other => other
  }
  let reason = if self.reason == "" { "未覆盖" } else { self.reason }
  [reason, via, self.name, self.error].filter(s => s != "").join(" · ")
}

///|
#derive(@json.FromJson, Eq)
priv struct InputSummary {
  index : Int32
  name : String
  kind : String
  attempted : Bool
  count : Int32
  candidates : Int32
  values : String
}

///|
fn InputSummary::description(self : InputSummary) -> String {
  let state = if self.attempted { "已尝试" } else { "未尝试" }
  let choices = if self.candidates > 0 {
    " · 候选 \{self.candidates}"
  } else {
    ""
  }
  let values = if self.values != "" { " · " + self.values } else { "" }
  "输入 \{self.index} · \{self.name}（\{self.kind}）· \{state} · 取值 \{self.count}" +
  choices +
  values
}

///|
#derive(@json.FromJson, Eq)
priv struct CoverageSummary {
  observations : Int32
  truncated : Bool
  events : Array[String]
  raw_changes : Int32
  echoes : Int32
  action_count : Int32
  actions : Array[ActionSummary]
  uncovered_count : Int32
  uncovered : Array[UncoveredItem]
  input_count : Int32
  inputs : Array[InputSummary]
}

///|
fn CoverageSummary::details(
  self : CoverageSummary,
  failure_count : Int32,
  failures : Array[String],
) -> @html.Html {
  let body = [
    @html.summary("覆盖明细"),
    result_note(
      "语义动作 \{self.action_count} 个 · 未覆盖 \{self.uncovered_count} 项 · 其它状态或事件变化 \{self.raw_changes} 次 · 仅输入值更新 \{self.echoes} 次",
    ),
  ]
  if !self.actions.is_empty() {
    let names = self.actions.map(fn(item) {
      let name = if item.name == "" { "控件" } else { item.name }
      if item.action == "" || item.action == "tap" {
        name
      } else {
        name + "·" + item.action
      }
    })
    body.push(
      result_note(
        "语义动作：" +
        names.join("、") +
        (if self.action_count > names.length() { " …" } else { "" }),
      ),
    )
  }
  if !self.uncovered.is_empty() {
    body.push(
      result_note(
        "未覆盖明细（显示 \{self.uncovered.length()} / \{self.uncovered_count}）：",
      ),
    )
    body.push(
      @html.ul(
        class="wb-steps",
        self.uncovered.map(item => @html.li(class="wb-mono", item.description())),
      ),
    )
  }
  if failure_count > 0 {
    body.push(
      result_note("回放失败 \{failure_count} 条：" + failures.join("。")),
    )
  }
  if self.input_count > self.inputs.length() {
    body.push(
      result_note(
        "输入明细（显示 \{self.inputs.length()} / \{self.input_count}）：",
      ),
    )
  }
  if !self.inputs.is_empty() {
    body.push(
      @html.ul(
        class="wb-steps",
        self.inputs.map(input => @html.li(class="wb-mono", input.description())),
      ),
    )
  }
  @html.details(class="wb-details", body)
}

///|
#derive(@json.FromJson, Eq)
priv struct SearchReport {
  status : String
  asset : String
  mode : String
  position : Int32
  duration : String
  attempts : Int32
  limits : Array[String]
  goal : GoalSummary?
  first : MeasuredDifference?
  reached : ReachedStep?
  steps : Array[String]?
  coverage : CoverageSummary?
  failure_count : Int32
  failures : Array[String]
}

///|
fn SearchReport::view(
  self : SearchReport,
  left : MeasuredFrame,
  right : MeasuredFrame,
  token : Int32,
) -> @html.Html {
  let is_goal = self.goal is Some(_)
  let origin = if self.position > 0 {
    "使用前 \{self.position} 步记录"
  } else {
    "从起点开始"
  }
  let target = self.goal.map(g => " · 目标：" + g.label()).unwrap_or("")
  let facts = [
    result_fact("耗时", self.duration),
    result_fact("尝试", "\{self.attempts} 次"),
  ]
  if self.coverage is Some(c) {
    facts.push(
      result_fact(
        "观察状态",
        c.observations.to_string() +
        (if c.truncated { "（已截断）" } else { "" }),
      ),
    )
    facts.push(result_fact("事件", result_join(c.events)))
  }
  if !self.limits.is_empty() {
    facts.push(result_fact("限制因素", result_join(self.limits)))
  } else if !is_goal && self.status == "no-difference" {
    facts.push(result_fact("限制因素", "无（本轮范围内完成）"))
  }
  let body = [
    result_heading(
      if is_goal {
        "目标搜索"
      } else {
        "覆盖检查"
      },
      self.status,
      [if is_goal { "MoonBit" } else { "MoonBit 对比官方 SDK" }],
    ),
    @html.div(
      class="text-muted",
      file_label(
        self.asset,
        identity=token.to_string(),
        info="\{self.mode} · \{origin}\{target}",
      ),
    ),
    @html.dl(class="wb-facts", facts),
  ]
  match (is_goal, self.status, self.first) {
    (true, "reached", _) => {
      body.push(
        result_note(
          "已在本轮范围内找到目标，并再次验证了同一终点。",
        ),
      )
      if self.reached is Some(step) {
        body.push(
          @html.p(
            class="wb-mono",
            "达成步骤：第 \{step.index} 步 · \{step.op}",
          ),
        )
      }
      if self.steps is Some(steps) {
        body.push(left.figure(0, "MoonBit · 到达目标时的画面"))
        body.push(result_steps("目标复现步骤", steps))
      }
    }
    (true, "not-found", _) =>
      body.push(
        result_note(
          "在本轮限定的深度和尝试次数内未找到目标，没有可复现的步骤。可查看限制因素后重新运行。",
        ),
      )
    (true, _, _) =>
      body.push(
        result_note(
          "本轮检查未完成，暂时无法判断目标是否可达。请查看限制因素后重新运行。",
        ),
      )
    (false, "different", Some(diff)) => {
      body.push(@html.p(@html.strong(diff.description)))
      body.push(diff.raw("MoonBit", "官方 SDK"))
      if self.steps is Some(steps) {
        body.push(result_figures(left, "MoonBit", right, "官方 SDK"))
        body.push(result_steps("缩减后的复现步骤", steps))
      }
    }
    (false, "no-difference", _) =>
      body.push(
        result_note(
          "已在固定范围内完成覆盖，MoonBit 与官方 SDK 未发现可观察差异（不比较像素）。",
        ),
      )
    _ =>
      body.push(
        result_note(
          "本轮检查未完成，暂时无法判断。请查看限制因素。",
        ),
      )
  }
  if self.coverage is Some(c) {
    body.push(c.details(self.failure_count, self.failures))
  }
  @html.fragment(body)
}
