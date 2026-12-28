export const TYPEAHEAD_TIMEOUT = 500;
export const EMPTY_LABEL = "未选择";

export function normalizePickerOptions(options) {
  if (!Array.isArray(options)) return [];
  const out = [];
  for (const raw of options) {
    if (!raw) continue;
    const value = raw.value === undefined || raw.value === null
      ? ""
      : String(raw.value);
    const label = raw.label === undefined || raw.label === null
      ? value
      : String(raw.label);
    const group = raw.group === undefined || raw.group === null
      ? ""
      : String(raw.group);
    out.push({
      value,
      label,
      group,
      disabled: Boolean(raw.disabled),
    });
  }
  return out;
}

export function findSelectedIndex(options, value) {
  const target = value === undefined || value === null ? "" : String(value);
  return options.findIndex((option) => option.value === target);
}

export function firstEnabledIndex(options) {
  return options.findIndex((option) => !option.disabled);
}

export function lastEnabledIndex(options) {
  for (let i = options.length - 1; i >= 0; i--) {
    if (!options[i].disabled) return i;
  }
  return -1;
}

export function initialActiveIndex(options, selectedIndex = -1, preferLast = false) {
  if (
    selectedIndex >= 0 &&
    selectedIndex < options.length &&
    !options[selectedIndex].disabled
  ) {
    return selectedIndex;
  }
  return preferLast ? lastEnabledIndex(options) : firstEnabledIndex(options);
}

export function stepEnabledIndex(options, current, delta) {
  if (!Array.isArray(options) || options.length === 0) return -1;
  const direction = delta < 0 ? -1 : 1;
  if (
    current < 0 ||
    current >= options.length ||
    options[current].disabled
  ) {
    return direction > 0 ? firstEnabledIndex(options) : lastEnabledIndex(options);
  }
  let index = current + direction;
  while (index >= 0 && index < options.length) {
    if (!options[index].disabled) return index;
    index += direction;
  }
  return current;
}

export function matchTypeahead(options, buffer, currentIndex = -1) {
  if (!Array.isArray(options) || options.length === 0) return currentIndex;
  const query = String(buffer ?? "");
  if (!query) return currentIndex;
  const lower = query.toLowerCase();
  const chars = Array.from(lower);
  const repeated = chars.length > 1 && chars.every((char) => char === chars[0]);
  const needle = repeated ? chars[0] : lower;
  const start = repeated ? Math.max(0, currentIndex + 1) : 0;
  for (let offset = 0; offset < options.length; offset++) {
    const index = (start + offset) % options.length;
    const option = options[index];
    if (option.disabled) continue;
    if (option.label.toLowerCase().startsWith(needle)) return index;
  }
  return currentIndex;
}

export function readSelectOptions(select) {
  const out = [];
  const pushOption = (option, group = "") => {
    if (!option) return;
    const tagName = String(option.tagName || "").toUpperCase();
    if (tagName && tagName !== "OPTION") return;
    const label = option.label ?? option.textContent ?? option.text ?? "";
    const value = option.value ??
      option.getAttribute?.("value") ??
      label;
    const disabled = Boolean(option.disabled) ||
      Boolean(option.hasAttribute?.("disabled"));
    out.push({
      value: String(value ?? ""),
      label: String(label ?? ""),
      group: String(group ?? ""),
      disabled,
    });
  };
  const children = select?.children ? Array.from(select.children) : [];
  for (const child of children) {
    const tagName = String(child?.tagName || "").toUpperCase();
    if (tagName === "OPTGROUP") {
      const group = String(
        child.label ?? child.getAttribute?.("label") ?? "",
      );
      const options = child.children ? Array.from(child.children) : [];
      for (const option of options) pushOption(option, group);
    } else {
      pushOption(child, "");
    }
  }
  if (out.length === 0 && select?.options) {
    for (const option of Array.from(select.options)) pushOption(option, "");
  }
  return out;
}

export function readSelectModel(select) {
  return {
    options: readSelectOptions(select),
    value: select?.value === undefined || select?.value === null
      ? ""
      : String(select.value),
    disabled: Boolean(select?.disabled),
    hidden: Boolean(select?.hidden),
  };
}

export function modelSignature(model) {
  return JSON.stringify([
    model.options.map((option) => [
      option.value,
      option.label,
      option.group,
      option.disabled,
    ]),
    model.value,
    model.disabled,
    model.hidden,
  ]);
}
