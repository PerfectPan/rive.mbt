import zh from "./i18n/zh.json" with { type: "json" };
import en from "./i18n/en.json" with { type: "json" };

export const copy = { zh, en };

function tableFor(lang) {
  const table = copy[lang];
  if (!table) throw new Error(`Unknown language: ${lang}`);
  return table;
}

export function renderCopy(html, lang) {
  const table = tableFor(lang);
  return String(html).replace(/\{\{copy:([A-Za-z0-9_.-]+)\}\}/g, (match, key) => {
    if (!Object.prototype.hasOwnProperty.call(table, key)) {
      throw new Error(`Unknown copy key: ${key} (${lang})`);
    }
    return table[key];
  });
}

function readKey(table, key, lang) {
  if (!Object.prototype.hasOwnProperty.call(table, key)) {
    throw new Error(`Unknown copy key: ${key} (${lang})`);
  }
  return table[key];
}

export function applyLanguage(root, lang) {
  const table = tableFor(lang);
  if (!root || typeof root.querySelectorAll !== "function") return;
  for (const element of root.querySelectorAll("[data-copy]")) {
    const key = element.getAttribute("data-copy");
    if (!key) continue;
    element.textContent = readKey(table, key, lang);
  }
  for (const element of root.querySelectorAll("*")) {
    for (const attribute of Array.from(element.attributes)) {
      if (!attribute.name.startsWith("data-copy-")) continue;
      const target = attribute.name.slice("data-copy-".length);
      const key = attribute.value;
      if (!target || !key) continue;
      element.setAttribute(target, readKey(table, key, lang));
    }
  }
  if (typeof document !== "undefined") {
    const html = root.nodeType === 9
      ? root.documentElement
      : root.tagName === "HTML"
      ? root
      : root.closest?.("html");
    if (html) {
      html.setAttribute("lang", lang === "en" ? "en" : "zh-CN");
      html.setAttribute("data-lang", lang);
    }
    document.title = readKey(table, "page.title", lang);
    const description = document.querySelector('meta[name="description"]');
    if (description) description.setAttribute("content", readKey(table, "page.desc", lang));
  }
}
