export const byId = id => document.getElementById(id);

export function showDialog(dialog) {
  dialog.showModal();
  // Why: focusing a sticky close button can leave a reopened dialog mid-page.
  dialog.scrollTop = 0;
}

export const format = x => Number.isFinite(x) ? String(Math.round(x * 100) / 100) : String(x);
export const size = bytes => bytes < 1024 ? bytes + " B" : format(bytes / 1024) + " KiB";
