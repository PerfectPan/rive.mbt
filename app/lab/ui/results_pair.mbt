///|
#derive(@json.FromJson, Eq)
priv struct CompareReport {
  local_pair : Bool
  left : String
  right : String
  status : String
  backend : String
  duration : String
  probe_method : String
  probes : Int32
  attempts : Int32
  failed : Int32
  minimal : Bool
  limits : Array[String]
  first : MeasuredDifference?
  left_steps : Array[String]?
  right_steps : Array[String]?
}

///|
fn CompareReport::view(
  self : CompareReport,
  left : MeasuredFrame,
  right : MeasuredFrame,
  token : Int32,
) -> @html.Html {
  let (left_title, right_title) = if self.local_pair {
    ("旧版", "新版")
  } else {
    (self.left, self.right)
  }
  let intro = if self.local_pair {
    let probes = if self.probe_method == "composed" {
      " 尝试 \{self.probes} 组组合输入后发现差异。"
    } else if self.probes > 0 {
      " 尝试了 \{self.probes} 组组合输入。"
    } else {
      ""
    }
    @html.div(class="text-caption text-muted", [
      @html.div(
        file_label(self.left, identity=token.to_string(), prefix="旧版："),
      ),
      @html.div(
        file_label(self.right, identity=token.to_string(), prefix="新版："),
      ),
      result_note(
        "本机文件对照不修改当前素材与记录。" + probes,
      ),
    ])
  } else {
    result_note("内置示例对照，与当前素材无关。")
  }
  let facts = [result_fact("耗时", self.duration)]
  match self.status {
    "different" => {
      let count = self.left_steps.map(s => s.length()).unwrap_or(0)
      let reduced = if self.minimal {
        "已逐项删除并复测"
      } else {
        "缩减达到尝试上限"
      }
      let failed = if self.failed > 0 {
        " · 回放失败 \{self.failed}"
      } else {
        ""
      }
      facts.push(
        result_fact(
          "复现步骤",
          "\{count} 步 · \{reduced} · 尝试 \{self.attempts} 次" + failed,
        ),
      )
    }
    "equal" | "no-difference" =>
      facts.push(
        result_fact(
          "结论",
          if self.local_pair {
            "在固定范围与组合输入采样内未发现差异。未发现差异不代表两份文件完全相同。"
          } else {
            "在这条记录上未发现可观察差异，不证明逐像素一致。"
          },
        ),
      )
    _ => {
      facts.push(result_fact("尝试", "\{self.attempts} 次"))
      facts.push(
        result_fact(
          "结论", "本轮检查未完成，暂时无法判断。请查看限制因素。",
        ),
      )
    }
  }
  if !self.limits.is_empty() {
    facts.push(result_fact("限制因素", result_join(self.limits)))
  }
  let body = [
    result_heading(
      if self.local_pair {
        "本地文件对照"
      } else {
        "内置示例对照"
      },
      self.status,
      [self.backend],
      local_pair=self.local_pair && self.status == "no-difference",
    ),
    intro,
  ]
  if self.status == "different" && self.first is Some(diff) {
    body.push(@html.p(@html.strong(diff.description)))
  }
  body.push(@html.dl(class="wb-facts", facts))
  if self.status == "different" && self.first is Some(diff) {
    body.push(diff.raw(left_title, right_title))
    body.push(result_figures(left, left_title, right, right_title))
    if self.left_steps is Some(steps) {
      body.push(result_steps("旧版复现步骤", steps))
    }
    if self.right_steps is Some(steps) {
      body.push(result_steps("新版复现步骤", steps))
    }
  }
  @html.fragment(body)
}
