///|
fn Workbench::coverage_form(
  self : Workbench,
  action : WorkbenchAction,
) -> @html.Html {
  let scope = if self.position <= 0 || self.total == 0 {
    "从起点开始"
  } else {
    "使用前 \{self.position.min(self.total)} 步（共 \{self.total} 步）"
  }
  let field = "grid min-w-0 gap-1 text-caption text-muted"
  let kinds = [
    ("target", "控件状态"),
    ("event", "事件"),
    ("value", "监视属性"),
  ]
  let prop = self.watch.iter().find_first(item => item.path == self.goal_path)
  fn input(id : String, hint : String) {
    @html.input(
      input_type=Text,
      id~,
      placeholder=hint,
      auto_complete="off",
      class="min-h-[34px] w-full min-w-0 rounded-md px-[9px] py-1.5 text-ink pointer-coarse:min-h-10",
      attrs=@html.Attrs::build().disabled(self.coverage_running),
    )
  }
  fn candidates(labels : Array[String], kind : String, prefix : String) {
    labels.map(label => {
      @html.button(
        type_="button",
        class="wb-choice",
        disabled=self.coverage_running,
        attrs=@html.Attrs::build()
          .attribute("data-wb-action", "goal-candidate-" + kind)
          .aria_label("使用" + prefix + "候选 " + label),
        on_click=@cmd.custom_cmd(_ => action("goal-candidate-" + kind, label)),
        prefix + "：" + label,
      )
    })
  }
  @html.fragment([
    if self.loaded {
      file_label(
        self.name,
        identity=self.digest,
        prefix="当前素材：",
        info="\{self.mode} · \{scope}",
      )
    } else {
      @html.p(
        class="text-caption",
        "当前没有已加载素材，覆盖检查不可用。",
      )
    },
    @html.div(
      class=workbench_row,
      attrs=@html.Attrs::build().role("group").aria_label("覆盖检查方式"),
      [
        wb_button(
          action,
          "coverage-mode-coverage",
          "对照官方 SDK",
          pressed=!self.goal_mode,
          disabled=self.coverage_running,
        ),
        wb_button(
          action,
          "coverage-mode-goal",
          "目标搜索",
          pressed=self.goal_mode,
          disabled=self.coverage_running,
        ),
      ],
    ),
    workbench_note(
      if self.goal_mode {
        "使用新的 MoonBit 实例搜索，每轮最多尝试 8 次。"
      } else {
        "使用新的 MoonBit 和官方 SDK 实例对照，每轮最多尝试 8 次。"
      },
    ),
    @html.div(
      class="grid min-w-0 gap-1.5 border-t border-line pt-[7px]",
      hidden=!self.goal_mode,
      [
        workbench_note(
          "从当前素材、模式和已有操作出发，寻找能让目标成立的操作。",
        ),
        @html.div(
          class=workbench_row,
          attrs=@html.Attrs::build().role("group").aria_label("目标类型"),
          kinds.map(fn(pair) {
            let (kind, label) = pair
            wb_button(
              action,
              "goal-kind-" + kind,
              label,
              pressed=self.goal_kind == kind,
              disabled=self.coverage_running,
            )
          }),
        ),
        @html.label(class=field, hidden=self.goal_kind != "target", [
          @html.span("控件标签"),
          input("wbGoalTarget", "控件标签，例如 Night"),
        ]),
        @html.label(class=field, hidden=self.goal_kind != "event", [
          @html.span("事件名"),
          input("wbGoalEvent", "事件名，例如 Success"),
        ]),
        @html.div(class=field, hidden=self.goal_kind != "value", [
          @html.span("监视属性"),
          @html.div(
            id="wbGoalWatch",
            class=workbench_row,
            if self.watch.is_empty() {
              [
                @html.span(
                  class="text-caption text-muted",
                  "当前记录没有监视属性，可以改用控件状态或事件搜索。",
                ),
              ]
            } else {
              self.watch.map(item => {
                @html.button(
                  type_="button",
                  class="wb-choice",
                  disabled=self.coverage_running,
                  attrs=@html.Attrs::build()
                    .attribute("data-wb-action", "goal-path")
                    .attribute("data-path", item.path)
                    .aria_pressed((item.path == self.goal_path).to_string()),
                  on_click=@cmd.custom_cmd(_ => action("goal-path", item.path)),
                  "\{item.path} · \{item.kind}",
                )
              })
            },
          ),
          @html.span(
            class="text-caption text-muted",
            if prop is Some(item) {
              "当前属性：\{item.path}（\{item.kind}）"
            } else {
              "当前记录没有监视属性"
            },
          ),
          @html.label(class=field, [
            @html.span("期望值"),
            input(
              "wbGoalEquals",
              match prop {
                Some({ kind: "boolean", .. }) => "true 或 false"
                Some({ kind: "number", .. }) => "数值，例如 0.5"
                Some({ kind: "color", .. }) => "#rrggbbaa，例如 #ff8800cc"
                _ => "文本或枚举值"
              },
            ),
          ]),
        ]),
        @html.div(
          id="wbGoalCandidates",
          class=workbench_row,
          hidden=self.targets.is_empty() && self.events.is_empty(),
          [
            @html.span(class="text-caption text-muted", "候选"),
            ..candidates(self.targets, "target", "控件"),
            ..candidates(self.events, "event", "事件"),
          ],
        ),
      ],
    ),
  ])
}
