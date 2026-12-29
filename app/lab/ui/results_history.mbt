///|
#derive(@json.FromJson, Eq)
priv struct HistoryReport {
  runtime : String
  position : Int32
  total : Int32
  asset : String
  duration : String
  endpoint : MeasuredEndpoint
}

///|
fn MeasuredEndpoint::summary(self : MeasuredEndpoint) -> String {
  let parts = [
    "事件：" + result_join(self.events),
    "属性：" + result_join(self.values.map(v => v.1), sep=" / "),
  ]
  if !self.selected.is_empty() {
    parts.push("选中：" + result_join(self.selected))
  }
  if self.focus {
    parts.push("键盘焦点：有")
  }
  parts.join(" · ")
}

///|
fn HistoryReport::view(self : HistoryReport, token : Int32) -> @html.Html {
  let end = self.endpoint
  @html.fragment([
    result_heading("重放结果", "replayed", [
      self.runtime,
      "位置 \{self.position} / \{self.total}",
    ]),
    @html.dl(class="wb-facts", [
      result_fact("运行时", self.runtime),
      result_fact("耗时", self.duration),
      result_fact("事件", result_join(end.events)),
      result_fact(
        "属性",
        result_join(end.values.map(v => v.0 + "=" + v.1), sep=" · "),
        mono=!end.values.is_empty(),
      ),
      result_fact(
        "输入",
        result_join(
          end.inputs.map(v => if v == "" { "未设置" } else { v }),
          sep=" / ",
        ),
        mono=true,
      ),
      result_fact("选中", result_join(end.selected)),
      result_fact("键盘焦点", if end.focus { "有" } else { "无" }),
      result_fact("语义节点数", end.nodes.to_string()),
      @html.dt("素材"),
      @html.dd(file_label(self.asset, identity=token.to_string())),
    ]),
  ])
}
