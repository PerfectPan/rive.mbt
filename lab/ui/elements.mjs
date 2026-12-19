export const byId = id => document.getElementById(id);

export function tag(name, text, className) {
  const node = document.createElement(name);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

export function button(label, action, className) {
  const node = tag("button", label, className);
  node.type = "button";
  node.onclick = action;
  return node;
}

export const format = x => Number.isFinite(x) ? String(Math.round(x * 100) / 100) : String(x);
export const size = bytes => bytes < 1024 ? bytes + " B" : format(bytes / 1024) + " KiB";
