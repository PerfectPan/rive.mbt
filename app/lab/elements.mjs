export const byId = id => document.getElementById(id);

export const format = x => Number.isFinite(x) ? String(Math.round(x * 100) / 100) : String(x);
export const size = bytes => bytes < 1024 ? bytes + " B" : format(bytes / 1024) + " KiB";
