///|
#derive(Eq)
priv struct History {
  total : Int32
  position : Int32
  first : Int32
  steps : Array[String]
  backup : Bool
  highlight : Bool
}

///|
fn history_note(total : Int32, position : Int32, backup : Bool) -> String {
  if total == 0 {
    if backup {
      "当前记录为空，可点「切回原分支」恢复上一条记录。"
    } else {
      "还没有操作记录。点击画面里的控件、输入文字或按「播放」，操作会出现在这里。"
    }
  } else if position < total {
    "当前位置在较早步骤。继续操作会创建新分支，之后可点「切回原分支」恢复上一条记录。"
  } else if backup {
    "已停在最新一步。可拖动进度条回到任意一步，或点「切回原分支」查看另一条记录。"
  } else {
    "拖动进度条回到任意一步。导出只包含到当前位置为止的操作。"
  }
}

///|
fn History::view(self : History, seek : (Int32) -> Unit) -> @html.Html {
  fn step(index : Int32, label : String, numbered : Bool) {
    let active = index == self.position
    let attrs = @html.Attrs::build()
    if active {
      attrs.aria_current("step") |> ignore
    }
    let state = if active {
      "border-line bg-surface text-ink" +
      (if self.highlight { " motion-safe:animate-step" } else { "" })
    } else if index > self.position {
      "border-dashed border-line bg-transparent text-muted"
    } else {
      "border-transparent bg-paper"
    }
    @html.button(
      type_="button",
      attrs~,
      on_click=@cmd.custom_cmd(_ => seek(index)),
      class="max-w-[230px] shrink-0 truncate font-medium enabled:hover:bg-accent-soft " +
        state,
      [
        if numbered {
          @html.small(class="mr-[5px] font-mono", index.to_string())
        } else {
          @html.nothing
        },
        @html.text(label),
      ],
    )
  }
  let steps = [step(0, "起点", false)]
  if self.first > 0 {
    steps.push(step(self.first, "… \{self.first}", false))
  }
  for i, text in self.steps {
    steps.push(step(self.first + i + 1, text, true))
  }
  @html.fragment([
    @html.div(class="heading history-head flex-wrap", [
      @html.div(class="flex items-center gap-2", [
        @html.h2(id="historyTitle", [
          icon("M2 10h3l2.7-6 4.5 12L15 10h3"),
          @html.text("操作记录"),
        ]),
        @html.small(
          id="position",
          class="font-mono text-caption",
          "\{self.position} / \{self.total}",
        ),
      ]),
      @html.div(class="history-actions flex flex-wrap items-center gap-px", [
        @html.button(id="undo", hidden=!self.backup, "切回原分支"),
        @html.button(id="clear", disabled=self.total == 0, "清空"),
        @html.button(id="loadTrace", "导入记录"),
        @html.button(id="saveTrace", "导出 JSON"),
        @html.button(id="savePage", "保存复现页"),
      ]),
    ]),
    @html.div(
      id="steps",
      class="mt-2.5 mb-1.5 flex gap-1.5 overflow-x-auto overflow-y-hidden px-px pt-[3px] pb-1.5 " +
        "[scrollbar-width:thin] [scrollbar-color:var(--color-muted)_transparent]",
      steps,
    ),
    @html.div(
      id="historyNote",
      class="text-caption wrap-anywhere text-muted",
      history_note(self.total, self.position, self.backup),
    ),
  ])
}

///|
/// Request only the visible range of labels, even for a long recording.
#export_name("mountHistory")
pub fn mount_history(
  subscribe : ((Int32, Int32, Bool, Bool, (Int32) -> String) -> Unit) -> Unit,
  seek : (Int32) -> Unit,
  center : () -> Unit,
) -> Unit {
  let initial = History::{
    total: 0,
    position: 0,
    first: 0,
    steps: [],
    backup: false,
    highlight: false,
  }
  @rabbita.new(fn() {
    let history = observe_host(initial, after_render=center, fn(emit) {
      subscribe(fn(total, position, backup, highlight, read) {
        let first = (position - 14).max(0)
        let count = (position + 6).min(total) - first
        let steps = Array::makei(count, i => read(first + i))
        emit(History::{ total, position, first, steps, backup, highlight, })
      })
    })
    history.view(h => h.view(seek))
  }).mount("history")
}
