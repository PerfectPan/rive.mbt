import { matrix } from "./canvas.mjs";

const literal = JSON.stringify;

function emitClip({ tracks, name, ...clock }, constant, mixing) {
  const body = [];
  for (const { keys, slot, property } of tracks) {
    const color = property === 37 || property === 38;
    const target = `pose[${slot}]`;
    if (property === 997) {
      body.push(`${target}=${literal(keys[0][1])};`);
      continue;
    }
    let sample = literal(keys[0][1]);
    if (keys.length > 1) {
      const curved = keys.some(([, , ease]) => typeof ease !== "number");
      if (!curved) {
        const data = constant(keys.flatMap(([at, v, ease]) => [at, v, Number(ease)]));
        sample = `sample(${data},frame,${color ? "undefined,0,color" : `seconds,${clock.fps}`})`;
      } else {
        const curves = [], lookup = new Map(), flat = [];
        for (const [at, value, ease] of keys) {
          let code = ease;
          if (typeof ease !== "number") {
            const key = literal(ease);
            if (!lookup.has(key)) {
              lookup.set(key, curves.length);
              curves.push(ease);
            }
            code = 2 + lookup.get(key);
          }
          flat.push(at, value, code);
        }
        const data = constant(flat), table = constant(curves);
        sample = color
          ? `sample(${data},frame,undefined,0,color,ease,${table},0)`
          : `sample(${data},frame,seconds,${clock.fps},mix,ease,${table},1)`;
      }
    }
    body.push(`${target}=${color ? "color" : "mix"}(${target},${sample},weight);`);
  }
  const fold = ["", "fold:loop,", "fold:bounce,"][clock.mode];
  const slots = mixing ? `slots:${constant(tracks.map(t => t.slot))},` : "";
  return `const c${clock.id}={...${literal(clock)},${fold}${slots}sample(frame,seconds,weight){
    ${body.join("\n")}
  }};`;
}

function emitCondition({ input, kind, op, value }) {
  if (kind === 482) return `choice.value===${value}`;
  const arg = `inputs[${input}]`;
  if (kind === 68) return `${arg}&&!used[${input}]`;
  if (kind === 71) return op === 0 ? arg : `!${arg}`;
  return `${arg}${["===", "!==", "<=", ">=", "<", ">"][op]}${value}`;
}

function emitEdges(state) {
  return state.edges.map(({ to, ms, conditions }) => {
    const consume = conditions.filter(c => c.kind === 68).map(c => `used[${c.input}]=true;`).join("");
    return `if (id!==${to}${conditions.map(c => "&&" + emitCondition(c)).join("")}) {
      ${consume}return [${to},${ms}];
    }`;
  }).join("\n");
}

function emitBlend({ driver, sources }, index) {
  const lines = [`const v=inputs[${driver}];let best=-1,selected;`];
  for (let i = 1; i < sources.length; i++) {
    const a = sources[i - 1].at, b = sources[i].at;
    lines.push(`const t${i}=clamp((v-(${a}))/${b - a});`);
  }
  for (const [i, { clip, at }] of sources.entries()) {
    const weight = sources.length === 1 ? "1" : i === 0 ? "1-t1"
      : i === sources.length - 1 ? `t${i}` : `v<${at}?t${i}:1-t${i + 1}`;
    lines.push(`{
      const weight=${weight}, s=apply(c${clip},time,weight,1,false);
      contributions.push({layer:${index},clip:${clip},weight,frame:s[1]});
      if(weight>best){best=weight;selected=s;}
    }`);
  }
  return `const run${index}=((time)=>(dt,contributions)=>{
    advance(time,dt);
    ${lines.join("\n")}
    return selected;
  })(clock());`;
}

function emitTimeline(index, { clip, speed }, machine) {
  const source = clip === undefined ? "null" : `c${clip}`;
  return `const time${index}=clock(), run${index}=dt=>{
    advance(time${index},dt,${source},${speed});
    return apply(${source},time${index},1,${speed},true,${machine});
  };`;
}

function emitLayer({ states, entry, any }, index) {
  const first = states[entry].edges;
  const target = states[first[0]?.to];
  if (first.length === 1 && !first[0].ms && !first[0].conditions.length &&
    !target.edges.length && !states[any]?.edges.length) {
    if (target.kind === 76) return emitBlend(target, index);
    return emitTimeline(index, target, true);
  }
  const table = states.map(s => `[${s.clip === undefined ? "null" : "c" + s.clip},${s.speed}]`);
  const cases = states.map((state, i) => state.edges.length && i !== any
    ? `case ${i}: ${emitEdges(state)} break;` : "");
  return `const run${index}=layer(pose,[${table}],${entry},(id,used)=>{
    ${any >= 0 ? emitEdges(states[any]) : ""}
    switch(id){${cases.join("\n")}}
  });`;
}

const modes = {
  12: "lighter", 14: "screen", 15: "overlay", 16: "darken", 17: "lighten",
  18: "color-dodge", 19: "color-burn", 20: "hard-light", 21: "soft-light",
  22: "difference", 23: "exclusion", 24: "multiply", 25: "hue", 26: "saturation",
  27: "color", 28: "luminosity",
};

function value(node, field, fallback) {
  return node.slots.has(field) ? `pose[${node.slots.get(field)}]` : node.props[field] ?? fallback;
}

function project(nodes, draw, info, constant, dynamic, hits) {
  const chain = [];
  for (let i = draw.id; i; i = nodes[i].parent) chain.push(i);
  const alpha = [...chain, 0].map(i => value(nodes[i], 18, 1)).filter(a => a !== 1)
    .map(a => typeof a === "number" ? Math.min(1, Math.max(0, a)) : `clamp(${a})`).join("*") || "1";
  const { a, b, c, d, x, y } = draw.transform;
  const fields = [13, 14, 15, 16, 17];
  if (!chain.some(i => fields.some(k => nodes[i].slots.has(k)))) {
    return { alpha, transform: constant([a, b, c, d, x, y]) };
  }
  const root = nodes[0].props;
  let transform;
  for (const id of chain) {
    const local = fields.map(k => value(nodes[id], k, k >= 16 ? 1 : 0));
    let m;
    if (local.every(Number.isFinite)) {
      const [x, y, angle, sx, sy] = local;
      if (!x && !y && !angle && sx === 1 && sy === 1) continue;
      m = constant(matrix(...local));
    } else {
      // Why: every descendant uses the same parent transform in a draw.
      m = "m" + id;
      const expr = `const ${m}=matrix(${local});`;
      dynamic.add(expr);
      hits?.add(expr);
    }
    transform = transform ? `compose(${m},${transform})` : m;
  }
  if (root[11] || root[12]) {
    const offset = constant([1, 0, 0, 1, (root[11] ?? 0) * info.width, (root[12] ?? 0) * info.height]);
    transform = `compose(${offset},${transform})`;
  }
  return { alpha, transform };
}

function brush(nodes, paint, source) {
  const node = nodes[source];
  if (node.kind === 18) return value(node, 37, paint.stops[0].argb);
  const stops = node.children.map(id => nodes[id])
    .map(n => [Math.max(0, Math.min(1, n.props[39] ?? 0)), value(n, 38, 0xffffffff)])
    .sort(([a], [b]) => a - b);
  return `ctx=>gradient(ctx,${literal(paint.axis)},${paint.radial},[${stops.flat()}])`;
}

// Why: the boundary tolerance for a hit cannot extend a shape past its
// exact local bounds. Cubic extrema need not lie on a flattened vertex.
function bounds(paths) {
  const box = [Infinity, Infinity, -Infinity, -Infinity];
  for (const axis of [0, 1]) {
    function include(x) {
      box[axis] = Math.min(box[axis], x);
      box[axis + 2] = Math.max(box[axis + 2], x);
    }
    for (const { segments } of paths) {
      let start = segments[0][axis];
      for (const segment of segments) {
        const end = segment[segment.length - 2 + axis];
        include(end);
        if (segment.length === 6) {
          const u = segment[axis], v = segment[axis + 2];
          const a = -start + 3 * u - 3 * v + end, b = start - 2 * u + v, c = u - start;
          const d = Math.sqrt(b * b - a * c);
          const roots = Math.abs(a) < 1e-9 ? (Math.abs(b) > 1e-9 ? [-c / (2 * b)] : [])
            : [(-b + d) / a, (-b - d) / a];
          for (const t of roots) {
            if (t > 0 && t < 1) {
              const r = 1 - t;
              include(r * r * r * start + 3 * r * r * t * u + 3 * r * t * t * v + t * t * t * end);
            }
          }
        }
        start = end;
      }
    }
  }
  return box;
}

function emitScene({ nodes, draws, listeners, info }, constant) {
  const targets = [], render = [], pointer = [], dynamic = new Set(), hits = new Set();
  const contours = paths => constant(paths.map(p => [Number(p.closed), ...p.segments]));
  let mask;
  for (const d of draws) {
    const clip = d.masks[0];
    const nextMask = clip && `${contours(clip.paths)},${clip.evenodd}`;
    if (mask !== nextMask) {
      if (mask) render.push("});");
      if (nextMask) render.push(`masked(ctx,${nextMask},()=>{`);
      mask = nextMask;
    }
    const actions = listeners.filter(l => l.target === d.id);
    const { alpha, transform } = project(nodes, d, info, constant, dynamic, actions.length ? hits : undefined);
    const shape = contours(d.paths);
    for (const [i, p] of d.paints.entries()) {
      const { source, trim } = nodes[d.paintIds[i]];
      const path = trim ? `trim(${shape},${value(nodes[trim], 115, 0)})` : p.paths ? contours(p.paths) : shape;
      const stroke = p.width ? [p.width, ["butt", "round", "square"][p.cap],
        ["miter", "round", "bevel"][p.join]] : 0;
      const args = ["ctx", transform, path, `${alpha}*${p.opacity}`, brush(nodes, p, source)];
      if (stroke || p.evenodd || modes[p.blend]) args.push(stroke ? constant(stroke) : 0);
      if (p.evenodd || modes[p.blend]) args.push(p.evenodd ? '"evenodd"' : 0);
      if (modes[p.blend]) args.push(literal(modes[p.blend]));
      render.push(`paint(${args});`);
    }
    if (!actions.length) continue;
    const id = d.id;
    targets.push(`const h${id}=flatten(${shape});`);
    const writes = actions.map(({ input, action, event, value }) => {
      const slot = action === 487 ? "choice.value" : `inputs[${input}]`;
      const next = action === 117 && value === 2 ? `1-${slot}` : value;
      const when = event === 6 ? "clicked" : `event===${event}`;
      return `if(over && button===0 && ${when}){${slot}=${next};fired=true;}`;
    });
    pointer.unshift(`{
      const over=hit(h${id},${transform},x,y,${d.paints[0].evenodd},${literal(bounds(d.paths))});
      const clicked=event===3 && held[${id}]===button;
      if(event===2 && over) held[${id}]??=button;
      else if(held[${id}]===button) held[${id}]=undefined;
      ${writes.join("\n")}
    }`);
  }
  if (mask) render.push("});");
  const dispatch = pointer.length ? `(event,x,y,button)=>{
    if(event===1){held.length=0;return false;}
    if(event===4)return false;
    let fired=false;
    ${[...hits, ...pointer].join("\n")}
    return fired;
  }` : "undefined";
  return { targets, render: [...dynamic, ...render].join("\n"), dispatch };
}

export const helpers = {
  motion: "advance, apply, bounce, clamp, clock, color, layer, loop, mix, sample",
  curve: "ease",
  canvas: "compose, gradient, masked, matrix, paint, trim",
  pointer: "flatten, hit",
  player: "describe, player, tabs",
};
const imports = Object.entries(helpers).map(([name, symbols]) =>
  `import { ${symbols} } from "./${name}.mjs";`).join("\n");

export function emit(plan, prelude = imports) {
  const { info, clips, layers, initial } = plan;
  const ids = new Map();
  function constant(data) {
    const key = literal(data);
    if (!ids.has(key)) ids.set(key, "k" + ids.size);
    return ids.get(key);
  }
  const { targets, render, dispatch } = emitScene(plan, constant);
  const mixing = layers.some(l => l.states.some(s => s.edges.some(e => e.ms)));
  const animations = clips.map(c => emitClip(c, constant, mixing));
  const controls = plan.tabs ? `,tabs(info.enum,${constant(plan.tabs)},choice,pose)` : "";
  const constants = Array.from(ids, ([data, name]) => `const ${name}=${data};`);
  const steps = layers.map((l, i) => emitLayer(l, i));
  if (info.clip !== undefined) {
    steps.push(emitTimeline(0, { clip: info.clip, speed: 1 }, false));
  }
  const clear = info.inputs.map((v, i) => v.kind === "trigger" ? `inputs[${i}]=0;` : "");
  return `
    ${prelude}
    export const info=describe(${literal(info)});
    ${plan.tabs ? "Object.freeze(info.enum.values);Object.freeze(info.enum);" : ""}
    ${[...constants, ...targets].join("\n")}
    export function createPlayer(){
      const pose=${literal(initial)}, inputs=info.inputs.map(v=>v.initial), held=[];
      ${plan.tabs ? `const choice={value:${info.enum.values.indexOf(info.enum.initial)}};` : ""}
      ${animations.join("\n")}
      ${steps.join("\n")}
      return player(info,inputs,(dt,contributions)=>{
        const result=[${steps.map((_, i) => `run${i}(dt,contributions)`)}];
        ${clear.join("\n")}
        return result;
      },ctx=>{${render}},${dispatch}${controls});
    }`;
}
