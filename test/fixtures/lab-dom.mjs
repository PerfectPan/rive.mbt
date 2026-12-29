import { parseHTML } from "linkedom";

export const flush = () => new Promise(resolve => setTimeout(resolve, 0));

export function labDOM(t, body) {
  const { document } = parseHTML(`<!doctype html><html><body>${body}</body></html>`);
  const globals = {
    document,
    HTMLElement: document.defaultView.HTMLElement,
    SVGElement: document.defaultView.SVGElement,
    MouseEvent: document.defaultView.Event,
    window: {
      document,
      location: { href: "file:///lab/index.html" },
      queueMicrotask,
      requestAnimationFrame: callback => queueMicrotask(() => callback(0)),
    },
  };
  for (const [name, value] of Object.entries(globals)) {
    const before = Object.getOwnPropertyDescriptor(globalThis, name);
    globalThis[name] = value;
    t.after(() => {
      if (before) Object.defineProperty(globalThis, name, before);
      else delete globalThis[name];
    });
  }
  return document;
}
