export function connectSiteHome(link, location, confirmLeave) {
  // A saved replay can be opened anywhere, without the rest of the site.
  if (!/^https?:$/.test(location.protocol) || !/\/lab\/[^/]*$/.test(location.pathname)) {
    link.target = "_blank";
    link.title = "在新标签页打开 rive.mbt 在线首页";
    link.setAttribute("aria-label", link.title);
    return;
  }
  link.href = "../";
  link.onclick = event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    if (!confirmLeave()) event.preventDefault();
  };
}
