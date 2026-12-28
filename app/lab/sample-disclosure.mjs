// The "more samples" disclosure is a plain button + list so the header row
// stays compact and the toggle behavior can be tested without a browser DOM.
export function toggleClassicList(list, button) {
  if (!list || !button) return false;
  const open = Boolean(list.hidden);
  list.hidden = !open;
  button.setAttribute("aria-expanded", String(open));
  return open;
}
