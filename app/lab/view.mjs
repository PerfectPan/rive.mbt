// Why: the first subscription runs on Rabbita's scheduler, after synchronous scene setup.
export function bindView(mount) {
  let observe, pending;
  mount(fn => {
    observe = fn;
    if (pending) { fn(...pending); pending = undefined; }
  });
  return (...state) => {
    if (observe) observe(...state);
    else pending = state;
  };
}
