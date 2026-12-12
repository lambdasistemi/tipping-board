import {
  REFUSALS, canonical, equal, tipOf, authorized, feeDue, stepBoard, resolveCell, allCells, storyCells, normalizeEvidence,
} from './tip-board-core.mjs';

const isPost = c => c.move.kind === 'post';
const isEdit = c => c.move.kind === 'edit';
const isHand = c => c.move.kind === 'handOver';
const isBurn = c => c.move.kind === 'burn';
const isHolderAct = c => isEdit(c) || isHand(c) || isBurn(c);
const acc = c => c.result.ok !== undefined;
const err = c => c.result.error;
const after = c => c.result.ok;
const live = c => (isHolderAct(c) ? tipOf(c.board, c.move.ref) : null);
const withResult = (c, result) => ({ ...c, result });
const flip = c => (acc(c) ? withResult(c, { error: REFUSALS.nothingToPost }) : withResult(c, { ok: c.board }));
const covers = c => BigInt(c.move.donation) >= feeDue(c.params, c.move.outs.length);
const withTips = (b, f) => ({ ...b, tips: f(b.tips) });
const asTip = (ref, o) => ({ ref, holder: o.holder, name: o.name, content: o.content });
const verdictOf = (params, evidence, board, move) => { const r = stepBoard(params, evidence, board, move); return r.ok !== undefined ? 'ok' : r.error; };

const MAX = Number.MAX_SAFE_INTEGER;
const successor = c => {
  const b = c.board, m = c.move;
  if (m.kind === 'post') return { tips: [...b.tips, ...m.outs.map((o, i) => asTip(b.next + i, o))], next: b.next + m.outs.length };
  if (m.kind === 'edit') return { tips: b.tips.map(t => (t.ref === m.ref ? { ...t, content: m.content } : t)), next: b.next };
  if (m.kind === 'handOver') return { tips: b.tips.map(t => (t.ref === m.ref ? { ...t, holder: m.holder } : t)), next: b.next };
  return { tips: b.tips.filter(t => t.ref !== m.ref), next: b.next };
};

const refusalRow = (name, ant, why) => ({ name, ant, concl: c => err(c) === why, fab: flip });

export const STEP_ROWS = [
  { name: 'posting_pays_the_fee', ant: c => isPost(c) && acc(c),
    concl: c => c.move.outs.length > 0 && BigInt(c.move.donation) >= feeDue(c.params, c.move.outs.length),
    fab: c => ({ ...c, params: { fee: MAX } }) },
  { name: 'post_accepted_exactly_when_the_donation_covers_the_fee', ant: isPost,
    concl: c => acc(c) === (c.move.outs.length > 0 && covers(c)) && (!acc(c) || equal(after(c), successor(c))),
    fab: flip },
  refusalRow('post_below_the_fee_refused', c => isPost(c) && c.move.outs.length > 0 && !covers(c), REFUSALS.donationBelowFee),
  refusalRow('post_of_nothing_refused', c => isPost(c) && c.move.outs.length === 0, REFUSALS.nothingToPost),
  { name: 'a_free_tip_board_posts_without_a_donation', ant: c => isPost(c) && c.params.fee === 0 && c.move.outs.length > 0, concl: c => acc(c) && equal(after(c), successor(c)), fab: flip },
  { name: 'post_adds_exactly_its_tips', ant: c => isPost(c) && acc(c),
    concl: c => BigInt(after(c).next) === BigInt(c.board.next) + BigInt(c.move.outs.length) && after(c).tips.length === c.board.tips.length + c.move.outs.length && equal(after(c).tips.slice(0, c.board.tips.length), c.board.tips) && after(c).tips.slice(c.board.tips.length).every((t, i) => t.ref === c.board.next + i && t.holder === c.move.outs[i].holder && t.name === c.move.outs[i].name && t.content === c.move.outs[i].content),
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.slice(0, -1)) }) },
  { name: 'every_tip_asset_is_paid_for', ant: acc,
    concl: c => { const minted = isPost(c) ? c.move.outs.length : 0, burned = isBurn(c) ? 1 : 0; return after(c).tips.length + burned === c.board.tips.length + minted && (!isPost(c) || feeDue(c.params, minted) <= BigInt(c.move.donation)); },
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.slice(1)) }) },
  { name: 'outcome_does_not_depend_on_the_content', ant: c => (isPost(c) && c.move.outs.length > 0) || isEdit(c) || isHand(c),
    concl: c => {
      const move = isPost(c) ? { ...c.move, outs: c.move.outs.map(o => ({ holder: o.holder + '-x', name: o.name + '-x', content: o.content + '-x' })) } : isEdit(c) ? { ...c.move, content: c.move.content + '-x' } : { ...c.move, holder: c.move.holder + '-x' };
      return verdictOf(c.params, c.evidence, c.board, move) === (acc(c) ? 'ok' : err(c));
    }, fab: flip },
  { name: 'existing_asset_name_does_not_prevent_a_post', ant: c => isPost(c) && c.move.outs.length === 1 && c.board.tips.some(t => t.name === c.move.outs[0].name) && covers(c), concl: c => acc(c) && equal(after(c), successor(c)), fab: flip },
  { name: 'two_tips_for_one_target_live_side_by_side', ant: c => isPost(c) && acc(c) && c.move.outs.length >= 2 && c.move.outs[0].name === c.move.outs[1].name,
    concl: c => { const n = c.board.next, a = tipOf(after(c), n), b = tipOf(after(c), n + 1); return a !== null && b !== null && a.ref !== b.ref && a.name === b.name && a.content === c.move.outs[0].content && b.content === c.move.outs[1].content; },
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.filter(t => t.ref !== c.board.next + 1)) }) },
  { name: 'only_the_holder_edits_hands_over_or_burns', ant: c => isHolderAct(c) && live(c) !== null && !authorized(c.evidence, live(c).holder),
    concl: c => err(c) === REFUSALS.holderDidNotAuthorize, fab: flip },
  refusalRow('action_on_a_missing_tip_refused', c => isHolderAct(c) && live(c) === null, REFUSALS.noSuchTip),
  { name: 'edit_with_any_content_replaces', ant: c => isEdit(c) && live(c) !== null && authorized(c.evidence, live(c).holder),
    concl: c => acc(c) && equal(after(c), successor(c)), fab: flip },
  { name: 'accepted_edit_changes_only_the_content', ant: c => isEdit(c) && acc(c),
    concl: c => { const t = live(c), t2 = tipOf(after(c), c.move.ref); return t2 !== null && t2.ref === t.ref && t2.holder === t.holder && t2.name === t.name && t2.content === c.move.content; },
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.map(t => (t.ref === c.move.ref ? { ...t, holder: t.holder + '-x' } : t))) }) },
  { name: 'hand_over_to_any_wallet_moves_the_tip', ant: c => isHand(c) && live(c) !== null && authorized(c.evidence, live(c).holder),
    concl: c => acc(c) && equal(after(c), successor(c)), fab: flip },
  { name: 'after_a_hand_over_control_follows_the_asset', ant: c => isHand(c) && acc(c),
    concl: c => { const edit = { kind: 'edit', ref: c.move.ref, content: 'later' }; const r = stepBoard(c.params, { authorizes: [c.move.holder] }, after(c), edit); return r.ok !== undefined && equal(r.ok, successor({ board: after(c), move: edit })) && verdictOf(c.params, { authorizes: [] }, after(c), edit) === REFUSALS.holderDidNotAuthorize; },
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.map(t => (t.ref === c.move.ref ? { ...t, holder: t.holder + '-x' } : t))) }) },
  { name: 'the_old_holder_cannot_burn_after_a_hand_over', ant: c => isHand(c) && acc(c) && live(c).holder !== c.move.holder,
    concl: c => verdictOf(c.params, { authorizes: [live(c).holder] }, after(c), { kind: 'burn', ref: c.move.ref, donation: 0 }) === REFUSALS.holderDidNotAuthorize,
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.map(t => (t.ref === c.move.ref ? { ...t, holder: live(c).holder } : t))) }) },
  { name: 'burn_does_not_read_the_donation', ant: isBurn,
    concl: c => [0, 1, 12345678, MAX, c.move.donation].every(d => equal(stepBoard(c.params, c.evidence, c.board, { ...c.move, donation: d }), c.result)), fab: flip },
  { name: 'burn_by_the_holder_needs_no_donation', ant: c => isBurn(c) && live(c) !== null && authorized(c.evidence, live(c).holder),
    concl: c => acc(c) && equal(after(c), successor(c)) && equal(stepBoard(c.params, c.evidence, c.board, { ...c.move, donation: 0 }), { ok: successor(c) }), fab: flip },
  { name: 'burned_tip_is_gone', ant: c => isBurn(c) && acc(c), concl: c => tipOf(after(c), c.move.ref) === null, fab: c => withResult(c, { ok: c.board }) },
  { name: 'reachable_tips_have_distinct_identities', ant: c => c.board.tips.length > 1,
    concl: c => new Set(c.board.tips.map(t => t.ref)).size === c.board.tips.length && c.board.tips.every(t => t.ref < c.board.next),
    fab: c => ({ ...c, board: withTips(c.board, ts => ts.map(t => ({ ...t, ref: 0 }))) }) },
  { name: 'other_tips_untouched', ant: acc,
    concl: c => { const touched = isPost(c) ? c.move.outs.map((_, i) => c.board.next + i) : [c.move.ref]; const keep = ts => ts.filter(t => !touched.includes(t.ref)); return equal(keep(c.board.tips), keep(after(c).tips)); },
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.map((t, i) => (i === 0 && !(isPost(c) ? c.move.outs.map((_, k) => c.board.next + k) : [c.move.ref]).includes(t.ref) ? { ...t, name: t.name + 'x' } : t))) }) },
  { name: 'every_accepted_step_is_a_guarded_case', ant: acc,
    concl: c => (isPost(c) ? c.move.outs.length > 0 && covers(c) : live(c) !== null && authorized(c.evidence, live(c).holder)) && equal(after(c), successor(c)),
    fab: c => withResult(c, { ok: withTips(after(c), ts => ts.map(t => ({ ...t, name: t.name + '-x' }))) }) },
];

export const STATIC_ROWS = [
  { name: 'every_refusal_name_is_reachable', check: (ops, corpus) => { const names = new Set(allCells(corpus).map(c => c.r.error).filter(Boolean)); return Object.values(REFUSALS).every(n => names.has(n)); }, fab: {}, fabCorpus: corpus => ({ ...corpus, grid: corpus.grid.filter(c => c.r.error !== REFUSALS.noSuchTip), stories: [] }) },
  { name: 'refusal_names_are_distinct', check: ops => new Set(ops.refusalNames).size === ops.refusalNames.length && ops.refusalNames.length === 4, fab: { refusalNames: [...Object.values(REFUSALS).slice(1), Object.values(REFUSALS)[1]] } },
];
export const defaultOps = { refusalNames: Object.values(REFUSALS) };

export const THEOREM_NAMES = [...STEP_ROWS.map(r => r.name), ...STATIC_ROWS.map(r => r.name)];

export function stepProperties(cell) {
  const out = {};
  for (const row of STEP_ROWS) {
    let relevant = false, holds = false, error;
    try { relevant = row.ant(cell); holds = !relevant || row.concl(cell) === true; } catch (e) { relevant = true; holds = false; error = e.message; }
    out[row.name] = { relevant, holds, ...(error ? { error } : {}) };
  }
  return out;
}
export function staticProperties(corpus, ops = defaultOps) {
  const out = {};
  for (const row of STATIC_ROWS) { let holds = false; try { holds = row.check({ ...defaultOps, ...ops }, corpus) === true; } catch { holds = false; } out[row.name] = { holds }; }
  return out;
}
export const resolvedCells = corpus => allCells(corpus).map(cell => resolveCell(corpus, cell));
export const resolvedStoryCells = corpus => corpus.stories.flatMap(s => storyCells(s)).map(cell => resolveCell(corpus, cell));
export { allCells, resolveCell, storyCells, canonical };
