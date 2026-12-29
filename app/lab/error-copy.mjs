export const RIV_EXTENSION_MESSAGE = "请选择扩展名为 .riv 的文件。";

export function aotRejection(raw) {
  if (raw === "unsupported record 435 ViewModel") return "AOT 暂不支持这个素材的视图模型（435 ViewModel）。换播放模式也无法编译。";
  const record = /^unsupported record (\d+ \w+)$/.exec(raw);
  if (record) return `文件中含有 AOT 暂不支持的对象（${record[1]}）。编译时会检查所有画板。`;
  const property = /^unsupported property (\d+) on (\w+)$/.exec(raw);
  if (property) return `AOT 暂不支持文件中 ${property[2]} 对象的属性 ${property[1]}。`;
  if (/require their state machine/.test(raw)) return "这个控件需要在「播放模式」中选择状态机才能用 AOT 编译。";
  if (/[\u4e00-\u9fff]/.test(raw)) return raw;
  return "AOT 编译未通过。\n" + raw;
}

export function openRivMessage(raw, { preflight = false } = {}) {
  if (preflight) {
    if (/ScriptAsset|ShaderAsset|Unknown Rive type/.test(raw)) {
      return "此文件未通过 Lab 的对照预检。请换用不含脚本、着色器等受限内容的 .riv 文件。\n原始诊断：" + raw;
    }
    return "此文件未通过 Lab 的对照预检。请换用可在 Rive 中打开的有效 .riv 文件。\n原始诊断：" + raw;
  }
  return "无法打开这个 .riv 文件，文件头或内容格式不受支持。请换用可在 Rive 中打开的文件。\n原始诊断：" + raw;
}
