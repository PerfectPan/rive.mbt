///|
fn close_heading(id : String, label : String) -> @html.Html {
  @html.form(method_="dialog", class="dialog-heading", [
    @html.h2(id~, label),
    @html.button(
      type_="submit",
      class="dialog-close",
      title="关闭",
      attrs=@html.Attrs::build().aria_label("关闭"),
      icon("M4 4l12 12M16 4 4 16"),
    ),
  ])
}

///|
fn guide_dialog() -> @html.Html {
  fn item(label : String, text : String) {
    @html.p([@html.b(label), @html.text(" " + text)])
  }
  @html.dialog(
    id="guide",
    attrs=@html.Attrs::build().aria_labelledby("guideTitle"),
    [
      close_heading("guideTitle", "Rive Lab 使用说明"),
      item(
        "静态编译", "选择画板和播放模式，点击「编译当前控件」。下载 .mjs 集成到应用，或下载 .html 直接打开。两种产物都不含操作记录。",
      ),
      item(
        "记录操作", "选择样本或打开 .riv 文件。点击、拖动和输入都会留下记录。播放时，Lab 会在记录末尾追加时间步。回到较早步骤再播放，只会回放已有记录。",
      ),
      item(
        "保留分支", "在较早步骤操作会创建新分支。「切回原分支」可恢复上一条记录，清空后也能切回。切换文件、画板、播放模式或刷新页面前，请先导出记录。",
      ),
      @html.p([
        @html.b("滚动与按键"),
        @html.text(
          " 滚轮和上下滑动只滚动页面。要滚动画板，请按住 ",
        ),
        @html.b("Alt / Option"),
        @html.text(
          " 并滚动滚轮。点击画布后可录制按键，Tab 用于页面导航。可单独开启或关闭悬停记录。",
        ),
      ]),
      item(
        "对照与回放", "「版本对照」可试用内置示例，也可比较两份本地文件。「覆盖检查」会对照官方 SDK 检查差异，也可搜索目标。切换运行时或开启「并排对照」会从头回放到当前步骤。",
      ),
      item(
        "导出", "JSON 记录需要原文件才能回放。「保存复现页」会把素材、运行时和截至当前位置的操作放进 HTML。分享前请检查输入的文字和属性值。AOT 可将支持的控件编译成独立 JS 模块或 HTML，不包含操作记录。",
      ),
      item(
        "限制", ".riv 文件不超过 16 MiB，AOT 编译限 1 MiB。每份记录最多 2048 步、1 MiB。Lab 不执行嵌入脚本。请勿输入密码等敏感信息。",
      ),
    ],
  )
}

///|
fn pixels_dialog() -> @html.Html {
  @html.dialog(
    id="pixelDialog",
    attrs=@html.Attrs::build().aria_labelledby("pixelTitle"),
    class="w-[min(890px,92vw)]",
    [
      close_heading("pixelTitle", "当前帧像素差异"),
      @html.p(id="pixelSummary", ""),
      @html.canvas(
        id="pixelMap",
        class="mt-3 h-auto cursor-default",
        attrs=@html.Attrs::build().aria_label("当前帧像素差异"),
        @html.nothing,
      ),
    ],
  )
}

///|
fn save_dialog() -> @html.Html {
  @html.dialog(
    id="confirmPage",
    attrs=@html.Attrs::build().aria_labelledby("saveTitle"),
    [
      @html.form(method_="dialog", [
        @html.h2(id="saveTitle", "保存可直接打开的复现页"),
        @html.p(
          "这个 HTML 会内嵌当前素材、运行时和截至当前位置的操作，其中可能包含输入文字和属性值。接收者可离线在浏览器中回放，分享前请检查并确认没有敏感内容。",
        ),
        @html.p(class="flex justify-end gap-2", [
          @html.button(type_="submit", value="cancel", "取消"),
          @html.button(
            type_="submit",
            class="primary-action",
            value="save",
            "保存 HTML",
          ),
        ]),
      ]),
    ],
  )
}
