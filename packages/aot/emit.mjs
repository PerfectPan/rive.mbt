import { matrix } from "./canvas.mjs";

const literal = JSON.stringify;

function constantPool() {
  const ids = new Map();
  return {
    constant(data) {
      const key = literal(data);
      if (!ids.has(key)) ids.set(key, "k" + ids.size);
      return ids.get(key);
    },
    lines() {
      return Array.from(ids, ([data, name]) => `const ${name}=${data};`);
    },
  };
}

function emitClip({ tracks, name, ...clock }, constant, mixing, shared = false) {
  const body = [];
  for (const { keys, slot, property } of tracks) {
    const color = property === 37 || property === 38;
    const target = `${shared ? "target" : "pose"}[${slot}]`;
    if (property === 997) {
      body.push(`${target}=${literal(keys[0][1])};`);
      continue;
    }
    if (property === 296) {
      const value = keys.length > 1
        ? `sample(${constant(keys.flatMap(([at, v]) => [at, v, 0]))},frame)`
        : literal(keys[0][1]);
      body.push(`${target}=${value};`);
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
  return `const c${clock.id}={...${literal(clock)},${fold}${slots}sample(frame,seconds,weight${shared ? ",target" : ""}){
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
  return state.edges.map(({ to, ms, conditions, exit }) => {
    const consume = conditions.filter(c => c.kind === 68).map(c => `used[${c.input}]=true;`).join("");
    const ready = exit === undefined ? "" : `&&elapsed>=${exit}`;
    return `if (id!==${to}${ready}${conditions.map(c => "&&" + emitCondition(c)).join("")}) {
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

function emitTimeline(index, { clip, speed }, machine, callbacks, constant) {
  const source = clip === undefined ? "null" : `c${clip}`;
  if (callbacks?.length) {
    const callbackData = constant(callbacks);
    return `const time${index}=clock(), run${index}=(dt,contributions,events)=>{
    advanceTimeline(advance,time${index},dt,${source},${speed},${callbackData},events);
    return apply(${source},time${index},1,${speed},true,${machine});
  };`;
  }
  return `const time${index}=clock(), run${index}=dt=>{
    advance(time${index},dt,${source},${speed});
    return apply(${source},time${index},1,${speed},true,${machine});
  };`;
}

function emitReversible({ animation, second, sources, driver, input, forward, back }, index, clips) {
  const byId = new Map(clips.map(clip => [clip.id, clip]));
  if (second !== undefined) {
    const firstClip = byId.get(animation), secondClip = byId.get(second);
    const snapshot = [], seen = new Set();
    for (const clip of [firstClip, secondClip]) {
      for (const track of clip.tracks) {
        if (seen.has(track.slot)) continue;
        seen.add(track.slot);
        snapshot.push(track.slot);
      }
    }
    const edge = value =>
      `{value:${literal(value.value)},ms:${literal(value.ms)},curve:${literal(value.curve ?? null)}}`;
    return `const run${index}=reversible(pose,inputs,{anim:c${firstClip.id},second:c${secondClip.id},vm:flag,forward:${edge(forward)},back:${edge(back)},snapshot:${literal(snapshot)},layer:${index}});`;
  }
  const anim = byId.get(animation);
  const blend = sources.map(source => ({ clip: byId.get(source.clip), at: source.at }));
  const reset = [], seen = new Set();
  for (const [sourceIndex, source] of blend.entries()) {
    for (const track of source.clip.tracks) {
      if (seen.has(track.slot)) continue;
      seen.add(track.slot);
      reset.push([track.slot, sourceIndex === 0 ? track.keys[0][1] : null]);
    }
  }
  const snapshot = [], snapSeen = new Set();
  for (const clip of [anim, ...blend.map(source => source.clip)]) {
    for (const track of clip.tracks) {
      if (snapSeen.has(track.slot)) continue;
      snapSeen.add(track.slot);
      snapshot.push(track.slot);
    }
  }
  const blendCode = blend.map(source => `[c${source.clip.id},${literal(source.at)}]`).join(",");
  return `const run${index}=reversible(pose,inputs,{anim:c${anim.id},blend:[${blendCode}],driver:${driver},input:${input},forward:{op:${forward.op},ms:${literal(forward.ms)}},back:{op:${back.op},ms:${literal(back.ms)},curve:${literal(back.curve)}},reset:${literal(reset)},snapshot:${literal(snapshot)},layer:${index}});`;
}

function emitLayer({ states, entry, any, reversible }, index, callbacks, constant, clips = []) {
  if (reversible) return emitReversible(reversible, index, clips);
  const first = states[entry].edges;
  const target = states[first[0]?.to];
  if (first.length === 1 && !first[0].ms && !first[0].conditions.length &&
    !target.edges.length && !states[any]?.edges.length && !target.enters.length) {
    if (target.kind === 76) return emitBlend(target, index);
    return emitTimeline(index, target, true, callbacks?.get(target.clip), constant);
  }
  const table = states.map(s =>
    `[${s.clip === undefined ? "null" : "c" + s.clip},${s.speed}${s.enters.length ? "," + literal(s.enters) : ""}]`);
  const cases = states.map((state, i) => state.edges.length && i !== any
    ? `case ${i}: ${emitEdges(state)} break;` : "");
  return `const run${index}=layer(pose,[${table}],${entry},(id,used,elapsed)=>{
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

const transformFields = [13, 14, 15, 16, 17];

function localValues(nodes, id) {
  const node = nodes[id];
  if (node.kind === 40 || node.kind === 41) {
    let x = 0, y = 0;
    if (node.kind === 41) {
      x = value(node, 90, 0);
      y = value(node, 91, 0);
    } else {
      const parent = nodes[node.parent];
      if (parent && (parent.kind === 40 || parent.kind === 41)) {
        x = value(parent, 89, 0);
      }
    }
    return [x, y, value(node, 15, 0), value(node, 16, 1), value(node, 17, 1)];
  }
  return transformFields.map(k => value(node, k, k >= 16 ? 1 : 0));
}

function localTransform(nodes, ids, constant, dynamic, hits) {
  let transform;
  for (const id of ids) {
    const local = localValues(nodes, id);
    let m;
    if (local.every(Number.isFinite)) {
      const [lx, ly, angle, sx, sy] = local;
      if (!lx && !ly && !angle && sx === 1 && sy === 1) continue;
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
  return transform;
}

function withOffset(transform, offset, constant) {
  if (!offset || (!offset[0] && !offset[1])) return transform;
  const card = constant([1, 0, 0, 1, offset[0], offset[1]]);
  return transform ? `compose(${card},${transform})` : card;
}

function rigBonesSetup(nodes, rig, constant, dynamic) {
  if (!rig || !rig.dynamicBones.length) return { lines: [], expr: "0" };
  const lines = [], names = [];
  for (const id of rig.dynamicBones) {
    const matrix = localTransform(nodes, chainIds(nodes, id), constant, dynamic) ??
      constant([1, 0, 0, 1, 0, 0]);
    const name = `bw${id}`;
    lines.push(`const ${name}=${matrix};`);
    names.push(name);
  }
  lines.push(`const rb=[${names.join(",")}];`);
  return { lines, expr: "rb" };
}

function rigShape(render, dynamic, hits, nodes, drawId, rigDraw, constant, bones) {
  if (!rigDraw.paths.some(path => !path.contour)) {
    return constant(rigDraw.paths.map(path => path.contour));
  }
  let invName;
  if (rigDraw.paths.some(path => path.invShape === "dynamic")) {
    const world = localTransform(nodes, chainIds(nodes, drawId), constant, dynamic, hits) ??
      constant([1, 0, 0, 1, 0, 0]);
    invName = `inv${drawId}`;
    render.push(`const ${invName}=invert(${world});`);
  }
  const exprs = rigDraw.paths.map(path => {
    if (path.contour) return constant(path.contour);
    const inv = path.invShape === "dynamic" ? invName
      : path.invShape ? constant(path.invShape) : "0";
    return `skinned(${constant(path.spec)},${bones},${inv})`;
  });
  const shape = `sh${drawId}`;
  render.push(`const ${shape}=[${exprs.join(",")}];`);
  return shape;
}

function project(nodes, draw, info, constant, dynamic, hits) {
  const chain = chainIds(nodes, draw.id);
  const alpha = alphaExpr(nodes, [...chain, 0]);
  const { a, b, c, d, x, y } = draw.transform;
  if (!chain.some(i => nodeHasTransformSlot(nodes, i))) {
    return { alpha, transform: constant([a, b, c, d, x, y]) };
  }
  const root = nodes[0].props;
  const offset = [(root[11] ?? 0) * info.width, (root[12] ?? 0) * info.height];
  return {
    alpha,
    transform: withOffset(localTransform(nodes, chain, constant, dynamic, hits), offset, constant) ??
      constant([a, b, c, d, x, y]),
  };
}

function brush(nodes, paint, source) {
  const node = nodes[source];
  if (node.kind === 18) return value(node, 37, paint.stops[0].argb);
  const stops = node.children.map(id => nodes[id])
    .map(n => [Math.max(0, Math.min(1, n.props[39] ?? 0)), value(n, 38, 0xffffffff)])
    .sort(([a], [b]) => a - b);
  return `(ctx,opacity)=>gradient(ctx,opacity,${literal(paint.axis)},${paint.radial},[${stops.flat()}])`;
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

function emitPaints(lines, nodes, d, shape, transform, alpha, constant, contours) {
  for (const [i, p] of d.paints.entries()) {
    const paint = nodes[d.paintIds[i]];
    const { source, trim } = paint;
    const path = trim ? `trim(${shape},${value(nodes[trim], 115, 0)})` : p.paths ? contours(p.paths) : shape;
    const args = ["ctx", transform, path, `${alpha}*${p.opacity}`, brush(nodes, p, source)];
    const cap = ["butt", "round", "square"][p.cap];
    const join = ["miter", "round", "bevel"][p.join];
    const dynamic = p.width && paint.kind === 24 && paint.slots.has(47);
    const stroke = dynamic ? `[w,${literal(cap)},${literal(join)}]` : p.width
      ? constant([p.width, cap, join]) : null;
    if (stroke !== null || p.evenodd || modes[p.blend]) args.push(stroke ?? 0);
    if (p.evenodd || modes[p.blend]) args.push(p.evenodd ? '"evenodd"' : 0);
    if (modes[p.blend]) args.push(literal(modes[p.blend]));
    lines.push(dynamic
      ? `{const w=pose[${paint.slots.get(47)}];if(w>0)paint(${args});}`
      : `paint(${args});`);
  }
}

function ensureHit(d, shape, targets, declared) {
  if (declared.has(d.id)) return;
  declared.add(d.id);
  targets.push(`const h${d.id}=flatten(${shape});`);
}

function emitPointer(d, actions, shape, transform, targets, pointer, declared) {
  const id = d.id;
  ensureHit(d, shape, targets, declared);
  const writes = actions.map(({ input, action, event, value: amount }) => {
    const slot = action === "string" ? "control.value" : action === 487 ? "choice.value" : `inputs[${input}]`;
    const next = action === "string" ? literal(amount)
      : action === 117 && amount === 2 ? `1-${slot}` : amount;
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

function emitPointerActions(d, actions, shape, transform, targets, pointer, declared, contours) {
  const id = d.id;
  let over;
  if (d.soloPaths && d.soloSlot !== undefined) {
    const tests = d.soloPaths.map((entry, index) => {
      const key = `${d.id}_${index}`;
      const hit = `h${key}`;
      if (!declared.has(key)) {
        declared.add(key);
        targets.push(`const ${hit}=flatten(${contours(entry.paths)});`);
      }
      return `pose[${d.soloSlot}]===${entry.value}&&hit(${hit},${transform},x,y,${d.paints[0].evenodd},${literal(bounds(entry.paths))})`;
    });
    over = `event!==1&&(${tests.join("||")})`;
  } else {
    ensureHit(d, shape, targets, declared);
    over = `event!==1&&hit(h${id},${transform},x,y,${d.paints[0].evenodd},${literal(bounds(d.paths))})`;
  }
  const writes = actions.map(({ input, event, value: amount }) => {
    const slot = `inputs[${input}]`;
    const next = amount === 2 ? `1-${slot}` : amount;
    let when;
    if (event === 0) when = "enter";
    else if (event === 1) when = "exit";
    else if (event === 2) when = "now&&event===2&&button===0";
    else if (event === 3) when = "now&&event===3&&button===0";
    else if (event === 4) when = "now&&event===4";
    else return "";
    return `if(${when}){${slot}=${next};fired=true;}`;
  }).filter(Boolean);
  pointer.unshift(`{
    const over=${over};
    const now=over?1:0, was=hover[${id}]||0;
    const enter=now===1&&was===0, exit=now===0&&was===1;
    hover[${id}]=now;
    ${writes.join("\n")}
  }`);
}

function emitButtonPointer(d, listeners, shape, transform, targets, pointer, declared) {
  const id = d.id;
  ensureHit(d, shape, targets, declared);
  const handlers = listeners.map(({ event, button, actions }) => {
    const condition = event === 2
      ? `event===2&&over&&button===${button}`
      : event === 3
        ? `event===3&&over&&button===${button}`
        : `event===3&&over&&button===${button}&&bphase[${id}]===2&&clickPressed`;
    const lines = actions.map(action => {
      if (action.kind === 117) {
        const slot = `inputs[${action.input}]`;
        const next = action.value === 2 ? `1-${slot}` : action.value;
        return `${slot}=${next};fired=true;`;
      }
      return `if(events.length<256)events.push(${literal(action.name)});fired=true;`;
    }).join("");
    return `if(${condition}){${lines}}`;
  }).join("\n");
  pointer.unshift(`{
    const over=hit(h${id},${transform},x,y,${d.paints[0].evenodd},${literal(bounds(d.paths))});
    if(event===2||event===3){
      const bp=bphase[${id}]||0;
      if(bp===2)bphase[${id}]=0;
      if(over){
        if(event===2){
          if(bp!==1){bphase[${id}]=1;bbutton[${id}]=button;}
          bheld[${id}]=(bheld[${id}]||0)|(1<<button);
        }else if(bp===1&&(bbutton[${id}]||0)===button){
          bphase[${id}]=2;
        }
      }else if(bp!==1||(bbutton[${id}]||0)===button){
        bphase[${id}]=0;
      }
    }
    const clickPressed=event===3&&((bheld[${id}]||0)&(1<<button))!==0;
    ${handlers}
    if(event===3)bheld[${id}]=(bheld[${id}]||0)&~(1<<button);
  }`);
}

function emitClickGroup(group, index, members, targets, pointer, declared) {
  const tests = group.shapes.map(({ id, evenodd }) => {
    const member = members.get(id);
    ensureHit({ id }, member.shape, targets, declared);
    return `hit(h${id},${member.transform},x,y,${evenodd ? "true" : "false"},${literal(member.bounds)})`;
  });
  const pushes = group.events.map(name =>
    `if(pending.length<256)pending.push(${literal(name)});`).join("");
  const over = `over${index}`;
  pointer.push(`{
    const ${over}=${tests.join("||")};
    if(event===2 && button===0 && ${over}) capture[${index}]??=1;
    else if(event===3 && button===0) {
      const clicked=${over} && capture[${index}]===1;
      capture[${index}]=undefined;
      if(clicked){fired=true;${pushes}}
    }
  }`);
}

function emitDispatch(hits, pointer, clicks, eventful, buttonState = false, appendEvents = false,
  pointerActions = false) {
  if (!pointer.length) return "undefined";
  const hasClicks = clicks.length > 0;
  const preserve = appendEvents
    ? hasClicks
      ? "if(fired){for(const name of pending){if(events.length>=256)break;events.push(name);}}"
      : ""
    : hasClicks
      ? "if(fired){events.length=0;for(const name of pending){if(events.length>=256)break;events.push(name);}}"
      : "if(fired)events.length=0;";
  if (pointerActions) {
    return `(event,x,y,button)=>{
    let fired=false;
    ${[...hits, ...pointer].join("\n")}
    ${eventful ? preserve : ""}
    return fired;
  }`;
  }
  return `(event,x,y,button)=>{
    if(event===1){held.length=0;${hasClicks ? "capture.length=0;" : ""}${buttonState ? "bphase.length=0;bbutton.length=0;bheld.length=0;" : ""}return false;}
    if(event===4)return false;
    let fired=false;
    ${hasClicks ? "const pending=[];" : ""}
    ${[...hits, ...pointer].join("\n")}
    ${eventful ? preserve : ""}
    return fired;
  }`;
}

function emitScene({ nodes, draws, listeners, clicks = [], info, rig, eventful = false,
  buttonState = false, appendEvents = false, pointerActions = false }, constant) {
  const targets = [], render = [], pointer = [], dynamic = new Set(), hits = new Set();
  const declared = new Set(), members = new Map();
  const memberIds = new Set(clicks.flatMap(group => group.shapes.map(shape => shape.id)));
  const targetIds = new Set([...listeners.map(listener => listener.target), ...memberIds]);
  const contours = paths => constant(paths.map(p => [Number(p.closed), ...p.segments]));
  const bones = rigBonesSetup(nodes, rig, constant, dynamic);
  let maskSignature = null;
  let maskDepth = 0;
  for (const d of draws) {
    const rendered = d.masks.map(clip => ({ paths: contours(clip.paths), evenodd: clip.evenodd }));
    const nextMask = rendered.length
      ? rendered.map(({ paths, evenodd }) => `${paths},${evenodd}`).join("|")
      : null;
    if (maskSignature !== nextMask) {
      while (maskDepth > 0) {
        render.push("});");
        maskDepth--;
      }
      if (nextMask) {
        for (const { paths, evenodd } of rendered) {
          render.push(`masked(ctx,${paths},${evenodd},()=>{`);
          maskDepth++;
        }
      }
      maskSignature = nextMask;
    }
    const actions = listeners.filter(l => l.target === d.id);
    const needsHit = targetIds.has(d.id);
    const { alpha, transform } = project(nodes, d, info, constant, dynamic, needsHit ? hits : undefined);
    const rigDraw = rig?.draws.get(d.id);
    let shape;
    if (d.soloPaths && d.soloSlot !== undefined) {
      const fallback = contours(d.paths);
      let selected = fallback;
      for (let i = d.soloPaths.length - 1; i >= 0; i--) {
        const entry = d.soloPaths[i];
        selected = `pose[${d.soloSlot}]===${entry.value}?${contours(entry.paths)}:${selected}`;
      }
      shape = `sp${d.id}`;
      render.push(`const ${shape}=${selected};`);
    } else if (d.dynamicPaths) {
      const dynamicPaths = new Map(d.dynamicPaths.map(entry => [entry.index, entry]));
      const exprs = d.paths.map((path, index) => {
        const dynamicPath = dynamicPaths.get(index);
        return dynamicPath
          ? `points(pose,${constant(dynamicPath.spec)})`
          : constant([Number(path.closed), ...path.segments]);
      });
      shape = `ps${d.id}`;
      render.push(`const ${shape}=[${exprs.join(",")}];`);
    } else if (rigDraw) {
      shape = rigShape(render, dynamic, needsHit ? hits : undefined, nodes, d.id,
        rigDraw, constant, bones.expr);
    } else {
      shape = contours(d.paths);
    }
    const paintLines = [];
    emitPaints(paintLines, nodes, d, shape, transform, alpha, constant, contours);
    if (d.option !== undefined) {
      render.push(`if(control.choice===${d.option}){${paintLines.join("\n")}}`);
    } else if (d.soloSlot !== undefined && d.soloPaths === undefined) {
      render.push(`if(pose[${d.soloSlot}]===${d.soloValue}){${paintLines.join("\n")}}`);
    } else {
      render.push(...paintLines);
    }
    if (actions.length) {
      const legacy = actions.filter(l => !Array.isArray(l.actions));
      const buttons = actions.filter(l => Array.isArray(l.actions));
      if (legacy.length) {
        if (pointerActions) {
          emitPointerActions(d, legacy, shape, transform, targets, pointer, declared, contours);
        } else {
          emitPointer(d, legacy, shape, transform, targets, pointer, declared);
        }
      }
      if (buttons.length) emitButtonPointer(d, buttons, shape, transform, targets, pointer, declared);
    }
    if (memberIds.has(d.id)) members.set(d.id, { transform, shape, bounds: bounds(d.paths) });
  }
  while (maskDepth > 0) {
    render.push("});");
    maskDepth--;
  }
  clicks.forEach((group, index) =>
    emitClickGroup(group, index, members, targets, pointer, declared));
  const dispatch = emitDispatch(hits, pointer, clicks, eventful, buttonState, appendEvents, pointerActions);
  return { targets, render: [...dynamic, ...bones.lines, ...render].join("\n"), dispatch };
}

function chainIds(nodes, id) {
  const chain = [];
  for (let i = id; i; i = nodes[i].parent) chain.push(i);
  return chain;
}

function alphaExpr(nodes, ids) {
  return ids.map(i => value(nodes[i], 18, 1)).filter(a => a !== 1)
    .map(a => typeof a === "number" ? Math.min(1, Math.max(0, a)) : `clamp(${a})`)
    .join("*") || "1";
}

function nodeHasTransformSlot(nodes, id) {
  const node = nodes[id];
  if (node.kind === 40 || node.kind === 41) {
    const keys = node.kind === 41 ? [15, 16, 17, 90, 91] : [15, 16, 17];
    return keys.some(k => node.slots.has(k));
  }
  return transformFields.some(k => node.slots.has(k));
}

function transformOf(nodes, draw, constant, dynamic, hits, offset) {
  const chain = chainIds(nodes, draw.id);
  const { a, b, c, d, x, y } = draw.transform;
  if (!chain.some(i => nodeHasTransformSlot(nodes, i))) {
    return constant([a, b, c, d, x, y]);
  }
  return withOffset(localTransform(nodes, chain, constant, dynamic, hits), offset, constant) ??
    constant([1, 0, 0, 1, 0, 0]);
}

function nodeTransform(nodes, id, constant, dynamic, offset) {
  return withOffset(localTransform(nodes, chainIds(nodes, id), constant, dynamic),
    offset, constant) ?? constant([1, 0, 0, 1, 0, 0]);
}

function emitNestedBoard(board, boards, constant, isRoot) {
  const nodes = board.nodes;
  const listeners = isRoot ? board.listeners : [];
  const clicks = isRoot ? board.clicks ?? [] : [];
  const dynamic = new Set(), render = [], targets = [], pointer = [], hits = new Set();
  const declared = new Set(), members = new Map();
  const memberIds = new Set(clicks.flatMap(group => group.shapes.map(shape => shape.id)));
  const targetIds = new Set([...listeners.map(listener => listener.target), ...memberIds]);
  const contours = paths => constant(paths.map(p => [Number(p.closed), ...p.segments]));
  const bones = rigBonesSetup(nodes, board.rig, constant, dynamic);
  for (const item of board.items) {
    if (item.kind === "host") {
      const host = item.host;
      const transform = nodeTransform(nodes, host.id, constant, dynamic, board.offset);
      const hostAlpha = alphaExpr(nodes, chainIds(nodes, host.id));
      const alpha = hostAlpha === "1" ? "a" : `a*${hostAlpha}`;
      const hostWorld = isRoot ? transform : `compose(world,${transform})`;
      render.push(`{const x=${alpha};if(x>0){const w=${hostWorld};draw${host.targetCode}(ctx,state.hosts[${host.kid}].child,x,w);}}`);
      continue;
    }
    const d = item.draw;
    const actions = listeners.filter(l => l.target === d.id);
    const needsHit = targetIds.has(d.id);
    const localTransform = transformOf(nodes, d, constant, dynamic,
      needsHit ? hits : undefined, board.offset);
    const transform = isRoot ? localTransform : `compose(world,${localTransform})`;
    const chainAlpha = alphaExpr(nodes, chainIds(nodes, d.id));
    const drawAlpha = chainAlpha === "1" ? "a" : `a*${chainAlpha}`;
    const rigDraw = board.rig?.draws.get(d.id);
    const shape = rigDraw
      ? rigShape(render, dynamic, needsHit ? hits : undefined, nodes, d.id,
        rigDraw, constant, bones.expr)
      : contours(d.paths);
    const lines = [];
    emitPaints(lines, nodes, d, shape, transform, drawAlpha, constant, contours);
    const clip = d.masks[0];
    if (clip) {
      render.push(`masked(ctx,${contours(clip.paths)},${clip.evenodd},()=>{${lines.join("\n")}});`);
    } else {
      render.push(...lines);
    }
    if (actions.length) emitPointer(d, actions, shape, transform, targets, pointer, declared);
    if (memberIds.has(d.id)) {
      members.set(d.id, { transform: isRoot ? localTransform : transform, shape, bounds: bounds(d.paths) });
    }
  }
  clicks.forEach((group, index) =>
    emitClickGroup(group, index, members, targets, pointer, declared));
  const rootAlpha = alphaExpr(nodes, [0]);
  const alphaLine = rootAlpha === "1" ? "const a=outer;" : `const a=outer*${rootAlpha};`;
  return {
    body: [alphaLine, ...dynamic, ...bones.lines, ...render].join("\n"),
    targets, hits, pointer,
  };
}

function emitStringBounds(plan, constant) {
  const { nodes, string, info } = plan;
  const lines = new Set();
  const { transform } = project(nodes, string.draw, info, constant, lines);
  const points = [];
  for (const path of string.draw.paths) {
    for (const segment of path.segments) {
      for (let i = 0; i < segment.length; i += 2) points.push(segment[i], segment[i + 1]);
    }
  }
  const data = constant(points);
  return {
    name: "sb",
    code: `const sb=pose=>{${[...lines].join("")}return box(${transform},${data});};`,
  };
}

function emitControls(plan, constant, bounds) {
  if (plan.scalar) return ",scalarControls(scalar)";
  if (plan.info.boolean) {
    return `,booleanControls(${literal(plan.info.boolean.path)},flag)`;
  }
  if (plan.string) {
    const rows = constant(plan.string.rows);
    return `,stringControls(${rows},pose,control,${literal(plan.string.path)},${bounds})`;
  }
  if (!plan.controls) return "";
  const rows = constant(plan.controls);
  return plan.info.enum ? `,tabs(info.enum,${rows},choice,pose)` : `,inputTaps(${rows},inputs,pose)`;
}

function emitNested(plan, prelude) {
  const { info, clips, layers, nested } = plan;
  const eventful = plan.eventful;
  const clicks = plan.clicks ?? [];
  const boards = nested.boards;
  const { constant, lines } = constantPool();
  const rendered = boards.map(board => emitNestedBoard(
    board, boards, constant, board.code === nested.rootCode,
  ));
  const root = rendered[nested.rootCode];
  const mixing = layers.some(l => l.states.some(s => s.edges.some(e => e.ms)));
  const animations = clips.map(c => emitClip(c, constant, mixing));
  const childAnimations = [];
  for (const board of boards) {
    if (board.code === nested.rootCode) continue;
    for (const c of board.clips) childAnimations.push(emitClip(c, constant, false, true));
  }
  const controls = emitControls(plan, constant);
  const steps = layers.map((l, i) => emitLayer(l, i));
  if (info.clip !== undefined) steps.push(emitTimeline(0, { clip: info.clip, speed: 1 }, false));
  const clear = info.inputs.map((v, i) => v.kind === "trigger" ? `inputs[${i}]=0;` : "");
  const factories = boards.map(board => {
    const hosts = board.hosts.map(host => host.anim
      ? `{child:make${host.targetCode}(),time:nestedClock(),clip:c${host.anim.clipId},speed:${literal(host.anim.speed)},playing:${literal(host.anim.playing)}}`
      : `{child:make${host.targetCode}()}`).join(",");
    return `function make${board.code}(){return {pose:${literal(board.initial)},hosts:[${hosts}]};}`;
  });
  const dispatch = emitDispatch(root.hits, root.pointer, clicks, eventful);
  const constants = lines();
  const draws = rendered.map((result, code) => {
    const board = boards[code];
    let body = result.body;
    if (board.clipRect) {
      const [dx, dy] = board.originShift;
      body = `ctx.save();try{clipRect(ctx,world,${-dx},${-dy},${board.width},${board.height});${result.body}}finally{ctx.restore();}`;
    }
    return `function draw${code}(ctx,state,outer,world){
    if(!(outer>0))return;
    const pose=state.pose;
    ${body}
  }`;
  }).join("\n");
  return `
    ${prelude}
    export const info=describe(${literal(info)});
    ${info.enum ? "Object.freeze(info.enum.values);Object.freeze(info.enum);" : ""}
    ${[...constants, ...root.targets].join("\n")}
    ${draws}
    export function createPlayer(){
      const inputs=info.inputs.map(v=>v.initial), held=[];
      ${clicks.length ? "const capture=[];" : ""}
      ${eventful ? "const events=[];" : ""}
      ${animations.join("\n")}
      ${childAnimations.join("\n")}
      ${factories.join("\n")}
      const rootState=make${nested.rootCode}(), pose=rootState.pose;
      ${info.enum ? `const choice={value:${info.enum.values.indexOf(info.enum.initial)}};` : ""}
      ${steps.join("\n")}
      function stepNested(state,dt){
        for(const h of state.hosts){
          if(h.clip)nested(h.time,dt,h.clip,h.speed,h.playing,h.child.pose);
          stepNested(h.child,dt);
        }
      }
      return player(info,inputs,(dt,contributions)=>{
        const result=[${steps.map((_, i) => `run${i}(dt,contributions${eventful ? ",events" : ""})`)}];
        ${clear.join("\n")}
        stepNested(rootState,dt);
        return result;
      },ctx=>{draw${nested.rootCode}(ctx,rootState,1,0);},${dispatch}${controls}${eventful ? ",undefined,events" : ""});
    }`;
}

export const helpers = {
  motion: "advance, apply, bounce, clamp, clock, color, layer, loop, mix, nested, nestedClock, sample",
  curve: "ease",
  canvas: "clipRect, compose, gradient, masked, matrix, paint, trim",
  rig: "invert, skinned",
  pointer: "box, flatten, hit",
  player: "describe, player, stringControls, tabs, inputTaps",
  points: "points",
  callbacks: "advanceTimeline",
  reversals: "reversible",
  boolean: "booleanControls",
  scalar: "applyScalar, scalarControls",
  timed: "applyTimedScalar, scalarControls",
};
// Why: offline Lab prebundles fixed groups once, then generate picks only the
// groups the compiler plan needs. Reversals carries motion and curve in its
// single bundle so selecting it never duplicates them as separate groups.
// String-control bounds need box(), so the model group owns that symbol while
// the pointer group keeps only flatten()/hit().
export const preludeParts = {
  core: { canvas: helpers.canvas, player: "describe, player" },
  motion: { motion: helpers.motion },
  curve: { curve: helpers.curve },
  rig: { rig: helpers.rig },
  pointer: { pointer: "flatten, hit" },
  model: { player: "stringControls, tabs, inputTaps", pointer: "box" },
  points: { points: helpers.points },
  callbacks: { callbacks: helpers.callbacks },
  reversals: { motion: helpers.motion, curve: helpers.curve, reversals: helpers.reversals },
  boolean: { boolean: helpers.boolean },
  scalar: { scalar: helpers.scalar },
  timed: { timed: helpers.timed },
};
const imports = Object.entries(helpers)
  .filter(([name]) =>
    name !== "points" && name !== "callbacks" && name !== "reversals" &&
    name !== "boolean" && name !== "scalar" && name !== "timed")
  .map(([name, symbols]) => `import { ${symbols} } from "./${name}.mjs";`).join("\n");
function importsFor(plan) {
  let result = imports;
  if (plan.points) result += `\nimport { ${helpers.points} } from "./points.mjs";`;
  if (plan.callbacks?.size) {
    result += `\nimport { ${helpers.callbacks} } from "./callbacks.mjs";`;
  }
  if (plan.reversals) {
    result += `\nimport { ${helpers.reversals} } from "./reversals.mjs";`;
  }
  if (plan.info.boolean) {
    result += `\nimport { ${helpers.boolean} } from "./boolean.mjs";`;
  }
  if (plan.scalar) {
    result += plan.timedScalar
      ? `\nimport { ${helpers.timed} } from "./timed.mjs";`
      : `\nimport { ${helpers.scalar} } from "./scalar.mjs";`;
  }
  return result;
}

export function emit(plan, prelude) {
  const head = prelude ?? importsFor(plan);
  if (plan.nested) return emitNested(plan, head);
  const { info, clips, layers, initial, callbacks } = plan;
  const scalar = plan.scalar ?? null;
  const eventful = plan.eventful;
  const clicks = plan.clicks ?? [];
  const listeners = plan.listeners ?? [];
  const pointerActions = Boolean(plan.pointerActions);
  const buttonState = listeners.some(listener => Array.isArray(listener.actions));
  const appendEvents = Boolean(plan.appendEvents);
  const { constant, lines } = constantPool();
  const { targets, render, dispatch } = emitScene(
    { ...plan, clicks, eventful, buttonState, appendEvents }, constant);
  const mixing = layers.some(l => l.states.some(s => s.edges.some(e => e.ms)));
  const animations = clips.map(c => emitClip(c, constant, mixing));
  const string = plan.string ?? null;
  const bounds = string ? emitStringBounds(plan, constant) : null;
  const controls = emitControls(plan, constant, bounds?.name);
  const steps = layers.map((l, i) => emitLayer(l, i, callbacks, constant, clips));
  if (info.clip !== undefined) {
    steps.push(emitTimeline(0, { clip: info.clip, speed: 1 }, false,
      callbacks?.get(info.clip), constant));
  }
  const constants = lines();
  const freezeMetadata = ["string", "boolean", "color", "number"]
    .filter(key => info[key]).map(key => `Object.freeze(info.${key});`).join("") +
    (info.layouts ? "for(const box of info.layouts)Object.freeze(box);Object.freeze(info.layouts);" : "");
  const clear = info.inputs.map((v, i) => v.kind === "trigger" ? `inputs[${i}]=0;` : "");
  return `
    ${head}
    export const info=describe(${literal(info)});
    ${info.enum ? "Object.freeze(info.enum.values);Object.freeze(info.enum);" : ""}
    ${freezeMetadata}
    ${[...constants, ...targets].join("\n")}
    export function createPlayer(){
      const pose=${literal(initial)}, inputs=info.inputs.map(v=>v.initial), held=[]${buttonState ? ", bphase=[], bbutton=[], bheld=[]" : ""}${pointerActions ? ", hover=[]" : ""};
      ${clicks.length ? "const capture=[];" : ""}
      ${eventful ? "const events=[];" : ""}
      ${info.enum ? `const choice={value:${info.enum.values.indexOf(info.enum.initial)}};` : ""}
      ${string ? `const control={value:${literal(string.initial)},choice:${string.active}};const names=${literal(string.options.map(option => option.name))};` : ""}${info.boolean ? `const flag={value:${literal(info.boolean.initial)}};` : ""}
      ${scalar ? `const scalar=${literal(scalar)};` : ""}${bounds ? bounds.code : ""}
      ${animations.join("\n")}
      ${steps.join("\n")}
      return player(info,inputs,(dt,contributions)=>{${scalar ? (plan.timedScalar ? "applyTimedScalar(pose,scalar,dt);" : "applyScalar(pose,scalar);") : ""}
        const result=[${steps.map((_, i) => `run${i}(dt,contributions${eventful ? ",events" : ""})`)}];
        ${clear.join("\n")}
        ${string ? "const s=names.indexOf(control.value);if(s>=0)control.choice=s;" : ""}
        return result;
      },ctx=>{${render}},${dispatch}${controls}${eventful ? (appendEvents ? ",undefined,events,true" : ",undefined,events") : ""});
    }`;
}
