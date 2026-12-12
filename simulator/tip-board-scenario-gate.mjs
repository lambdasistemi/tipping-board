#!/usr/bin/env node
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, writeFileSync, mkdtempSync, cpSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';
import { execFileSync } from 'node:child_process';
import { HERE, ROOT } from './tip-board-corpus.mjs';
import * as Core from './tip-board-core.mjs';
import * as Props from './tip-board-properties.mjs';
import { createWindow } from './minidom.mjs';

const { REFUSALS, REFUSAL_NAMES, checkScenario, stepBoard, equal } = Core;
const { STEP_ROWS, STATIC_ROWS, THEOREM_NAMES, stepProperties, staticProperties, defaultOps, resolvedCells, storyCells, resolveCell } = Props;
const read = name => readFileSync(join(HERE, name), 'utf8');
const readRoot = name => readFileSync(join(ROOT, name), 'utf8');

export function loadStories() {
  const dir = join(HERE, 'scenarios');
  return readdirSync(dir).filter(f => f.endsWith('.json')).sort().map(f => JSON.parse(readFileSync(join(dir, f), 'utf8')));
}
export function goalsTheorems(text) { return [...text.matchAll(/^theorem (\w+)/gm)].map(m => m[1]); }

export function checkRowNames(goals, rows) {
  const g = new Set(goals), r = new Set(rows);
  const problems = [];
  for (const n of g) if (!r.has(n)) problems.push(`declaration without a row: ${n}`);
  for (const n of r) if (!g.has(n)) problems.push(`row naming no declaration: ${n}`);
  if (rows.length !== r.size) problems.push('a row name appears twice');
  return problems;
}

export function reconcileRefusals(source, names = REFUSALS) {
  const problems = [];
  const inductive = source.match(/inductive Refusal where\n([\s\S]*?)\n  deriving/)?.[1] ?? '';
  const constructors = [...inductive.matchAll(/\| (\w+)/g)].map(m => m[1]);
  const nameDef = source.match(/def Refusal\.name : Refusal → String\n([\s\S]*?)\n\n/)?.[1] ?? '';
  const leanNames = Object.fromEntries([...nameDef.matchAll(/\| \.(\w+) => "([^"]+)"/g)].map(m => [m[1], m[2]]));
  if (!equal(Object.keys(names).sort(), [...constructors].sort())) problems.push('refusal constructors differ from the table');
  for (const [k, v] of Object.entries(names)) if (leanNames[k] !== v) problems.push(`refusal name ${k}: lean ${leanNames[k]} table ${v}`);
  const outside = source.slice(source.indexOf('def Refusal.name'));
  for (const k of Object.keys(names)) {
    const uses = [...outside.matchAll(new RegExp(`(?:some|error|=>) \\.${k}\\b`, 'g'))].length;
    const sites = [...outside.matchAll(new RegExp(`(?:some \\.${k}\\b|\\.error \\.${k}\\b)`, 'g'))].length;
    if (sites < 1) problems.push(`no guard of the model refuses with ${k}`);
    void uses;
  }
  return problems;
}

export function checkClauses(stories, theorems) {
  const problems = [];
  const seen = new Set();
  for (const sc of stories) {
    if (!sc.clauses?.length) problems.push(`story ${sc.id}: no clauses`);
    for (const c of sc.clauses ?? []) {
      if (seen.has(c.id)) problems.push(`duplicate clause id ${c.id}`);
      seen.add(c.id);
      if (!c.id.startsWith(sc.slug + '.')) problems.push(`clause ${c.id} is not named for story ${sc.slug}`);
      if (!theorems.includes(c.tie?.theorem)) problems.push(`clause ${c.id}: no declaration ${c.tie?.theorem}`);
    }
  }
  return problems;
}

function storyCoverage(stories, corpus) {
  const exhibited = new Set();
  for (const story of corpus.stories) for (const cell of storyCells(story)) for (const [name, r] of Object.entries(stepProperties(resolveCell(corpus, cell)))) if (r.relevant) exhibited.add(name);
  const missing = STEP_ROWS.map(r => r.name).filter(n => !exhibited.has(n));
  const refused = new Set(stories.flatMap(sc => [...sc.steps, ...sc.forks.flatMap(f => f.steps)]).map(s => s.expect.refused).filter(Boolean));
  return { exhibited: exhibited.size, missing, refusedByStories: refused.size };
}

function storiesAgreeWithCorpus(stories, corpus) {
  const problems = [];
  for (const sc of stories) {
    const story = corpus.stories.find(s => s.id === sc.id);
    if (!story) { problems.push(`story ${sc.id}: absent from the corpus`); continue; }
    if (story.cells.length !== sc.steps.length) problems.push(`story ${sc.id}: ${story.cells.length} cells for ${sc.steps.length} steps`);
    sc.steps.forEach((step, i) => { if (!equal(story.cells[i]?.m, step.move)) problems.push(`story ${sc.id}/${i}: move differs from the corpus`); });
    for (const fork of sc.forks) {
      const f = story.forks.find(x => x.id === fork.id);
      if (!f) { problems.push(`story ${sc.id}/${fork.id}: absent from the corpus`); continue; }
      if (f.cells.length !== fork.steps.length) problems.push(`story ${sc.id}/${fork.id}: cell count`);
      fork.steps.forEach((step, i) => { if (!equal(f.cells[i]?.m, step.move)) problems.push(`story ${sc.id}/${fork.id}/${i}: move differs from the corpus`); });
    }
  }
  return problems;
}

export function checkBoundaries(C = Core) {
  const stepBoard = C.stepBoard;
  const P = { fee: 2 };
  const E = { authorizes: [] };
  const B = { tips: [], next: 0 };
  const nothing = { kind: 'post', outs: [], donation: 0 };
  const bad = [
    () => stepBoard('x', E, B, nothing),
    () => stepBoard({ fee: -1 }, E, B, nothing),
    () => stepBoard({ ...P, extra: 1 }, E, B, nothing),
    () => stepBoard(P, { ...E, extra: 1 }, B, nothing),
    () => stepBoard(P, E, { ...B, tips: [{ ref: 0 }], next: 1 }, nothing),
    () => stepBoard(P, E, B, { kind: 'remove', ref: 0 }),
    () => stepBoard(P, E, B, { kind: 'burn', ref: 0 }),
    () => stepBoard(P, E, B, { kind: 'unknown', ref: 0, donation: 0 }),
    () => stepBoard(P, { authorizes: ['h'] }, { tips: [{ ref: 0, holder: 'h', name: 'n', content: 'c' }], next: 1 }, { kind: 'unknown', ref: 0, donation: 0 }),
    () => stepBoard(P, E, B, { kind: 'post', outs: [{ holder: 'h', name: 'n', content: 'c', extra: 1 }], donation: 2 }),
  ];
  bad.forEach((f, i) => assert.throws(f, /invalid-input/, `boundary ${i}`));
  assert.equal(C.boardStep, undefined, 'the unvalidated transition is not exported');
  const out = { holder: 'h', name: 'n', content: 'c' };
  const at = next => ({ tips: [], next });
  const numeric = [
    () => stepBoard(P, E, at(-1), { kind: 'post', outs: [out], donation: 2 }),
    () => stepBoard(P, E, at(1.5), { kind: 'post', outs: [out], donation: 2 }),
    () => stepBoard(P, E, at(Number.MAX_SAFE_INTEGER), { kind: 'post', outs: [out], donation: 2 }),
    () => stepBoard(P, E, at(Number.MAX_SAFE_INTEGER - 1), { kind: 'post', outs: [out, out, out], donation: 6 }),
    () => stepBoard({ fee: Number.MAX_SAFE_INTEGER + 1 }, E, at(0), nothing),
    () => stepBoard(P, E, at(0), { kind: 'post', outs: [out], donation: -2 }),
    () => stepBoard(P, E, { tips: [{ ref: 0, holder: 'h', name: 'n', content: 'c' }, { ref: 0, holder: 'h', name: 'n', content: 'c' }], next: 2 }, nothing),
  ];
  numeric.forEach((f, i) => assert.throws(f, /invalid-input/, `numeric boundary ${i}`));
  const near = stepBoard(P, E, at(Number.MAX_SAFE_INTEGER - 2), { kind: 'post', outs: [out, out], donation: 4 });
  assert.deepEqual(near.ok.tips.map(x => x.ref), [Number.MAX_SAFE_INTEGER - 2, Number.MAX_SAFE_INTEGER - 1], 'refs stay distinct and exact up to the largest safe counter');
  const big = 2n ** 60n;
  assert.deepEqual(stepBoard({ fee: Number.MAX_SAFE_INTEGER }, E, at(0), { kind: 'post', outs: [out, out, out], donation: Number.MAX_SAFE_INTEGER }), { error: REFUSALS.donationBelowFee }, 'the fee due is computed exactly: three fees exceed the safe range');
  assert(big > BigInt(Number.MAX_SAFE_INTEGER));
  assert.deepEqual(stepBoard(P, E, B, nothing), { error: REFUSALS.nothingToPost });
  assert.deepEqual(stepBoard(P, E, B, { kind: 'burn', ref: 0, donation: 0 }), { error: REFUSALS.noSuchTip });
  return bad.length + numeric.length + 4;
}

export function checkDomainCells() {
  const MAX = Number.MAX_SAFE_INTEGER;
  const tip = { holder: 'h', name: 'n', content: 'c' };
  let cells = 0;
  for (const fee of [0, 1, MAX]) {
    const params = { fee };
    const base = Core.stepBoard(params, Core.emptyEvidence(), Core.emptyBoard(), { kind: 'post', outs: [tip], donation: MAX }).ok;
    if (base === undefined) continue;
    const by = { authorizes: ['h'] };
    const moves = [
      [Core.emptyBoard(), Core.emptyEvidence(), { kind: 'post', outs: [tip, tip], donation: MAX }],
      [base, by, { kind: 'burn', ref: 0, donation: MAX }],
      [base, by, { kind: 'burn', ref: 0, donation: 0 }],
      [base, by, { kind: 'edit', ref: 0, content: '' }],
      [base, by, { kind: 'handOver', ref: 0, holder: '' }],
      [base, Core.emptyEvidence(), { kind: 'burn', ref: 0, donation: MAX }],
      [base, by, { kind: 'burn', ref: 9, donation: MAX }],
    ];
    for (const [board, evidence, move] of moves) {
      const result = Core.stepBoard(params, evidence, board, move);
      const props = stepProperties({ params, evidence, board, move, result });
      for (const [name, r] of Object.entries(props)) assert(r.holds, `domain cell (fee ${fee}, ${move.kind}): ${name} ${r.error ?? 'does not hold'}`);
      cells += 1;
    }
  }
  assert(cells >= 15, 'domain cells were run');
  return cells;
}

const fire = (w, el, type) => el.dispatchEvent(new w.Event(type));
export function checkPage(html, exhaustive = true) {
  const w = createWindow(html, { search: '?selftest=1' }), d = w.document, $ = id => d.getElementById(id), OB = w.OB;
  assert.equal(w.__errors.length, 0, w.__errors.map(e => e.stack).join('\n'));
  assert(w.__selftest?.ok, 'page selftest: ' + JSON.stringify(w.__selftest));
  assert(/^PASS/.test(d.title ?? ''), 'page title');
  for (const id of read('tip-board-page-ids.txt').trim().split('\n')) assert($(id), 'missing page id ' + id);
  assert.equal(html.match(/<style>([\s\S]*?)<\/style>/)[1].trim(), read('page.css').trim(), 'shared stylesheet changed');
  const pick = id => { $('story-picker').value = String(id); fire(w, $('story-picker'), 'change'); };
  const stories = OB.SCENARIOS;
  if (exhaustive) for (const sc of stories) {
    pick(sc.id);
    assert.equal(OB.app.story.id, sc.id, `story ${sc.id}: the picker did not switch`);
    assert.equal(OB.app.params.fee, sc.switches.fee, `story ${sc.id}: the fee switch`);
    const expectedNodes = 1 + sc.steps.length + sc.forks.reduce((n, f) => n + f.steps.length, 0);
    assert.equal($('tree').querySelectorAll('.node').length, expectedNodes, `story ${sc.id}: node census`);
    assert(d.querySelector('#tree .node.here'), 'cursor ring');
    for (const node of OB.app.nodes) {
      fire(w, d.querySelector(`#tree .node[data-node="${node.id}"]`), 'click');
      assert.equal(OB.app.cursor, node.id, 'tree click');
      const trs = d.querySelectorAll('#board-table tr').length, want = node.session.board.tips.length;
      assert.equal(want ? trs - 1 : trs, want, `story ${sc.id}/${node.id}: board rows`);
      assert(!d.querySelector('#ledger .broken'), `story ${sc.id}/${node.id}: a guarantee is broken`);
      if (node.record) assert(/agrees/.test($('narration').textContent), `story ${sc.id}/${node.id}: the Lean verdict`);
    }
  }
  pick(1);
  $('hist-last').click();
  assert(OB.app.cursor !== 0, 'last');
  $('hist-first').click();
  assert.equal(OB.app.cursor, 0);
  $('hist-next').click(); $('hist-prev').click();
  $('hist-last').click();
  $('scrub').value = '1'; fire(w, $('scrub'), 'input');
  assert.equal(OB.pathFromRoot(OB.app.cursor).indexOf(OB.app.cursor), 1, 'scrub');
  $('btn-play').click(); $('btn-play').click();
  assert.equal(OB.app.playing, false, 'play stops');
  /* the fee switch changes what the same play does */
  pick(1);
  $('hist-last').click();
  assert(OB.node(OB.app.cursor).record.result.ok, 'story 1 is accepted');
  $('sw-fee').value = '5000000'; fire(w, $('sw-fee'), 'change');
  assert.equal(OB.app.params.fee, 5000000, 'the fee switch');
  assert.equal(OB.node(OB.app.cursor).record.result.error, REFUSALS.donationBelowFee, 'a dearer fee refuses the donation that paid the old one');
  assert(/below the fee/.test($('narration').textContent), 'the refusal is written out');
  assert(/Treasury donation: 1000000 lovelace for 1 tip asset; the fee due is 5000000/.test($('money').textContent), 'the donation line shows what is due: ' + $('money').textContent);
  $('sw-fee').value = '-4'; fire(w, $('sw-fee'), 'change');
  assert.equal(OB.app.params.fee, 5000000, 'a negative fee is not applied');
  $('sw-fee').value = '9007199254740993'; fire(w, $('sw-fee'), 'change');
  assert.equal(OB.app.params.fee, 5000000, 'an inexact fee is not applied');
  assert(/cannot be held exactly/.test($('sw-note').textContent), 'the inexact fee is explained');
  $('sw-fee').value = '1000000'; fire(w, $('sw-fee'), 'change');
  assert(OB.node(OB.app.cursor).record.result.ok, 'back under the first fee');
  /* a large fee keeps every digit */
  $('btn-reset').click();
  $('sw-fee').value = '9007199254740986'; fire(w, $('sw-fee'), 'change');
  $('act-kind').value = 'post'; fire(w, $('act-kind'), 'change');
  $('act-copies').value = '3'; fire(w, $('act-copies'), 'input');
  $('act-donation').value = '9007199254740986'; fire(w, $('act-donation'), 'input');
  assert(/27021597764222958/.test($('act-why').textContent), 'the fee due keeps every digit: ' + $('act-why').textContent);
  assert(/below the fee/.test($('act-verdict').textContent), 'three fees are not paid by one');
  $('sw-fee').value = '1000000'; fire(w, $('sw-fee'), 'change');
  $('act-copies').value = '1'; fire(w, $('act-copies'), 'input');
  /* free play with typed values */
  $('btn-reset').click();
  assert.equal(OB.app.nodes.length, 1);
  assert.equal($('story-picker').value, 'free');
  $('act-load').value = '0'; fire(w, $('act-load'), 'change');
  assert(/hash-of-/.test($('act-name').value), 'an example OOBI tip is loaded');
  $('act-content').value = 'any text at all'; fire(w, $('act-content'), 'input');
  $('act-donation').value = '999999'; fire(w, $('act-donation'), 'input');
  assert(/below the fee/.test($('act-verdict').textContent), 'a donation below the fee is refused');
  $('act-donation').value = '1000000'; fire(w, $('act-donation'), 'input');
  assert(/would be accepted/.test($('act-verdict').textContent), 'a post paying the fee, with any content');
  $('act-submit').click();
  assert.equal(OB.cur().board.tips.length, 1, 'post accepted');
  assert.equal(OB.cur().board.tips[0].content, 'any text at all', 'the typed content is on the board');
  assert(/Treasury donation/.test($('money').textContent), 'the treasury donation of the post is shown');
  const holder = OB.cur().board.tips[0].holder;
  $('act-kind').value = 'edit'; fire(w, $('act-kind'), 'change');
  $('act-content').value = 'another text'; fire(w, $('act-content'), 'input');
  $('act-signer').value = 'typed'; fire(w, $('act-signer'), 'change');
  $('act-signkey').value = 'someone-else'; fire(w, $('act-signkey'), 'input');
  assert(/holder did not authorize/.test($('act-verdict').textContent), 'an edit authorized by another wallet is refused');
  $('act-signer').value = 'holder'; fire(w, $('act-signer'), 'change');
  assert(/would be accepted/.test($('act-verdict').textContent), 'the holder edits');
  $('act-submit').click();
  assert(OB.node(OB.app.cursor).record.result.ok, 'the edit is accepted');
  assert.equal(OB.cur().board.tips[0].content, 'another text', 'the tip now holds the new content');
  $('act-kind').value = 'handOver'; fire(w, $('act-kind'), 'change');
  $('act-newholder').value = 'a-new-wallet'; fire(w, $('act-newholder'), 'input');
  $('act-submit').click();
  assert.equal(OB.cur().board.tips[0].holder, 'a-new-wallet', 'the tip is handed over');
  $('act-kind').value = 'burn'; fire(w, $('act-kind'), 'change');
  assert(/holder did not authorize/.test($('act-verdict').textContent) === false, 'the holder authorizes the burn');
  $('act-signer').value = 'typed'; fire(w, $('act-signer'), 'change');
  $('act-signkey').value = holder; fire(w, $('act-signkey'), 'input');
  assert(/holder did not authorize/.test($('act-verdict').textContent), 'the old holder cannot burn');
  $('act-signer').value = 'holder'; fire(w, $('act-signer'), 'change');
  $('act-submit').click();
  assert(OB.node(OB.app.cursor).record.result.ok, 'the new holder burns');
  assert.equal(OB.cur().board.tips.length, 0, 'the tip is gone');
  assert(/returns nothing/.test($('money').textContent), 'the burn says nothing is returned');
  /* an authorized burn with the largest donation renders and lights the guarantees */
  $('btn-reset').click();
  $('act-kind').value = 'post'; fire(w, $('act-kind'), 'change');
  $('act-load').value = '0'; fire(w, $('act-load'), 'change');
  $('act-submit').click();
  $('act-kind').value = 'burn'; fire(w, $('act-kind'), 'change');
  $('act-donation').value = '9007199254740991'; fire(w, $('act-donation'), 'input');
  assert(/would be accepted/.test($('act-verdict').textContent), 'the burn with the largest donation is accepted');
  $('act-submit').click();
  assert(OB.node(OB.app.cursor).record.result.ok, 'the burn is accepted');
  assert.equal(OB.cur().board.tips.length, 0, 'the burned tip is gone');
  assert.equal(w.__errors.length, 0, 'the page did not throw: ' + w.__errors.map(e => e.stack).join('\n'));
  assert(d.querySelectorAll('#ledger .thm.lit').length > 0, 'the guarantees of the burn are lit');
  assert(!d.querySelector('#ledger .broken'), 'no guarantee is broken by the burn');
  /* the missing-tip choice names a tip that is not there, after ten posts */
  $('btn-reset').click();
  $('act-kind').value = 'post'; fire(w, $('act-kind'), 'change');
  $('act-load').value = '0'; fire(w, $('act-load'), 'change');
  $('act-copies').value = '10'; fire(w, $('act-copies'), 'input');
  $('act-donation').value = '10000000'; fire(w, $('act-donation'), 'input');
  $('act-submit').click();
  assert.equal(OB.cur().board.tips.length, 10, 'ten tips are posted');
  $('act-kind').value = 'edit'; fire(w, $('act-kind'), 'change');
  const missing = [...$('act-ref').options].find(o => /no such tip/.test(o.textContent));
  assert(missing, 'the missing-tip choice is offered');
  assert(![...$('act-ref').options].some(o => o !== missing && o.value === missing.value), 'it shares no value with a live choice');
  $('act-ref').value = missing.value; fire(w, $('act-ref'), 'change');
  $('act-submit').click();
  assert.equal(OB.node(OB.app.cursor).record.result.error, REFUSALS.noSuchTip, 'the missing-tip choice is refused as missing');
  assert.equal(OB.cur().board.tips.length, 10, 'no live tip changed');
  $('act-copies').value = '99999999999999999999'; fire(w, $('act-copies'), 'input');
  $('act-kind').value = 'post'; fire(w, $('act-kind'), 'change');
  assert(/cannot be read/.test($('act-why').textContent), 'a number the page cannot hold is refused with a message');
  const theme = d.documentElement.dataset.theme;
  $('btn-theme').click();
  assert.notEqual(d.documentElement.dataset.theme, theme);
  assert.equal(w.__errors.length, 0, w.__errors.map(e => e.stack).join('\n'));
  return { stories: stories.length, controls: 'picker/tree/playbar/fee/form/theme' };
}

async function selftest(page) {
  const corpus = JSON.parse(read('tip-board-corpus.json'));
  const cells = resolvedCells(corpus);
  const temp = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'tip-board-scenario-'));
  console.log('Preserved checker control: ' + temp);
  const goals = goalsTheorems(readRoot('lean/TipBoard/Goals.lean'));
  assert(checkRowNames(goals, THEOREM_NAMES).length === 0);
  assert(checkRowNames(goals.slice(1), THEOREM_NAMES).some(p => /row naming no declaration/.test(p)), 'a deleted declaration is seen');
  assert(checkRowNames(goals, THEOREM_NAMES.slice(1)).some(p => /declaration without a row/.test(p)), 'a deleted row is seen');
  assert(checkRowNames(goals, [...THEOREM_NAMES.slice(1), 'renamed_row']).length === 2, 'a renamed row is seen');
  assert(checkRowNames(goals, [...THEOREM_NAMES, THEOREM_NAMES[0]]).some(p => /twice/.test(p)), 'a duplicated row is seen');
  let discovered = 0, executed = 0;
  for (const row of STEP_ROWS) {
    discovered += 1;
    const exhibiting = cells.filter(c => row.ant(c));
    assert(exhibiting.length, `row ${row.name}: no exhibiting cell`);
    assert(exhibiting.every(c => row.concl(c)), `row ${row.name}: a real cell does not hold`);
    assert(exhibiting.some(c => { const lie = row.fab(c); return row.ant(lie) && !row.concl(lie); }), `row ${row.name}: the fabricated violation is not caught`);
    executed += 1;
  }
  assert.equal(executed, discovered, 'every row discovered was executed');
  assert(discovered > 0, 'an empty run is red');
  for (const row of STATIC_ROWS) {
    assert(row.check(defaultOps, corpus), `static row ${row.name}: real operations`);
    const lieOps = { ...defaultOps, ...(row.fab ?? {}) };
    const lieCorpus = row.fabCorpus ? row.fabCorpus(corpus) : corpus;
    assert(!row.check(lieOps, lieCorpus), `static row ${row.name}: the fabricated violation is not caught`);
  }
  const source = readRoot('lean/TipBoard/Model.lean');
  assert.equal(reconcileRefusals(source).length, 0);
  const edit = (a, b) => { assert(source.includes(a), 'needle ' + a); return source.replace(a, b); };
  assert(reconcileRefusals(edit('some .holderDidNotAuthorize', 'some .holderDidNotAuthorizes')).length > 0, 'a renamed guard is seen');
  assert(reconcileRefusals(edit('"nothing to post"', '"post of nothing"')).length > 0, 'a renamed refusal text is seen');
  assert(reconcileRefusals(edit('  | holderDidNotAuthorize\n  deriving', '  | holderDidNotAuthorize\n  | extraRefusal\n  deriving')).length > 0, 'an extra constructor is seen');
  const stories = loadStories();
  assert.equal(checkClauses(stories, goals).length, 0);
  const mut = structuredClone(stories);
  mut[0].clauses[0].tie = { theorem: 'no_such_theorem' };
  assert(checkClauses(mut, goals).some(p => /no declaration/.test(p)), 'a re-anchored clause is seen');
  const dup = structuredClone(stories);
  dup[1].clauses[0].id = dup[0].clauses[0].id;
  assert(checkClauses(dup, goals).some(p => /duplicate|not named/.test(p)), 'a duplicate clause is seen');
  const wrongStory = structuredClone(stories[4]);
  wrongStory.steps[0].expect = { ok: true };
  assert(!checkScenario(wrongStory).ok, 'a wrong expectation is seen');
  const coreSource = readFileSync(join(HERE, 'tip-board-core.mjs'), 'utf8');
  const lax = coreSource.replace('export const isNat = n => Number.isSafeInteger(n) && n >= 0;', 'export const isNat = n => Number.isInteger(n);').replace("need(BigInt(board.next) + BigInt(move.outs.length) <= BigInt(Number.MAX_SAFE_INTEGER), 'board.counter');", '');
  assert.notEqual(lax, coreSource, 'the lax core differs');
  writeFileSync(join(temp, 'lax-core.mjs'), lax);
  const laxCore = await import(pathToFileURL(join(temp, 'lax-core.mjs')).href);
  assert.throws(() => checkBoundaries(laxCore), /numeric boundary|refs stay|Expected|AssertionError/, 'a core that rounds or lets the counter run away is seen');
  assert(page.includes('feeDue(app.params, move.outs.length).toString()'), 'fee due mutation target');
  assert.throws(() => checkPage(page.replace('feeDue(app.params, move.outs.length).toString()', '(app.params.fee * move.outs.length).toString()'), false), /every digit/, 'a fee due computed as a float');
  const dupRows = STEP_ROWS.find(r => r.name === 'reachable_tips_have_distinct_identities');
  const dupCell = cells.find(c => dupRows.ant(c));
  assert(dupRows.concl(dupCell) && !dupRows.concl(dupRows.fab(dupCell)), 'duplicate references are caught');
  assert.throws(() => checkPage(page.replace('id="hist-next"', 'id="removed-next"'), false), /null|missing page id/, 'missing player control');
  const handler = "$('act-submit').addEventListener('click', submitPending);";
  assert(page.includes(handler), 'submit mutation target');
  assert.throws(() => checkPage(page.replace(handler, "$('act-submit').addEventListener('click', () => {});"), false), /post accepted|board|ten tips/, 'disabled submit control');
  const missingOption = "h('option', { value: MISSING }";
  assert(page.includes(missingOption), 'missing-option mutation target');
  assert.throws(() => checkPage(page.replace(missingOption, "h('option', { value: String(Math.max(...cur().board.tips.map(t => t.ref), 0)) }"), false), /shares no value|refused as missing/, 'a missing-entry choice that names a live entry');
  const inexact = "natural($('sw-fee').value, 'The fee')";
  assert(page.includes(inexact), 'fee mutation target');
  assert.throws(() => checkPage(page.replace(inexact, "Number($('sw-fee').value)"), false), /inexact|exactly|applied/, 'a fee rounded through a float');
  const sw = "$('sw-fee').addEventListener('change', () => {";
  assert(page.includes(sw), 'switch mutation target');
  assert.throws(() => checkPage(page.replace(sw, "$('sw-fee').addEventListener('change', () => { return;"), false), /fee switch|dearer fee|inexact/, 'dead fee switch');
  const picker = "picker.addEventListener('change', () => {";
  assert(page.includes(picker), 'picker mutation target');
  assert.throws(() => checkPage(page.replace(picker, "picker.addEventListener('change', () => { return;"), true), /story|picker|ring|census/i, 'dead story picker');
  const forgedBurn = { params: { fee: 1 }, evidence: { authorizes: ['h'] }, board: { tips: [{ ref: 0, holder: 'h', name: 'n', content: 'c' }], next: 1 }, move: { kind: 'burn', ref: 0, donation: 0 } };
  forgedBurn.result = Core.stepBoard(forgedBurn.params, forgedBurn.evidence, forgedBurn.board, forgedBurn.move);
  const guarded = STEP_ROWS.find(r => r.name === 'every_accepted_step_is_a_guarded_case');
  assert(guarded.ant(forgedBurn) && guarded.concl(forgedBurn), 'the guarded-case row holds on the real burn');
  const keptTip = { ...forgedBurn, result: { ok: forgedBurn.board } };
  assert(guarded.ant(keptTip) && !guarded.concl(keptTip), 'the guarded-case row rejects an accepted burn that leaves the tip live');
  const domainSource = readFileSync(join(HERE, 'tip-board-properties.mjs'), 'utf8');
  const outside = '[0, 1, 12345678, MAX, c.move.donation]';
  assert(domainSource.includes(outside), 'domain mutation target');
  const domainDir = join(temp, 'domain');
  mkdirSync(domainDir);
  cpSync(join(HERE, 'tip-board-core.mjs'), join(domainDir, 'tip-board-core.mjs'));
  writeFileSync(join(domainDir, 'tip-board-properties.mjs'), domainSource.replace(outside, '[0, c.move.donation + 1]'));
  const wide = await import(pathToFileURL(join(domainDir, 'tip-board-properties.mjs')).href);
  const maxBurn = { ...forgedBurn, move: { kind: 'burn', ref: 0, donation: Number.MAX_SAFE_INTEGER } };
  maxBurn.result = Core.stepBoard(maxBurn.params, maxBurn.evidence, maxBurn.board, maxBurn.move);
  const seen = wide.stepProperties(maxBurn).burn_does_not_read_the_donation;
  assert(seen.holds === false && /invalid-input/.test(seen.error ?? ''), 'a property that leaves the domain is reported, not thrown');
  assert(Props.stepProperties(maxBurn).burn_does_not_read_the_donation.holds === true, 'the real property stays inside the domain');
  const copy = join(temp, 'properties');
  cpSync(HERE, copy, { recursive: true, filter: src => /tip-board|page-template/.test(src) && !/\.html$|\.json$/.test(src) || src === HERE });
  const path = join(copy, 'tip-board-properties.mjs'), text = readFileSync(path, 'utf8');
  const needle = "refusalRow('post_of_nothing_refused', c => isPost(c) && c.move.outs.length === 0, REFUSALS.nothingToPost),";
  assert(text.includes(needle), 'property mutation target');
  writeFileSync(path, text.replace(needle, "{ name: 'post_of_nothing_refused', ant: c => isPost(c) && c.move.outs.length === 0, concl: c => true, fab: flip },"));
  const row = STEP_ROWS.find(r => r.name === 'post_of_nothing_refused');
  const cell = cells.find(c => row.ant(c));
  const control = execFileSync(process.execPath, ['--input-type=module', '-e', `import('${path}').then(async p => { const row = p.STEP_ROWS.find(r => r.name === 'post_of_nothing_refused'); const cell = ${JSON.stringify(cell, (k, v) => (typeof v === 'bigint' ? v.toString() : v))}; const lie = row.fab(cell); console.log(JSON.stringify({ holds: row.concl(lie) })); })`], { encoding: 'utf8' });
  assert.equal(JSON.parse(control.trim().split('\n').pop()).holds, true, 'the lying property accepts the fabricated violation');
  writeFileSync(join(temp, 'lying-property.log'), control);
  console.log(`${STEP_ROWS.length} step rows and ${STATIC_ROWS.length} static rows each caught a fabricated violation (${executed} of ${discovered} rows executed); refusal reconciliation, clause ties, row names and page controls detected; a lying property is visible to the control.`);
}

try {
  const corpus = JSON.parse(read('tip-board-corpus.json'));
  const stories = loadStories();
  const goals = goalsTheorems(readRoot('lean/TipBoard/Goals.lean'));
  const rowProblems = checkRowNames(goals, THEOREM_NAMES);
  assert.deepEqual(rowProblems, [], rowProblems.join('; '));
  assert.equal(stories.length, 13);
  for (const sc of stories) { const r = checkScenario(sc); assert(r.ok, r.problems.join('; ')); }
  const agreement = storiesAgreeWithCorpus(stories, corpus);
  assert.deepEqual(agreement, [], agreement.join('; '));
  const clauseProblems = checkClauses(stories, goals);
  assert.deepEqual(clauseProblems, [], clauseProblems.join('; '));
  const reconcile = reconcileRefusals(readRoot('lean/TipBoard/Model.lean'));
  assert.deepEqual(reconcile, [], reconcile.join('; '));
  const coverage = storyCoverage(stories, corpus);
  assert.deepEqual(coverage.missing, [], 'rows no story exhibits: ' + coverage.missing.join(', '));
  const boundaries = checkBoundaries();
  const domainCells = checkDomainCells();
  const all = resolvedCells(corpus);
  let rowRuns = 0;
  for (const row of STEP_ROWS) {
    const relevant = all.filter(c => row.ant(c));
    assert(relevant.length > 0, `row ${row.name}: no cell of the corpus exhibits it`);
    for (const c of relevant) assert(row.concl(c), `row ${row.name}: a cell of the corpus breaks it`);
    rowRuns += 1;
  }
  assert.equal(rowRuns, STEP_ROWS.length, 'every step row was run');
  const statics = staticProperties(corpus);
  assert.equal(Object.keys(statics).length, STATIC_ROWS.length);
  for (const [name, r] of Object.entries(statics)) assert(r.holds, `static ${name}`);
  console.log(execFileSync(process.execPath, [join(HERE, 'tip-board-build.mjs'), '--check'], { encoding: 'utf8' }).trim());
  const page = read('tip-board.html');
  console.log(JSON.stringify(checkPage(page)));
  if (process.argv.includes('--selftest')) await selftest(page);
  console.log(JSON.stringify({ ok: true, stories: stories.length, rows: THEOREM_NAMES.length, stepRows: STEP_ROWS.length, staticRows: STATIC_ROWS.length, cells: all.length, boundaries, domainCells, exhibited: coverage.exhibited }));
} catch (error) { console.error(error.stack); process.exitCode = 1; }
