export const RIV_EXTENSION_MESSAGE = "请选择扩展名为 .riv 的文件。";

export function aotRejection(raw) {
  if (raw === "animated clipping source is unsupported") {
    return `AOT 目前只支持固定遮罩。请检查裁剪源及其上级节点的关键帧。\n${raw}`;
  }
  if (raw === "cyclic clipping masks") {
    return `遮罩之间存在循环引用。请检查每个遮罩的裁剪源及其所在的组。\n${raw}`;
  }
  if (raw === "unsupported record 435 ViewModel") return "AOT 暂不支持这个素材的视图模型（435 ViewModel）。换播放模式也无法编译。";
  const record = /^unsupported record (\d+ \w+)$/.exec(raw);
  if (record) return `文件中含有 AOT 暂不支持的对象（${record[1]}）。编译时会检查所有画板。`;
  const property = /^unsupported property (\d+) on (\w+)$/.exec(raw);
  if (property) return `AOT 暂不支持文件中 ${property[2]} 对象的属性 ${property[1]}。`;
  if (/require their state machine/.test(raw)) return "这个控件需要在「播放模式」中选择状态机才能用 AOT 编译。";
  if (/limit exceeded|budget exceeded|^file exceeds /i.test(raw)) {
    return `AOT 编译超出资源限制（${raw}）。请精简素材，或改用完整播放器。`;
  }
  if (raw === "invalid Solo number default") {
    return `用数值切换 Solo 时，请把默认序号设为从 0 开始的整数。\n${raw}`;
  }
  if (/^(?:scalar |(?:invalid|unsupported|duplicate|unexpected) scalar )/.test(raw)) {
    return `请检查颜色和数值的绑定路径。AOT 只支持单画板的根属性，其他结构可继续用 MoonBit 播放。\n${raw}`;
  }
  if (/^(?:invalid (?:string|Solo|model path name)|duplicate Solo option name|string control|unsupported (?:Solo|string control|rig component in string control)|one semantic target|mixed control bindings|animated (?:Solo|semantic control|target geometry)|unsupported animated target property|unsupported control fill|misplaced semantic control)/.test(raw)) {
    return `字符串/Solo 控件未通过 AOT 检查：${raw}。请核对根字符串路径和 Solo 子项名称，或继续使用 MoonBit 播放器。`;
  }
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
