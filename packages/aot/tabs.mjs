// Why: tab comparisons and tap listeners span several records. Validate
// each expression at its use site so a misplaced binding cannot change the
// apparent target of the next transition or action.
export function controlMachine(records, check, inputs, stringMode = false, booleanMode = false) {
  const body = [], listeners = [];
  let i = 0;
  function take(kind) {
    const item = records[i++];
    check(item?.kind === kind, `expected record ${kind} in control machine`);
    return item.props;
  }
  while (i < records.length) {
    const { kind } = records[i];
    if (kind === 654) {
      check(!booleanMode, "unsupported boolean machine listener");
      const target = take(654)[224];
      check(take(658)[965] === 6 && take(669)[965] === 16, "controls require click and semantic tap");
      take(670);
      if (inputs) {
        const action = records[i]?.kind;
        check(action === 115 || action === 118, "expected trigger or number input on tap");
        const props = take(action);
        const input = props[227];
        check(inputs[input]?.kind === (action === 115 ? "trigger" : "number"), "invalid tap input");
        listeners.push({ target, action, event: 6, input, value: action === 115 ? 1 : props[229] ?? 0 });
        continue;
      }
      if (stringMode) {
        const value = take(471)[635];
        check(typeof value === "string" && value.length > 0 && value.length <= 4096,
          "invalid string listener value");
        const bind = take(447);
        check(bind[586] === 635 && bind[587] === 1,
          "string listener must write its bound property");
        take(487);
        listeners.push({ target, action: "string", event: 6, value });
        continue;
      }
      const value = take(474)[637] ?? 0;
      check(take(447)[587] === 1, "enum tab listener must write its bound property");
      take(487);
      listeners.push({ target, action: 487, event: 6, value });
      continue;
    }
    check(!listeners.length, "misplaced tap listener");
    if (inputs) {
      check(![114, 168, 169].includes(kind), "unsupported mixed tap and event listeners");
      body.push(records[i++]);
    } else if (stringMode) {
      check([57, 61, 62, 63, 64, 65].includes(kind), `unsupported string machine record ${kind}`);
      body.push(records[i++]);
    } else if (booleanMode) {
      if (kind === 482) {
        check(body.at(-1)?.kind === 65, "boolean comparison requires a transition");
        const op = take(482)[650] ?? 0;
        check(op === 0 || op === 1, "unsupported boolean comparison");
        const bindable = take(472);
        check(bindable[634] === undefined || typeof bindable[634] === "boolean",
          "invalid boolean comparison value");
        const bind = take(447);
        check(bind[586] === 634 && (bind[587] === undefined || bind[587] === 0),
          "boolean comparison must read its bound property");
        take(479);
        const literal = take(481);
        check(literal[647] === undefined || typeof literal[647] === "boolean",
          "invalid boolean comparison value");
        const wanted = literal[647] === true;
        body.push({ kind: 482, props: { value: op === 0 ? wanted : !wanted } });
      } else {
        check([57, 61, 62, 63, 64, 65].includes(kind),
          `unsupported boolean machine record ${kind}`);
        body.push(records[i++]);
      }
    } else if (kind === 482) {
      check(body.at(-1)?.kind === 65, "enum comparison requires a transition");
      take(482);
      take(474);
      check(!take(447)[587], "enum comparison must read its bound property");
      take(479);
      body.push({ kind: 482, props: take(485) });
    } else {
      check([57, 61, 62, 63, 64, 65].includes(kind), `unsupported enum machine record ${kind}`);
      body.push(records[i++]);
    }
  }
  return { body, listeners };
}

function semanticRow(n, nodes, check) {
  const { key, role, label, x, y, width, height } = n;
  const node = nodes[Number(key)];
  const owner = node?.parent;
  check(node?.kind === 668 && role === node.props[982] && width > 0 && height > 0,
    "incomplete tab geometry");
  for (let at = owner; ; at = nodes[at].parent) {
    check(!nodes[at].slots.size, "animated tab geometry is unsupported");
    if (!at) break;
  }
  const { value, hint, heading_level: headingLevel } = n;
  check(typeof value === "string" && typeof hint === "string" &&
    Number.isInteger(headingLevel) && headingLevel >= 0, "invalid tab semantic text");
  return { key, parentKey: n.parent_key || null, role, label, x, y, width, height,
    stateFlags: n.state_flags, traitFlags: n.trait_flags, actions: n.actions, value, hint, headingLevel };
}

export function inputTapPlan(taps, nodes, machine, clips, check) {
  const writes = new Map(machine.listeners.map(l => [l.target, l]));
  check(writes.size === taps.length && writes.size === machine.listeners.length,
    "input taps require one listener per control");
  // Why: a standalone selection slot takes a Boolean directly. Blending
  // selected states would instead need the player's discrete mixing rule.
  const selectors = new Set();
  for (const clip of clips) {
    for (const track of clip.tracks) {
      if (track.property === 997) {
        check(track.keys.length === 1 && track.keys[0][0] === 0, "unsupported tap selection keys");
        selectors.add(clip.id);
      }
    }
  }
  for (const { states } of machine.layers) {
    if (states.some(s => selectors.has(s.clip) || s.sources.some(source => selectors.has(source.clip)))) {
      check(states.every(s => !s.sources.length && s.edges.every(edge => !edge.ms)),
        "unsupported blended tap selection");
    }
  }
  return taps.map(n => {
    const row = semanticRow(n, nodes, check);
    const node = nodes[Number(n.key)];
    const write = writes.get(node.parent);
    check(write && nodes[node.parent].kind === 3 && !row.parentKey && row.role === 12 &&
      row.actions.length === 1 && row.actions[0] === "tap", "invalid input tap target");
    return { ...row, slot: node.slots.get(997), input: write.input, amount: write.value };
  });
}

// Each option must have one distinct listener, transition and resulting
// selected tab. Labels, enum names, state order and component order can differ.
export function tabPlan(schema, nodes, machine, clips, check) {
  const { values, initial } = schema;
  const { layers, listeners } = machine;
  const writes = new Map(listeners.map(l => [l.target, l.value]));
  const selectors = layers.filter(l => l.states[l.any]?.edges.length);
  check(selectors.length === 1 && listeners.length === values.length && writes.size === values.length &&
    new Set(writes.values()).size === values.length, "incomplete or duplicate enum tab selection");
  const [selector] = selectors;
  const choices = new Map();
  for (const layer of layers) {
    const selecting = layer === selector;
    for (const [i, state] of layer.states.entries()) {
      if (i !== (selecting ? layer.any : layer.entry)) {
        check(!state.edges.length, "unsupported secondary enum transition");
        continue;
      }
      if (!selecting) {
        check(state.edges.length === 1 && !state.edges[0].conditions.length && !state.edges[0].ms,
          "auxiliary layer must play one independent animation");
        continue;
      }
      for (const { conditions, to, ms } of state.edges) {
        check(!ms && conditions.length === 1 && conditions[0].kind === 482,
          "enum selection must be an immediate equality test");
        const index = conditions[0].value;
        const clip = layer.states[to].clip;
        check(index < values.length && !choices.has(index) && clip !== undefined, "invalid enum transition");
        choices.set(index, clip);
      }
    }
  }
  check(choices.size === values.length && new Set(choices.values()).size === values.length,
    "missing or duplicate option animation");
  for (const layer of layers) {
    if (layer === selector) continue;
    const clip = layer.states[layer.states[layer.entry].edges[0].to].clip;
    check(![...choices.values()].includes(clip), "enum selection animation shared by another layer");
  }

  const semantic = nodes.filter(n => n.kind === 668);
  const group = schema.nodes.find(n => n.role === 13);
  check(semantic.length === schema.nodes.length && semantic.length === values.length + Number(!!group),
    "unsupported semantic hierarchy");
  const rows = schema.nodes.map(n => {
    const row = semanticRow(n, nodes, check);
    const { key, role } = row;
    const node = nodes[Number(key)];
    const owner = node.parent;
    if (role === 13) {
      check(nodes[owner].kind === 409 && !n.parent_key && !n.actions.length && !node.slots.size,
        "unsupported tab group");
      return row;
    }
    const option = writes.get(owner);
    check(role === 12 && n.actions.length === 1 && n.actions[0] === "tap" &&
      n.parent_key === (group?.key ?? "") && option < values.length &&
      n.selected === (values[option] === initial), "tab does not match its listener or initial selection");
    return { ...row, option, slot: node.slots.get(997) };
  });
  const tabs = rows.filter(r => r.role === 12);
  for (const clip of clips) {
    const flags = clip.tracks.filter(t => t.property === 997);
    const choice = [...choices].find(([, id]) => id === clip.id);
    if (!choice) {
      check(!flags.length, "non-selector animation changes tab selection");
      continue;
    }
    const bySlot = new Map(flags.map(t => [t.slot, t.keys]));
    check(flags.length === values.length && bySlot.size === values.length && tabs.every(tab => {
      const keys = bySlot.get(tab.slot);
      return keys?.length === 1 && keys[0][0] === 0 && keys[0][1] === (tab.option === choice[0]);
    }), "tab selection keys must agree with each enum write");
  }
  return rows;
}
