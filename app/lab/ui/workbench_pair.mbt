///|
fn Workbench::local_pair(
  self : Workbench,
  action : WorkbenchAction,
) -> @html.Html {
  fn file_info(label : String, summary : String) {
    @html.p(
      class="text-caption",
      label + (if summary == "" { "未选择" } else { summary }),
    )
  }
  @html.details(
    class="wb-details grid gap-1.5",
    hidden=self.active != "compare",
    [
      @html.summary("本地文件对照（可选）"),
      workbench_note(
        "两份 .riv 只在本机验证和比较，不上传，也不会修改当前场景与记录。每份不超过 16 MiB。",
      ),
      file_info("旧版：", self.old_file),
      file_info("新版：", self.new_file),
      @html.div(class=workbench_row, [
        wb_button(
          action,
          "local-old",
          "选择旧版",
          disabled=self.compare_running,
        ),
        wb_button(
          action,
          "local-new",
          "选择新版",
          disabled=self.compare_running,
        ),
        wb_button(
          action,
          "local-run",
          "运行本地对照",
          disabled=self.compare_running ||
            self.local_pending ||
            self.old_file == "" ||
            self.new_file == "",
        ),
        wb_button(
          action,
          "local-clear",
          "清除本地文件",
          disabled=self.compare_running ||
            (!self.local_pending && self.old_file == "" && self.new_file == ""),
        ),
      ]),
      workbench_note(
        "每轮最多尝试 8 次，探索深度 1，不扫描指针网格。两份文件输入项一致时，会再尝试最多 3 组组合输入。",
      ),
      @html.input(input_type=File, id="wbOldFile", accept=".riv", hidden=true),
      @html.input(input_type=File, id="wbNewFile", accept=".riv", hidden=true),
    ],
  )
}

///|
fn Workbench::history_summary(self : Workbench) -> @html.Html {
  @html.fragment([
    workbench_note(
      "回放到当前步骤，不会改变画面和操作记录。",
    ),
    @html.dl(class="wb-facts", [
      @html.dt("当前素材"),
      @html.dd(if self.loaded { self.name } else { "未加载素材" }),
      @html.dt("位置"),
      @html.dd("\{self.position} / \{self.total} 步"),
      @html.dt("运行时"),
      @html.dd(self.runtime),
      @html.dt("模式"),
      @html.dd(self.mode),
      @html.dt("原分支"),
      @html.dd(
        if self.backup {
          "可切回原分支"
        } else {
          "没有可切回的分支"
        },
      ),
      @html.dt("记录摘要"),
      @html.dd(if self.digest == "" { "—" } else { self.digest + "…" }),
    ]),
  ])
}
