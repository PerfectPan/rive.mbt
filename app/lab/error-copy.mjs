export const RIV_EXTENSION_MESSAGE = "请选择扩展名为 .riv 的文件。";

export function openRivMessage(raw, { preflight = false } = {}) {
  if (preflight) {
    if (/ScriptAsset|ShaderAsset|Unknown Rive type/.test(raw)) {
      return "此文件未通过 Lab 的对照预检。请换用不含脚本、着色器等受限内容的 .riv 文件。\n原始诊断：" + raw;
    }
    return "此文件未通过 Lab 的对照预检。请换用可在 Rive 中打开的有效 .riv 文件。\n原始诊断：" + raw;
  }
  return "无法打开这个 .riv 文件，文件头或内容格式不受支持。请换用可在 Rive 中打开的文件。\n原始诊断：" + raw;
}
