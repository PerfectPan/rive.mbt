import { computeMenuGeometry, isTriggerVisible } from "./picker-geometry.mjs";
import {
  EMPTY_LABEL,
  TYPEAHEAD_TIMEOUT,
  findSelectedIndex,
  firstEnabledIndex,
  initialActiveIndex,
  lastEnabledIndex,
  matchTypeahead,
  modelSignature,
  readSelectModel,
  stepEnabledIndex,
} from "./picker-state.mjs";

const controllers = new WeakMap();
let nextPickerNumber = 0;

function existingId(doc, id) {
  return Boolean(id && doc.getElementById?.(id));
}

function generatedId(doc) {
  let id;
  do {
    nextPickerNumber += 1;
    id = `rv-picker-${nextPickerNumber}`;
  } while (existingId(doc, id));
  return id;
}

function prepareTrigger(doc, id) {
  const trigger = doc.createElement("button");
  trigger.type = "button";
  trigger.id = id;
  trigger.className = "rv-picker rv-picker-trigger";
  trigger.setAttribute("role", "combobox");
  trigger.setAttribute("aria-haspopup", "listbox");
  trigger.setAttribute("aria-expanded", "false");
  trigger.setAttribute("aria-controls", `${id}Menu`);
  const value = doc.createElement("span");
  value.className = "rv-picker-value";
  const caret = doc.createElement("span");
  caret.className = "rv-picker-caret";
  caret.setAttribute("aria-hidden", "true");
  trigger.append(value, caret);
  return { trigger, value };
}

function moveLabelFor(label, to, previous = null) {
  if (to) {
    label.htmlFor = to;
    label.setAttribute?.("for", to);
    return;
  }
  if (previous) {
    label.htmlFor = previous;
    label.setAttribute?.("for", previous);
  } else {
    label.removeAttribute?.("for");
    label.htmlFor = "";
  }
}

function createController(doc, select, trigger, valueSpan, savedLabels) {
  const win = doc.defaultView ||
    (typeof globalThis !== "undefined" ? globalThis.window : null) ||
    null;
  let model = readSelectModel(select);
  let signature = modelSignature(model);
  let openState = false;
  let menu = null;
  let menuSignature = null;
  let optionNodes = [];
  let activeIndex = -1;
  let typeaheadText = "";
  let typeaheadAt = 0;
  let rafId = 0;
  let keyActivated = false;
  let destroyed = false;
  let openListeners = [];
  let observer = null;
  const menuId = `${trigger.id}Menu`;

  function selectedIndex() {
    return findSelectedIndex(model.options, model.value);
  }

  function updateTrigger() {
    const index = selectedIndex();
    const selected = index >= 0 ? model.options[index] : null;
    const text = selected?.label || EMPTY_LABEL;
    valueSpan.textContent = text;
    trigger.title = text;
    trigger.disabled = Boolean(model.disabled);
    if (model.disabled) trigger.setAttribute("aria-disabled", "true");
    else trigger.removeAttribute("aria-disabled");
    trigger.hidden = Boolean(model.hidden);
    if (model.hidden) trigger.setAttribute("hidden", "");
    else trigger.removeAttribute("hidden");
    trigger.classList.toggle("is-disabled", Boolean(model.disabled));
  }

  function ensureMenu() {
    if (menu) return menu;
    menu = doc.createElement("div");
    menu.className = "rv-picker-menu";
    menu.id = menuId;
    menu.setAttribute("role", "listbox");
    menu.setAttribute("aria-labelledby", trigger.id);
    menu.tabIndex = -1;
    menu.addEventListener("mousedown", (event) => {
      if (event.target?.closest?.(".rv-picker-option")) event.preventDefault();
    });
    menu.addEventListener("click", (event) => {
      const node = event.target?.closest?.(".rv-picker-option");
      if (!node || !menu.contains(node)) return;
      const index = Number(node.dataset?.index);
      if (Number.isInteger(index)) commit(index);
    });
    return menu;
  }

  function renderOptions() {
    const list = ensureMenu();
    list.replaceChildren();
    optionNodes = [];
    const selected = selectedIndex();
    let currentGroup = null;
    let container = list;
    for (let i = 0; i < model.options.length; i++) {
      const option = model.options[i];
      if (option.group !== currentGroup) {
        currentGroup = option.group;
        if (option.group) {
          container = doc.createElement("div");
          container.className = "rv-picker-group";
          container.setAttribute("role", "group");
          container.setAttribute("aria-label", option.group);
          const heading = doc.createElement("div");
          heading.className = "rv-picker-group-label";
          heading.setAttribute("aria-hidden", "true");
          heading.textContent = option.group;
          container.append(heading);
          list.append(container);
        } else {
          container = list;
        }
      }
      const node = doc.createElement("div");
      node.className = "rv-picker-option";
      node.id = `${trigger.id}Opt-${i}`;
      node.setAttribute("role", "option");
      node.dataset.index = String(i);
      node.setAttribute("aria-selected", String(i === selected));
      if (option.disabled) {
        node.setAttribute("aria-disabled", "true");
        node.classList.add("is-disabled");
      }
      node.textContent = option.label;
      container.append(node);
      optionNodes[i] = node;
    }
    menuSignature = signature;
  }

  function updateSelection() {
    const selected = selectedIndex();
    for (let i = 0; i < optionNodes.length; i++) {
      optionNodes[i]?.setAttribute("aria-selected", String(i === selected));
    }
  }

  function scrollActiveIntoView() {
    const node = optionNodes[activeIndex];
    if (!node || !menu) return;
    const menuRect = menu.getBoundingClientRect?.();
    const nodeRect = node.getBoundingClientRect?.();
    if (menuRect?.height > 0 && nodeRect) {
      const top = nodeRect.top - menuRect.top;
      const bottom = nodeRect.bottom - menuRect.top;
      if (top < 4) menu.scrollTop -= 4 - top;
      else if (bottom > menuRect.height - 4) {
        menu.scrollTop += bottom - (menuRect.height - 4);
      }
      return;
    }
    const top = Number(node.offsetTop) || 0;
    const height = Number(node.offsetHeight) || 0;
    const viewport = Number(menu.clientHeight) || 0;
    if (top < menu.scrollTop) menu.scrollTop = top;
    else if (top + height > menu.scrollTop + viewport) {
      menu.scrollTop = top + height - viewport;
    }
  }

  function setActive(index, { scroll = true } = {}) {
    let next = index;
    if (
      next < 0 ||
      next >= model.options.length ||
      model.options[next].disabled
    ) {
      next = -1;
    }
    activeIndex = next;
    for (let i = 0; i < optionNodes.length; i++) {
      optionNodes[i]?.classList.toggle("is-active", i === activeIndex);
    }
    if (activeIndex >= 0) {
      trigger.setAttribute("aria-activedescendant", optionNodes[activeIndex].id);
    } else {
      trigger.removeAttribute("aria-activedescendant");
    }
    if (scroll && activeIndex >= 0) scrollActiveIntoView();
  }

  function viewport() {
    const visual = win?.visualViewport;
    if (visual) {
      return {
        left: Number(visual.offsetLeft) || 0,
        top: Number(visual.offsetTop) || 0,
        width: Number(visual.width) || 0,
        height: Number(visual.height) || 0,
      };
    }
    return {
      left: 0,
      top: 0,
      width: Number(win?.innerWidth) ||
        Number(doc.documentElement?.clientWidth) || 0,
      height: Number(win?.innerHeight) ||
        Number(doc.documentElement?.clientHeight) || 0,
    };
  }

  function positionMenu() {
    if (!openState || !menu) return false;
    if (!trigger.isConnected || trigger.hidden || trigger.disabled) {
      close();
      return false;
    }
    const rect = trigger.getBoundingClientRect();
    const view = viewport();
    if (!isTriggerVisible(rect, view)) {
      close();
      return false;
    }
    const geometry = computeMenuGeometry({ trigger: rect, viewport: view });
    // Why: the menu can be shorter than its available space. CSS offsets
    // an upward menu by its actual height from the edge nearest the trigger.
    const anchor = geometry.placement === "above" ? geometry.top + geometry.maxHeight : geometry.top;
    menu.style.left = `${Math.round(geometry.left)}px`;
    menu.style.top = `${Math.round(anchor)}px`;
    menu.style.width = `${Math.round(geometry.width)}px`;
    menu.style.maxHeight = `${Math.max(0, Math.floor(geometry.maxHeight))}px`;
    menu.dataset.placement = geometry.placement;
    return true;
  }

  function schedulePosition() {
    if (!openState || rafId) return;
    const request = win?.requestAnimationFrame || globalThis.requestAnimationFrame;
    if (typeof request !== "function") {
      positionMenu();
      return;
    }
    rafId = request(() => {
      rafId = 0;
      positionMenu();
    });
  }

  function focusTrigger() {
    if (!trigger.isConnected || trigger.disabled || trigger.hidden) return;
    trigger.focus({ preventScroll: true });
  }

  function close(restoreFocus = false) {
    if (!openState) {
      if (restoreFocus) focusTrigger();
      return;
    }
    openState = false;
    removeOpenListeners();
    menu?.parentNode?.removeChild(menu);
    trigger.setAttribute("aria-expanded", "false");
    trigger.removeAttribute("aria-activedescendant");
    trigger.classList.remove("is-open");
    activeIndex = -1;
    typeaheadText = "";
    typeaheadAt = 0;
    keyActivated = false;
    if (restoreFocus) focusTrigger();
  }

  function openWith({ preferLast = false, edge = null } = {}) {
    if (destroyed || openState || model.disabled || model.hidden) return;
    if (!trigger.isConnected) return;
    syncFromSource();
    if (model.disabled || model.hidden) return;
    openState = true;
    ensureMenu();
    if (menuSignature !== signature) renderOptions();
    else updateSelection();
    (doc.body || doc.documentElement)?.appendChild(menu);
    trigger.setAttribute("aria-expanded", "true");
    trigger.classList.add("is-open");
    typeaheadText = "";
    typeaheadAt = 0;
    let target;
    if (edge === "first") target = firstEnabledIndex(model.options);
    else if (edge === "last") target = lastEnabledIndex(model.options);
    else target = initialActiveIndex(model.options, selectedIndex(), preferLast);
    setActive(target, { scroll: false });
    if (!positionMenu()) return;
    scrollActiveIntoView();
    addOpenListeners();
    focusTrigger();
  }

  function removeOpenListeners() {
    for (const [target, type, listener, options] of openListeners) {
      target.removeEventListener(type, listener, options);
    }
    openListeners = [];
    observer?.disconnect();
    observer = null;
    if (rafId) {
      const cancel = win?.cancelAnimationFrame || globalThis.cancelAnimationFrame;
      cancel?.(rafId);
      rafId = 0;
    }
  }

  function addOpenListeners() {
    const onPointerDown = (event) => {
      const target = event.target;
      if (menu?.contains?.(target) || trigger.contains?.(target)) return;
      close();
    };
    doc.addEventListener("pointerdown", onPointerDown, true);
    openListeners.push([doc, "pointerdown", onPointerDown, true]);

    const onViewportChange = (event) => {
      if (
        event?.type === "scroll" &&
        menu &&
        (event.target === menu || menu.contains?.(event.target))
      ) {
        return;
      }
      schedulePosition();
    };
    win?.addEventListener("resize", onViewportChange);
    openListeners.push([win, "resize", onViewportChange, undefined]);
    win?.addEventListener("scroll", onViewportChange, true);
    openListeners.push([win, "scroll", onViewportChange, true]);
    doc.addEventListener("scroll", onViewportChange, true);
    openListeners.push([doc, "scroll", onViewportChange, true]);
    if (win?.visualViewport?.addEventListener) {
      win.visualViewport.addEventListener("resize", onViewportChange);
      openListeners.push([win.visualViewport, "resize", onViewportChange, undefined]);
      win.visualViewport.addEventListener("scroll", onViewportChange);
      openListeners.push([win.visualViewport, "scroll", onViewportChange, undefined]);
    }

    const Observer = win?.MutationObserver || globalThis.MutationObserver;
    if (typeof Observer === "function" && doc.documentElement) {
      observer = new Observer(() => {
        if (!openState) return;
        if (
          !trigger.isConnected ||
          trigger.hidden ||
          trigger.disabled ||
          select.isConnected === false
        ) {
          close();
        }
      });
      observer.observe(doc.documentElement, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ["hidden", "disabled"],
      });
    }
  }

  function applyTypeahead(event) {
    const now = Date.now();
    if (now - typeaheadAt > TYPEAHEAD_TIMEOUT) typeaheadText = "";
    typeaheadAt = now;
    typeaheadText += event.key;
    const index = matchTypeahead(model.options, typeaheadText, activeIndex);
    if (index >= 0) setActive(index, { scroll: true });
  }

  function commit(index) {
    const option = model.options[index];
    if (!option || option.disabled) return;
    select.value = option.value;
    model = { ...model, value: String(select.value ?? "") };
    signature = modelSignature(model);
    updateTrigger();
    close(true);
    const EventCtor = win?.Event || globalThis.Event;
    select.dispatchEvent(new EventCtor("change", { bubbles: true }));
  }

  function syncFromSource() {
    if (destroyed) return false;
    const next = readSelectModel(select);
    const nextSignature = modelSignature(next);
    if (nextSignature === signature) return false;
    const previousActive = activeIndex >= 0 ? model.options[activeIndex] : null;
    const previousSelectedIndex = selectedIndex();
    model = next;
    signature = nextSignature;
    updateTrigger();
    if (!openState) return true;
    if (model.disabled || model.hidden || !trigger.isConnected) {
      close();
      return true;
    }
    const selected = selectedIndex();
    const selectedOption = selected >= 0 ? model.options[selected] : null;
    const activeStillValid = !previousActive ||
      model.options.some((option) =>
        option.value === previousActive.value && !option.disabled
      );
    if (
      previousSelectedIndex >= 0 &&
      (!selectedOption || selectedOption.disabled || !activeStillValid)
    ) {
      close();
      return true;
    }
    renderOptions();
    let nextActive = previousActive
      ? model.options.findIndex((option) =>
        option.value === previousActive.value && !option.disabled
      )
      : -1;
    if (nextActive < 0) nextActive = initialActiveIndex(model.options, selected);
    if (nextActive < 0) {
      close();
      return true;
    }
    setActive(nextActive, { scroll: false });
    positionMenu();
    return true;
  }

  function setValue(next) {
    if (destroyed) return;
    select.value = next === undefined || next === null ? "" : String(next);
    model = { ...model, value: String(select.value ?? "") };
    signature = modelSignature(model);
    updateTrigger();
    if (!openState) return;
    updateSelection();
    const selected = selectedIndex();
    if (selected >= 0 && !model.options[selected].disabled) {
      setActive(selected, { scroll: true });
    } else if (activeIndex < 0) {
      setActive(initialActiveIndex(model.options, selected), { scroll: true });
    }
  }

  function setDisabled(next) {
    if (destroyed) return;
    select.disabled = Boolean(next);
    model = { ...model, disabled: Boolean(select.disabled) };
    signature = modelSignature(model);
    updateTrigger();
    if (select.disabled) close();
  }

  function onTriggerClick(event) {
    if (destroyed || model.disabled || model.hidden) return;
    if (keyActivated && (event.detail === 0 || event.detail === undefined)) {
      event.preventDefault();
      return;
    }
    if (openState) close();
    else openWith();
  }

  function onTriggerKeyDown(event) {
    if (destroyed || event.isComposing || event.keyCode === 229) return;
    if (event.altKey || event.ctrlKey || event.metaKey) return;
    const key = event.key;
    if (key === "Tab") {
      if (openState) close();
      return;
    }
    if (!openState) {
      if (key === "Enter" || key === " " || key === "Spacebar") {
        event.preventDefault();
        event.stopPropagation();
        keyActivated = true;
        openWith();
        return;
      }
      if (key === "ArrowDown") {
        event.preventDefault();
        event.stopPropagation();
        openWith({ preferLast: false });
        return;
      }
      if (key === "ArrowUp") {
        event.preventDefault();
        event.stopPropagation();
        openWith({ preferLast: true });
        return;
      }
      if (key === "Home" || key === "End") {
        event.preventDefault();
        event.stopPropagation();
        openWith({ edge: key === "Home" ? "first" : "last" });
        return;
      }
      if (isPrintableKey(event)) {
        event.preventDefault();
        event.stopPropagation();
        openWith();
        applyTypeahead(event);
      }
      return;
    }
    if (key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      close(true);
      return;
    }
    if (key === "ArrowDown") {
      event.preventDefault();
      event.stopPropagation();
      setActive(stepEnabledIndex(model.options, activeIndex, 1));
      return;
    }
    if (key === "ArrowUp") {
      event.preventDefault();
      event.stopPropagation();
      setActive(stepEnabledIndex(model.options, activeIndex, -1));
      return;
    }
    if (key === "Home") {
      event.preventDefault();
      event.stopPropagation();
      setActive(firstEnabledIndex(model.options));
      return;
    }
    if (key === "End") {
      event.preventDefault();
      event.stopPropagation();
      setActive(lastEnabledIndex(model.options));
      return;
    }
    if (key === "Enter") {
      event.preventDefault();
      event.stopPropagation();
      keyActivated = true;
      if (activeIndex >= 0) commit(activeIndex);
      else close(true);
      return;
    }
    if (key === " " || key === "Spacebar") {
      event.preventDefault();
      event.stopPropagation();
      if (typeaheadText && Date.now() - typeaheadAt <= TYPEAHEAD_TIMEOUT) {
        applyTypeahead(event);
      } else {
        keyActivated = true;
        if (activeIndex >= 0) commit(activeIndex);
        else close(true);
      }
      return;
    }
    if (isPrintableKey(event)) {
      event.preventDefault();
      event.stopPropagation();
      applyTypeahead(event);
    }
  }

  function onTriggerKeyUp(event) {
    if (
      keyActivated &&
      (event.key === "Enter" || event.key === " " || event.key === "Spacebar")
    ) {
      event.preventDefault();
      keyActivated = false;
    }
  }

  function onFocusOut(event) {
    if (!openState) return;
    if (event.relatedTarget === trigger) return;
    if (event.relatedTarget && menu?.contains?.(event.relatedTarget)) return;
    close();
  }

  function destroy() {
    if (destroyed) return;
    if (openState) close();
    destroyed = true;
    trigger.removeEventListener("click", onTriggerClick);
    trigger.removeEventListener("keydown", onTriggerKeyDown);
    trigger.removeEventListener("keyup", onTriggerKeyUp);
    trigger.removeEventListener("focusout", onFocusOut);
    menu?.parentNode?.removeChild(menu);
    menu = null;
    optionNodes = [];
    trigger.parentNode?.removeChild(trigger);
    select.classList.remove("rv-picker-source");
    for (const saved of savedLabels) {
      moveLabelFor(saved.label, saved.forValue);
    }
    controllers.delete(select);
  }

  trigger.addEventListener("click", onTriggerClick);
  trigger.addEventListener("keydown", onTriggerKeyDown);
  trigger.addEventListener("keyup", onTriggerKeyUp);
  trigger.addEventListener("focusout", onFocusOut);
  updateTrigger();

  return {
    element: trigger,
    trigger,
    get menu() { return menu; },
    get value() { return String(select.value ?? ""); },
    set value(next) { setValue(next); },
    get disabled() { return Boolean(select.disabled); },
    set disabled(next) { setDisabled(next); },
    get isOpen() { return openState; },
    open() { openWith(); },
    close() { close(); },
    sync() { return syncFromSource(); },
    destroy,
  };
}

function isPrintableKey(event) {
  if (event.ctrlKey || event.metaKey || event.altKey) return false;
  const key = event.key;
  if (!key || key === " " || key === "Spacebar") return false;
  if (key === "Escape" || key === "Enter" || key === "Tab") return false;
  if (key.startsWith("Arrow") || key === "Home" || key === "End") return false;
  return Array.from(key).length === 1;
}

export function enhanceSelect(select, { id, className = "" } = {}) {
  if (!select) throw new Error("enhanceSelect requires a select element");
  const existing = controllers.get(select);
  if (existing) return existing;
  const doc = select.ownerDocument;
  if (!doc || !select.parentNode) {
    throw new Error("enhanceSelect requires an attached select element");
  }
  if (String(select.parentNode.tagName || "").toUpperCase() === "LABEL") {
    throw new Error("enhanceSelect requires a label that does not wrap the select");
  }
  const baseId = id ? String(id) : (select.id || generatedId(doc));
  if (!select.id) select.id = baseId;
  const triggerId = `${baseId}Picker`;
  const { trigger, value } = prepareTrigger(doc, triggerId);
  if (className) trigger.classList.add(className);

  const labels = [];
  for (const label of doc.querySelectorAll("label")) {
    const htmlFor = label.htmlFor ?? label.getAttribute?.("for");
    if (htmlFor === select.id) labels.push(label);
  }
  const savedLabels = labels.map((label) => ({
    label,
    forValue: label.htmlFor ?? label.getAttribute?.("for") ?? "",
  }));
  for (const label of labels) moveLabelFor(label, triggerId);
  if (labels.length === 0) {
    const ariaLabel = select.getAttribute?.("aria-label");
    const labelledBy = select.getAttribute?.("aria-labelledby");
    if (ariaLabel) trigger.setAttribute("aria-label", ariaLabel);
    else if (labelledBy) trigger.setAttribute("aria-labelledby", labelledBy);
  }

  select.parentNode.insertBefore(trigger, select.nextSibling);
  select.classList.add("rv-picker-source");
  const controller = createController(doc, select, trigger, value, savedLabels);
  controllers.set(select, controller);
  return controller;
}

export function syncPicker(select) {
  return controllers.get(select)?.sync() ?? false;
}
