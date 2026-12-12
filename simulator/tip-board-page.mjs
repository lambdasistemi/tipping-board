const { isNat, stepBoard, canonical, equal, REFUSALS, REFUSAL_NAMES, checkCorpus, normalizeEvidence, mergeEvidence, emptyEvidence, emptyBoard, tipOf, feeDue } = Core;
const { STEP_ROWS, STATIC_ROWS, stepProperties, staticProperties, resolvedCells } = Props;
const $ = id => document.getElementById(id);
function h(tag, attrs, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k === 'dataset') for (const [dk, dv] of Object.entries(v)) el.dataset[dk] = dv;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'hidden' || k === 'disabled' || k === 'selected' || k === 'open') { if (v) el.setAttribute(k, ''); }
    else el.setAttribute(k, String(v));
  }
  for (const c of kids.flat()) if (c !== null && c !== undefined && c !== false) el.append(typeof c === 'string' || typeof c === 'number' ? document.createTextNode(String(c)) : c);
  return el;
}
const SVGNS = 'http://www.w3.org/2000/svg';
function s(tag, attrs, ...kids) {
  const el = document.createElementNS(SVGNS, tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'dataset') for (const [dk, dv] of Object.entries(v)) el.setAttribute('data-' + dk, dv);
    else el.setAttribute(k, String(v));
  }
  for (const c of kids.flat()) if (c !== null && c !== undefined && c !== false) el.append(typeof c === 'string' || typeof c === 'number' ? document.createTextNode(String(c)) : c);
  return el;
}
const clear = el => { el.replaceChildren(); return el; };
const put = (el, ...kids) => { el.append(...kids.flat().filter(k => k !== null && k !== undefined && k !== false)); return el; };
const short = text => (Array.from(text).length > 12 ? Array.from(text).slice(0, 6).join('') + '…' : text);
const natural = (text, what, ceiling = Number.MAX_SAFE_INTEGER) => {
  const t = String(text).trim();
  if (!/^\d+$/.test(t)) throw new Error(what + ' must be a natural number written in digits');
  const n = Number(t);
  if (!isNat(n) || String(n) !== t.replace(/^0+(?=\d)/, '')) throw new Error(what + ' cannot be held exactly: the largest number this page keeps exactly is ' + Number.MAX_SAFE_INTEGER);
  if (n > ceiling) throw new Error(what + ' is at most ' + ceiling + ' here');
  return n;
};
const MISSING = 'missing';
const refOf = () => ($('act-ref').value === MISSING ? cur().board.next : natural($('act-ref').value, 'the tip'));
const DEFAULT_SWITCHES = BOARD_LEAN_CORPUS.switches[0];

const REASONS = {
  [REFUSALS.nothingToPost]: 'A post creates at least one tip.',
  [REFUSALS.donationBelowFee]: "The transaction's treasury donation is below the fee for the tip assets it mints. Posting has a price, paid to the treasury for each tip asset; nothing is posted unless every one is paid for.",
  [REFUSALS.noSuchTip]: 'No live tip has that identity.',
  [REFUSALS.holderDidNotAuthorize]: "The tip's holder did not authorize the transaction. Whoever holds the tip asset controls the tip: only the holder edits it, hands it over or burns it.",
};

const LEAN_INDEX = new Map();
for (const c of resolvedCells(BOARD_LEAN_CORPUS)) LEAN_INDEX.set(canonical({ p: c.params, e: c.evidence, b: c.board, m: c.move }), canonical(c.result));
function leanVerdict(rec) {
  const found = LEAN_INDEX.get(canonical({ p: rec.params, e: rec.evidence, b: rec.board, m: rec.move }));
  return found === undefined ? { found: false } : { found: true, agrees: found === canonical(rec.result) };
}

const app = { nodes: [], cursor: 0, story: null, punch: null, playing: false, timer: null, params: { ...DEFAULT_SWITCHES }, base: null };
const node = id => app.nodes[id];
function newTree(evidence, say) {
  app.base = { evidence: normalizeEvidence(evidence) };
  app.nodes = [{ id: 0, parent: null, children: [], last: null, record: null, who: null, say, kind: 'start', branch: null, session: { board: emptyBoard() }, extra: emptyEvidence(), move: null }];
  app.cursor = 0;
}
function addChild(parentId, entry) {
  const n = { id: app.nodes.length, parent: parentId, children: [], last: null, record: null, who: null, say: '', kind: 'move', branch: null, ...entry };
  app.nodes.push(n);
  node(parentId).children.push(n.id);
  node(parentId).last = n.id;
  return n;
}
function pathTo(id) { const out = []; for (let n = id; n !== null; n = node(n).parent) out.unshift(n); return out; }
function forwardPath(id) { const out = [id]; let n = node(id); while (n.children.length) { const next = n.last ?? n.children[0]; out.push(next); n = node(next); } return out; }
function pathFromRoot(id) { const up = pathTo(id); return [...up, ...forwardPath(id).slice(1)]; }
const cur = () => node(app.cursor).session;

function attempt(session, move, extra) {
  const evidence = mergeEvidence(app.base.evidence, normalizeEvidence(extra));
  let result;
  try { result = stepBoard(app.params, evidence, session.board, move); } catch (e) { result = { error: 'invalid input: ' + e.message }; }
  const record = { params: { ...app.params }, evidence, board: session.board, move, result };
  return { record, session: { board: result.ok ?? session.board } };
}
function recompute() {
  for (const n of app.nodes) {
    if (n.parent === null) { n.session = { board: emptyBoard() }; continue; }
    const { record, session } = attempt(node(n.parent).session, n.move, n.extra);
    n.record = record; n.session = session;
  }
}
function moveLabel(m) {
  if (m.kind === 'post') return m.outs.length ? `post ${m.outs.length > 1 ? '×' + m.outs.length : short(m.outs[0].name)}` : 'post nothing';
  if (m.kind === 'edit') return `edit #${m.ref}`;
  if (m.kind === 'handOver') return `hand over #${m.ref}`;
  return `burn #${m.ref}`;
}
function pushMove(move, extra, note, who, typed = false) {
  const { record, session } = attempt(cur(), move, extra);
  const parent = node(app.cursor);
  const existing = parent.children.map(node).find(c => equal(c.move, move) && equal(c.extra, normalizeEvidence(extra)));
  if (existing) { goTo(existing.id); return existing; }
  const n = addChild(app.cursor, { session, record, move, extra: normalizeEvidence(extra), who: who ?? moveLabel(move), say: note, kind: 'move', typed });
  goTo(n.id);
  return n;
}
function goTo(id) { app.cursor = id; let n = node(id); while (n.parent !== null) { node(n.parent).last = n.id; n = node(n.parent); } render(); }

/* ---- the form's evidence: which wallets authorize the transaction ---- */
function evidenceFor(session, move, mode) {
  const ev = emptyEvidence();
  if (move.kind === 'post' || mode === 'none') return ev;
  if (mode === 'typed') { ev.authorizes.push($('act-signkey').value); return ev; }
  const t = tipOf(session.board, move.ref);
  if (t !== null) ev.authorizes.push(t.holder);
  return ev;
}

/* ---- stories become trees ------------------------------------------------- */
function buildStoryTree(sc) {
  app.params = { ...sc.switches };
  newTree(sc.evidence, sc.goal);
  const trunk = [0];
  sc.steps.forEach(step => {
    const { record, session } = attempt(node(trunk.at(-1)).session, step.move, step.evidence);
    const n = addChild(trunk.at(-1), { session, record, move: step.move, extra: normalizeEvidence(step.evidence), who: moveLabel(step.move), say: step.note, kind: 'move', expect: step.expect });
    trunk.push(n.id);
  });
  for (const fork of sc.forks) {
    let from = trunk[fork.at];
    let session = node(from).session;
    fork.steps.forEach(step => {
      const extra = mergeEvidence(normalizeEvidence(fork.evidence), normalizeEvidence(step.evidence));
      const { record, session: next } = attempt(session, step.move, extra);
      const n = addChild(from, { session: next, record, move: step.move, extra, who: moveLabel(step.move), say: step.note, kind: 'move', branch: { id: fork.id, title: fork.title }, expect: step.expect });
      from = n.id; session = next;
    });
  }
  for (const id of trunk) node(id).last = trunk[trunk.indexOf(id) + 1] ?? null;
  const accepted = trunk.filter(id => node(id).record?.result.ok);
  app.punch = accepted.length ? accepted.at(-1) : null;
  return trunk;
}
function syncSwitches() { $('sw-fee').value = String(app.params.fee); }
function playStory(id) {
  const sc = SCENARIOS.find(x => String(x.id) === String(id));
  stopPlay();
  if (!sc) { startFresh(); render(); return null; }
  app.story = sc;
  const trunk = buildStoryTree(sc);
  app.cursor = 0;
  syncSwitches();
  render();
  return { trunk, nodes: app.nodes };
}
function startFresh() {
  app.params = { ...DEFAULT_SWITCHES };
  newTree(emptyEvidence(), 'An empty tip board. Choose a move below, or load an example OOBI tip.');
  app.story = null; app.punch = null;
  syncSwitches();
}

/* ---- rendering ------------------------------------------------------------ */
function treeLayout() {
  const col = {}, row = {};
  let rows = 0, cols = 0;
  const walk = (id, depth, r) => {
    col[id] = depth; cols = Math.max(cols, depth + 1); row[id] = r;
    const kids = node(id).children;
    if (!kids.length) { rows = Math.max(rows, r + 1); return r; }
    const first = kids.slice().sort((a, b) => (b === node(id).last ? 1 : 0) - (a === node(id).last ? 1 : 0)).reverse();
    let next = r;
    first.forEach((k, i) => { const used = walk(k, depth + 1, i === 0 ? r : next + 1); next = Math.max(next, used); });
    return next;
  };
  walk(0, 0, 0);
  rows = Math.max(rows, ...Object.values(row).map(v => v + 1));
  return { col, row, rows, cols };
}
function renderTree() {
  const svg = $('tree');
  const { col, row, rows, cols } = treeLayout();
  const dx = 92, dy = 50, x0 = 44, y0 = 22;
  const W = x0 * 2 + (cols - 1) * dx, H = y0 * 2 + (rows - 1) * dy + 24;
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`); svg.setAttribute('width', W); svg.setAttribute('height', H);
  const X = id => x0 + col[id] * dx, Y = id => y0 + row[id] * dy;
  const onPath = new Set(pathFromRoot(app.cursor));
  const parts = [];
  for (const n of app.nodes) {
    if (n.parent === null) continue;
    const px = X(n.parent), py = Y(n.parent), x = X(n.id), y = Y(n.id);
    const d = py === y ? `M ${px} ${py} L ${x} ${y}` : `M ${px} ${py} L ${px + dx * .45} ${py} L ${px + dx * .45} ${y} L ${x} ${y}`;
    parts.push(s('path', { class: 'edge' + (onPath.has(n.id) && onPath.has(n.parent) ? ' taken' : ''), d }));
  }
  for (const n of app.nodes) {
    const cls = ['node', n.record ? (n.record.result.ok ? 'ok' : 'no') : n.kind, n.id === app.cursor ? 'here' : ''].join(' ');
    const g = s('g', { class: cls, dataset: { node: n.id, branch: n.branch ? n.branch.id : '' }, transform: `translate(${X(n.id)},${Y(n.id)})`, role: 'button', tabindex: 0, onclick: () => goTo(n.id) });
    g.append(s('title', {}, (n.id === app.punch ? '★ the punchline of this story\n' : '') + (n.who ? n.who + '\n' : '') + (n.say || '')));
    g.append(s('circle', { r: 8 }));
    g.append(s('text', { y: 3.5 }, n.id === 0 ? '·' : (n.record.result.ok ? '✓' : '✗')));
    g.append(s('text', { class: 'who', y: 20 }, n.id === 0 ? 'start' : n.who));
    if (n.id !== 0) g.append(s('text', { class: 'verb', y: 31 }, n.record.result.ok ? 'accepted' : n.record.result.error.slice(0, 20)));
    if (n.children.length > 1) g.append(s('text', { class: 'fork', x: 12, y: -8 }, '⋔'));
    if (n.id === app.punch) { g.classList.add('punch'); g.append(s('text', { class: 'star', x: -14, y: -8 }, '★')); }
    parts.push(g);
  }
  clear(svg).append(...parts);
}
function renderPlaybar() {
  const path = pathFromRoot(app.cursor);
  const idx = path.indexOf(app.cursor);
  const here = node(app.cursor);
  $('hist-first').disabled = app.cursor === 0;
  $('hist-prev').disabled = here.parent === null;
  $('hist-next').disabled = !here.children.length;
  $('hist-last').disabled = !here.children.length;
  const scrub = $('scrub'); scrub.max = String(path.length - 1); scrub.value = String(idx);
  $('pos').textContent = idx + ' / ' + (path.length - 1);
  $('btn-play').textContent = app.playing ? '❚❚' : '▶';
}
function renderWhere() {
  const here = node(app.cursor), board = here.session.board;
  const before = here.parent === null ? { tips: [] } : node(here.parent).session.board;
  const tips = board.tips;
  const table = h('table', { class: 'board-table', id: 'board-table' },
    h('tr', {}, ...['id', 'holder wallet', 'asset name', 'content'].map(t => h('th', {}, t))),
    ...tips.map(t => h('tr', { class: equal(before.tips.find(x => x.ref === t.ref), t) ? '' : 'changed', dataset: { ref: t.ref } },
      h('td', { class: 'mono' }, '#' + t.ref), h('td', { class: 'mono' }, t.holder), h('td', { class: 'mono' }, t.name), h('td', { class: 'mono' }, t.content))));
  put(clear($('where')), h('div', { class: 'tiny' }, tips.length ? `${tips.length} tip${tips.length === 1 ? '' : 's'} on the board` : 'the board is empty'),
    tips.length ? h('div', { class: 'scroll-x' }, table) : null);
  $('where').dataset.tips = String(tips.length);
}
function renderNarration() {
  const n = node(app.cursor);
  const out = clear($('narration'));
  if (n.record === null) { out.append(h('div', { class: 'say' }, n.say)); return; }
  const lean = n.typed ? { found: false } : leanVerdict(n.record);
  const ok = n.record.result.ok;
  put(out, h('div', { class: 'say' }, h('span', { class: 'who' }, n.who), ' — ', n.say),
    h('div', { class: 'result ' + (ok ? 'ok' : 'no') }, ok ? 'accepted' : 'refused: ', ok ? null : h('b', {}, n.record.result.error), ok ? null : ' — ' + (REASONS[n.record.result.error] ?? '')),
    h('div', { class: 'tiny' }, lean.found ? (lean.agrees ? "The Lean's own verdict on this exact board, authorization and move agrees." : "The Lean's own verdict on this exact board, authorization and move DISAGREES.") : 'The Lean was not asked about this exact board, authorization and move (the fee was changed, or the move was typed).'));
  if (n.expect) out.append(h('div', { class: 'tiny' }, 'story expects: ' + (n.expect.ok ? 'accepted' : n.expect.refused)));
}
function renderMoney() {
  const n = node(app.cursor), box = clear($('money'));
  box.className = '';
  if (n.record === null) return;
  const m = n.record.move, ok = n.record.result.ok, fee = n.record.params.fee;
  box.classList.add(ok ? 'ok' : 'no');
  if (m.kind === 'post') {
    const due = feeDue(n.record.params, m.outs.length);
    box.textContent = `Treasury donation: ${m.donation} lovelace for ${m.outs.length} tip asset${m.outs.length === 1 ? '' : 's'}; the fee due is ${fee} for each, ${due.toString()} in all. ${ok ? 'The donation covers it: the tips are posted.' : 'The post is refused: nothing is posted and nothing moves.'}`;
  } else if (m.kind === 'burn') {
    box.textContent = ok ? 'Where the value goes: nowhere. The burn returns nothing and needs no donation; the holder keeps the output\'s own value, as with any output.' : 'The burn is refused: nothing moves.';
  } else {
    box.textContent = ok ? 'No donation is involved: an edit or a hand-over is an ordinary wallet transaction by the holder.' : 'The step is refused: nothing moves.';
  }
}
function renderBranches() {
  const here = node(app.cursor), box = clear($('branches'));
  if (!here.children.length) { box.append(h('div', { class: 'tiny' }, 'No continuation recorded here. Type a move below.')); return; }
  for (const id of here.children) {
    const c = node(id);
    box.append(h('button', { type: 'button', class: 'branch' + (id === here.last ? ' on' : ''), dataset: { node: id, fork: c.branch ? c.branch.id : '' }, onclick: () => goTo(id) },
      h('span', { class: 'go' }, id === here.last ? '› next' : '⋔'), h('span', { class: 'who' }, c.who), ' ',
      h('span', { class: 'txt' }, c.branch && id !== here.last ? c.branch.title + ': ' + c.say : c.say), ' ',
      h('span', { class: 'res ' + (c.record.result.ok ? 'ok' : '') }, c.record.result.ok ? '✓' : '✗ ' + c.record.result.error)));
  }
}

/* ---- the move form --------------------------------------------------------- */
function observed() {
  const out = new Map();
  for (const sc of SCENARIOS) for (const st of [...sc.steps, ...sc.forks.flatMap(f => f.steps)]) {
    if (st.move.kind !== 'post') continue;
    for (const o of st.move.outs) out.set(o.name + '|' + o.content, { holder: o.holder, name: o.name, content: o.content });
  }
  return [...out.values()];
}
const OBSERVED = observed();
function showFields() {
  const kind = $('act-kind').value;
  for (const el of document.querySelectorAll('#act-fields [data-for]')) el.hidden = !el.dataset.for.split(' ').includes(kind);
}
function fillFromTip() {
  const kind = $('act-kind').value;
  const t = $('act-ref').value === MISSING ? null : tipOf(cur().board, Number($('act-ref').value));
  if (kind === 'edit' && t) $('act-content').value = t.content;
  if (kind === 'handOver' && t && !$('act-newholder').value) $('act-newholder').value = OBSERVED[0].holder;
}
function renderForm() {
  const refSel = $('act-ref'), load = $('act-load');
  const keepRef = refSel.value;
  clear(refSel).append(...cur().board.tips.map(t => h('option', { value: String(t.ref) }, `#${t.ref} ${t.name} · ${t.holder}`)), h('option', { value: MISSING }, `#${cur().board.next} (no such tip)`));
  const optionValues = [...refSel.options].map(o => o.value);
  refSel.value = keepRef && keepRef !== MISSING && optionValues.includes(keepRef) ? keepRef : optionValues[0];
  if (!load.childNodes.length) {
    load.append(h('option', { value: '' }, '(none)'));
    OBSERVED.forEach((r, i) => load.append(h('option', { value: String(i) }, `${r.name} · ${r.content}`)));
  }
  showFields();
}
function loadObserved() {
  const i = $('act-load').value;
  if (i === '') return;
  const r = OBSERVED[Number(i)];
  $('act-holder').value = r.holder; $('act-name').value = r.name; $('act-content').value = r.content;
  renderWhy();
}
function currentMove() {
  const kind = $('act-kind').value;
  if (kind === 'post') {
    const out = { holder: $('act-holder').value, name: $('act-name').value, content: $('act-content').value };
    return { kind, outs: Array.from({ length: natural($('act-copies').value, 'the number of tips', 1000) }, () => out), donation: natural($('act-donation').value, 'the treasury donation') };
  }
  if (kind === 'edit') return { kind, ref: refOf(), content: $('act-content').value };
  if (kind === 'handOver') return { kind, ref: refOf(), holder: $('act-newholder').value };
  return { kind, ref: refOf(), donation: natural($('act-donation').value || '0', 'the donation') };
}
function renderWhy() {
  const box = clear($('act-why'));
  showFields();
  let move;
  try { move = currentMove(); } catch (e) {
    const reason = 'The move cannot be read: ' + e.message;
    box.append(h('div', { class: 'cmp no' }, reason));
    $('act-submit').disabled = true;
    $('act-submit-note').textContent = reason;
    return;
  }
  $('act-submit').disabled = false;
  $('act-submit-note').textContent = '';
  const extra = evidenceFor(cur(), move, $('act-signer').value);
  const { record } = attempt(cur(), move, extra);
  box.append(h('div', { class: 'cmp ' + (record.result.ok ? 'ok' : 'no'), id: 'act-verdict' }, record.result.ok ? 'This move would be accepted.' : 'This move would be refused: ' + record.result.error + '. ' + (REASONS[record.result.error] ?? '')));
  if (move.kind === 'post') box.append(h('div', { class: 'tiny' }, `fee due: ${feeDue(app.params, move.outs.length).toString()} lovelace for ${move.outs.length} tip asset${move.outs.length === 1 ? '' : 's'}; donated: ${move.donation}`));
}
const formControls = () => [...document.querySelectorAll('#act-form input, #act-form select')].filter(c => c.id !== 'act-ref');
const FORM_INITIAL = new Map();
function resetForm() {
  for (const c of formControls()) c.value = FORM_INITIAL.get(c.id);
  defaultsFor();
}
function defaultsFor() {
  const o = OBSERVED[0];
  if (!$('act-holder').value) { $('act-holder').value = o.holder; $('act-name').value = o.name; $('act-content').value = o.content; }
  if (!$('act-signkey').value) $('act-signkey').value = o.holder;
  if (!$('act-newholder').value) $('act-newholder').value = OBSERVED[OBSERVED.length - 1].holder;
  if (!$('act-donation').value || $('act-kind').value === 'post') $('act-donation').value = String(app.params.fee);
}
function submitPending() {
  let move;
  try { move = currentMove(); } catch (e) { renderWhy(); return; }
  const extra = evidenceFor(cur(), move, $('act-signer').value);
  pushMove(move, extra, `typed move: ${moveLabel(move)}`, null, true);
}

function renderLedger() {
  const path = pathFromRoot(app.cursor).slice(0, pathFromRoot(app.cursor).indexOf(app.cursor) + 1).map(node).filter(n => n.record);
  const counts = Object.fromEntries(STEP_ROWS.map(r => [r.name, { shown: 0, broken: 0 }]));
  let last = {};
  for (const n of path) {
    last = stepProperties(n.record);
    for (const [name, r] of Object.entries(last)) { if (r.relevant) counts[name].shown += 1; if (!r.holds) counts[name].broken += 1; }
  }
  const led = clear($('ledger'));
  for (const row of STEP_ROWS) {
    const c = counts[row.name], lit = last[row.name]?.relevant && last[row.name]?.holds;
    led.append(h('details', { class: 'thm' + (lit ? ' lit' : '') + (c.broken ? ' broken' : '') + (c.shown ? ' seen' : ''), dataset: { id: row.name } },
      h('summary', {}, h('span', { class: 'ttl' }, row.name.replace(/_/g, ' ')), h('span', { class: 'st' }, c.broken ? 'broken' : lit ? 'shown by this step' : c.shown ? 'shown earlier' : 'not shown yet')),
      h('div', { class: 'body' }, h('div', { class: 'lean' }, 'Goals.lean: ' + row.name))));
  }
  $('found').textContent = 'shown in this play: ' + Object.values(counts).filter(c => c.shown).length + ' of ' + STEP_ROWS.length;
  const st = staticProperties(BOARD_LEAN_CORPUS);
  clear($('statics')).append(h('div', {}, 'Facts about the refusal names, checked on the whole Lean corpus: '),
    ...STATIC_ROWS.map(r => h('div', { class: 'static-row', dataset: { id: r.name } }, (st[r.name].holds ? '✓ ' : '✗ ') + r.name.replace(/_/g, ' '))));
}
function renderEvidence() {
  const box = clear($('ev-rows'));
  const ev = node(app.cursor).record?.evidence ?? app.base.evidence;
  box.append(h('div', { class: 'tiny' }, `${ev.authorizes.length} authorizing wallet${ev.authorizes.length === 1 ? '' : 's'}`));
  for (const k of ev.authorizes) box.append(h('div', { class: 'ev-line' }, `the wallet ${k} authorizes the transaction`));
}
function renderSwitchNote() {
  $('sw-note').textContent = (app.story ? `This story set the fee to ${app.story.switches.fee}; change it to replay the play under another fee. ` : '') + 'The fee is one amount fixed when the tip board is deployed and charged for each tip asset a post mints; a donation above it is accepted. Changing the fee replays the current play under the new value.';
}
function render() {
  renderTree(); renderPlaybar(); renderWhere(); renderNarration(); renderMoney(); renderBranches(); renderForm(); renderWhy(); renderLedger(); renderEvidence(); renderSwitchNote();
  const picker = $('story-picker');
  $('story-goal').textContent = app.story ? app.story.goal : '';
  if (picker.value !== (app.story ? String(app.story.id) : 'free')) picker.value = app.story ? String(app.story.id) : 'free';
}

/* ---- play ----------------------------------------------------------------- */
function stopPlay() { app.playing = false; if (app.timer) { clearTimeout(app.timer); app.timer = null; } }
function stepForward() {
  const next = node(app.cursor).last ?? node(app.cursor).children[0];
  if (next === undefined) { stopPlay(); renderPlaybar(); return false; }
  if (!node(next).children.length) stopPlay();
  goTo(next);
  return true;
}
function togglePlay() {
  if (app.playing) { stopPlay(); renderPlaybar(); return; }
  app.playing = true;
  const tick = () => { if (!app.playing) return; if (!stepForward()) return; if (app.playing) app.timer = setTimeout(tick, 700); };
  tick(); renderPlaybar();
}
function initTheme() {
  let saved = null;
  try { saved = localStorage.getItem('tip-board-theme'); } catch (e) { saved = null; }
  if (saved) document.documentElement.dataset.theme = saved;
}
function toggleTheme() {
  const dark = document.documentElement.dataset.theme === 'dark' || (document.documentElement.dataset.theme !== 'light' && window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
  const next = dark ? 'light' : 'dark';
  document.documentElement.dataset.theme = next;
  try { localStorage.setItem('tip-board-theme', next); } catch (e) { /* storage may be unavailable */ }
}
function setSwitch(patch) {
  stopPlay();
  app.params = { ...app.params, ...patch };
  recompute();
  render();
}

/* ---- self-test ------------------------------------------------------------ */
function runSelftest() {
  const problems = [];
  const report = checkCorpus(BOARD_LEAN_CORPUS);
  if (!report.ok) problems.push(...report.reasons.slice(0, 5));
  for (const sc of SCENARIOS) {
    playStory(sc.id);
    for (const n of app.nodes) {
      if (!n.record) continue;
      const want = n.expect;
      if (want && (want.ok ? !n.record.result.ok : n.record.result.error !== want.refused)) problems.push(`story ${sc.id} node ${n.id}: expectation`);
      const lean = leanVerdict(n.record);
      if (!lean.found || !lean.agrees) problems.push(`story ${sc.id} node ${n.id}: no agreeing Lean cell`);
      for (const [name, r] of Object.entries(stepProperties(n.record))) if (!r.holds) problems.push(`story ${sc.id} node ${n.id}: ${name} fails`);
    }
  }
  const st = staticProperties(BOARD_LEAN_CORPUS);
  for (const [name, r] of Object.entries(st)) if (!r.holds) problems.push('static ' + name + ' fails');
  playStory(1);
  window.__selftest = { ok: problems.length === 0, problems, stories: SCENARIOS.length, cells: report.cells };
  document.title = (problems.length ? 'FAIL' : 'PASS') + ' — the tip board self-test';
  const out = $('selftest-out'); out.hidden = false; out.textContent = JSON.stringify(window.__selftest, null, 1);
}

/* ---- wiring --------------------------------------------------------------- */
function wire() {
  const picker = $('story-picker');
  picker.append(h('option', { value: 'free' }, 'Free play: an empty board'));
  for (const sc of SCENARIOS) picker.append(h('option', { value: String(sc.id) }, `${sc.id}. ${sc.title}`));
  picker.addEventListener('change', () => { if (picker.value === 'free') { stopPlay(); startFresh(); resetForm(); render(); } else playStory(picker.value); });
  $('hist-first').addEventListener('click', () => { stopPlay(); goTo(0); });
  $('hist-prev').addEventListener('click', () => { stopPlay(); const p = node(app.cursor).parent; if (p !== null) goTo(p); });
  $('hist-next').addEventListener('click', () => { stopPlay(); stepForward(); });
  $('hist-last').addEventListener('click', () => { stopPlay(); goTo(forwardPath(app.cursor).at(-1)); });
  $('btn-play').addEventListener('click', togglePlay);
  $('scrub').addEventListener('input', () => { stopPlay(); const path = pathFromRoot(app.cursor); const t = path[Number($('scrub').value)]; if (t !== undefined) goTo(t); });
  $('btn-theme').addEventListener('click', toggleTheme);
  $('btn-reset').addEventListener('click', () => { stopPlay(); picker.value = 'free'; startFresh(); resetForm(); render(); });
  $('sw-fee').addEventListener('change', () => {
    let v;
    try { v = natural($('sw-fee').value, 'The fee'); }
    catch (e) { $('sw-note').textContent = e.message; $('sw-fee').value = String(app.params.fee); return; }
    setSwitch({ fee: v });
  });
  $('act-kind').addEventListener('change', () => { defaultsFor(); fillFromTip(); renderWhy(); });
  $('act-ref').addEventListener('change', () => { fillFromTip(); renderWhy(); });
  $('act-signer').addEventListener('change', renderWhy);
  for (const id of ['act-holder', 'act-name', 'act-content', 'act-copies', 'act-newholder', 'act-donation', 'act-signkey']) $(id).addEventListener('input', renderWhy);
  $('act-load').addEventListener('change', loadObserved);
  $('act-submit').addEventListener('click', submitPending);
  const params = new URLSearchParams(window.location.search);
  const want = params.get('story');
  for (const c of formControls()) FORM_INITIAL.set(c.id, c.value);
  defaultsFor();
  playStory(SCENARIOS.some(sc => String(sc.id) === want) ? want : 1);
  if (params.get('selftest') === '1') runSelftest();
}
window.OB = { app, node, playStory, pushMove, attempt, currentMove, evidenceFor, goTo, cur, leanVerdict, SCENARIOS, BOARD_LEAN_CORPUS, Core, Props, startFresh, render, runSelftest, pathFromRoot, setSwitch, recompute };
initTheme();
wire();
