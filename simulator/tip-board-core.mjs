export const SCHEMA = 'tip-board.corpus';
export const VERSION = 1;

export const REFUSALS = {
  nothingToPost: 'nothing to post',
  donationBelowFee: 'the treasury donation is below the fee for the tips posted',
  noSuchTip: 'no such tip',
  holderDidNotAuthorize: 'the holder did not authorize',
};
export const REFUSAL_NAMES = Object.values(REFUSALS);

export const canonical = value => JSON.stringify(sortKeys(value));
function sortKeys(value) {
  if (Array.isArray(value)) return value.map(sortKeys);
  if (value && typeof value === 'object') return Object.fromEntries(Object.keys(value).sort().map(k => [k, sortKeys(value[k])]));
  return value;
}
export const equal = (a, b) => canonical(a) === canonical(b);

export const tipOf = (board, ref) => board.tips.find(t => t.ref === ref) ?? null;
export const emptyBoard = () => ({ tips: [], next: 0 });
export const authorized = (ev, holder) => ev.authorizes.includes(holder);
export const feeDue = (params, count) => BigInt(params.fee) * BigInt(count);

export const holderRefusal = (ev, tip) => (authorized(ev, tip.holder) ? null : REFUSALS.holderDidNotAuthorize);

const addTip = (board, o) => ({ tips: [...board.tips, { ref: board.next, holder: o.holder, name: o.name, content: o.content }], next: board.next + 1 });
const setTip = (board, ref, patch) => ({ tips: board.tips.map(t => (t.ref === ref ? { ...t, ...patch } : t)), next: board.next });

function boardStep(params, ev, board, move) {
  if (move.kind === 'post') {
    if (move.outs.length === 0) return { error: REFUSALS.nothingToPost };
    need(BigInt(board.next) + BigInt(move.outs.length) <= BigInt(Number.MAX_SAFE_INTEGER), 'board.counter');
    if (BigInt(move.donation) < feeDue(params, move.outs.length)) return { error: REFUSALS.donationBelowFee };
    return { ok: move.outs.reduce(addTip, board) };
  }
  const t = tipOf(board, move.ref);
  if (t === null) return { error: REFUSALS.noSuchTip };
  const why = holderRefusal(ev, t);
  if (why !== null) return { error: why };
  if (move.kind === 'edit') return { ok: setTip(board, move.ref, { content: move.content }) };
  if (move.kind === 'handOver') return { ok: setTip(board, move.ref, { holder: move.holder }) };
  if (move.kind === 'burn') return { ok: { tips: board.tips.filter(x => x.ref !== move.ref), next: board.next } };
  need(false, 'move.kind');
}

/* ---- shapes ---------------------------------------------------------------- */
const SHAPE = 'invalid-input';
export const isNat = n => Number.isSafeInteger(n) && n >= 0;
const keysOf = o => Object.keys(o).sort().join(',');
const isObj = v => v && typeof v === 'object' && !Array.isArray(v);
const need = (cond, where) => { if (!cond) throw new Error(`${SHAPE}/${where}`); };
export function validateOut(o, where = 'out') {
  need(isObj(o) && keysOf(o) === 'content,holder,name', where);
  for (const k of ['content', 'holder', 'name']) need(typeof o[k] === 'string', `${where}.${k}`);
}
export function validateMove(m) {
  need(isObj(m), 'move');
  if (m.kind === 'post') { need(keysOf(m) === 'donation,kind,outs' && Array.isArray(m.outs) && isNat(m.donation), 'move'); m.outs.forEach((o, i) => validateOut(o, `move.outs[${i}]`)); return; }
  if (m.kind === 'edit') { need(keysOf(m) === 'content,kind,ref' && isNat(m.ref) && typeof m.content === 'string', 'move'); return; }
  if (m.kind === 'handOver') { need(keysOf(m) === 'holder,kind,ref' && isNat(m.ref) && typeof m.holder === 'string', 'move'); return; }
  need(m.kind === 'burn' && keysOf(m) === 'donation,kind,ref' && isNat(m.ref) && isNat(m.donation), 'move.kind');
}
export function validateBoard(b, where = 'board') {
  need(isObj(b) && keysOf(b) === 'next,tips' && Array.isArray(b.tips) && isNat(b.next), where);
  need(new Set(b.tips.map(t => t.ref)).size === b.tips.length && b.tips.every(t => t.ref < b.next), `${where}.refs`);
  b.tips.forEach((t, i) => need(isObj(t) && keysOf(t) === 'content,holder,name,ref' && isNat(t.ref) && ['content', 'holder', 'name'].every(k => typeof t[k] === 'string'), `${where}.tips[${i}]`));
}
export function validateParams(p) { need(isObj(p) && keysOf(p) === 'fee' && isNat(p.fee), 'params'); }
export function validateEvidence(ev) { need(isObj(ev) && keysOf(ev) === 'authorizes' && Array.isArray(ev.authorizes) && ev.authorizes.every(k => typeof k === 'string'), 'evidence'); }
export const emptyEvidence = () => ({ authorizes: [] });
export const mergeEvidence = (a, b) => ({ authorizes: [...a.authorizes, ...b.authorizes] });
export const normalizeEvidence = ev => ({ authorizes: ev?.authorizes ?? [] });

export function stepBoard(params, ev, board, move) {
  validateParams(params); validateEvidence(ev); validateBoard(board); validateMove(move);
  return boardStep(params, ev, board, move);
}

/* ---- the corpus ------------------------------------------------------------ */
export function resolveCell(corpus, cell) {
  const params = corpus.switches[cell.p], evidence = corpus.evidences[cell.e], board = corpus.boards[cell.b];
  if (params === undefined || evidence === undefined || board === undefined) throw new Error('table reference out of range');
  const result = cell.r.ok !== undefined ? { ok: corpus.boards[cell.r.ok] } : cell.r;
  if (cell.r.ok !== undefined && result.ok === undefined) throw new Error('result board out of range');
  return { params, evidence, board, move: cell.m, result };
}

export function checkCell(corpus, cell, where = 'cell') {
  let c;
  try { c = resolveCell(corpus, cell); } catch (e) { return [`${where}: ${e.message}`]; }
  let got;
  try { got = stepBoard(c.params, c.evidence, c.board, c.move); } catch (e) { return [`${where}: ${e.message}`]; }
  return equal(got, c.result) ? [] : [`${where}: result mismatch: core ${canonical(got)} lean ${canonical(c.result)}`];
}

export const storyCells = story => [...story.cells, ...story.forks.flatMap(f => f.cells)];
export const allCells = corpus => [...corpus.grid, ...corpus.stories.flatMap(storyCells)];

export function checkCorpus(corpus) {
  const reasons = [];
  if (!corpus || corpus.schema !== SCHEMA || corpus.version !== VERSION) return { ok: false, reasons: ['schema'], cells: 0 };
  for (const part of ['grid', 'stories', 'switches', 'evidences', 'boards']) if (!Array.isArray(corpus[part]) || corpus[part].length === 0) reasons.push(`${part} census: empty`);
  if (reasons.length) return { ok: false, reasons, cells: 0 };
  let cells = 0;
  corpus.grid.forEach((cell, i) => { cells += 1; reasons.push(...checkCell(corpus, cell, `grid[${i}]`)); });
  for (const story of corpus.stories) {
    story.cells.forEach((cell, i) => { cells += 1; reasons.push(...checkCell(corpus, cell, `story ${story.id}/${i}`)); });
    for (const fork of story.forks) fork.cells.forEach((cell, i) => { cells += 1; reasons.push(...checkCell(corpus, cell, `story ${story.id}/${fork.id}.${i}`)); });
  }
  const names = new Set(allCells(corpus).map(c => c.r.error).filter(Boolean));
  for (const name of REFUSAL_NAMES) if (!names.has(name)) reasons.push(`refusal census: ${name} never refused`);
  return { ok: reasons.length === 0, reasons, cells };
}

/* ---- scenarios: the stories as the page plays them -------------------------- */
export function replayScenario(scenario) {
  const params = scenario.switches;
  const base = normalizeEvidence(scenario.evidence);
  const trunk = [{ board: emptyBoard() }];
  const run = (steps, startBoard, startEvidence) => {
    let b = startBoard;
    return steps.map(step => {
      const evidence = mergeEvidence(startEvidence, normalizeEvidence(step.evidence));
      const result = stepBoard(params, evidence, b, step.move);
      const out = { evidence, board: b, move: step.move, result };
      if (result.ok) b = result.ok;
      return out;
    });
  };
  const trunkCells = run(scenario.steps, emptyBoard(), base);
  for (const c of trunkCells) trunk.push({ board: c.result.ok ?? c.board });
  const forks = scenario.forks.map(f => {
    if (!(f.at >= 0 && f.at <= scenario.steps.length)) throw new Error(`story ${scenario.id}/${f.id}: fork exceeds trunk`);
    return run(f.steps, trunk[f.at].board, mergeEvidence(base, normalizeEvidence(f.evidence)));
  });
  return { trunk: trunkCells, forks };
}

export function checkScenario(scenario) {
  const reasons = [];
  let replay;
  try { replay = replayScenario(scenario); } catch (e) { return { ok: false, problems: [e.message] }; }
  const expectOf = (steps, cells, label) => steps.forEach((step, i) => {
    const got = cells[i].result, want = step.expect;
    if (want.ok && !got.ok) reasons.push(`${label}/${i}: expected accepted, refused ${got.error}`);
    if (want.refused && got.error !== want.refused) reasons.push(`${label}/${i}: expected refusal ${want.refused}, got ${canonical(got.ok ? { ok: true } : got)}`);
  });
  expectOf(scenario.steps, replay.trunk, `story ${scenario.id}`);
  scenario.forks.forEach((f, k) => expectOf(f.steps, replay.forks[k], `story ${scenario.id}/${f.id}`));
  return { ok: reasons.length === 0, problems: reasons };
}
