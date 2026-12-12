#!/usr/bin/env node
import { readFileSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const LEAN = dirname(fileURLToPath(import.meta.url));
const LAKE = process.env.LAKE_BIN || 'lake';
const run = args => spawnSync(LAKE, args, { cwd: LEAN, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });

export const MUTANTS = [
  ['TB-01', 'a post of no tip is accepted', 'if outs.isEmpty then .error .nothingToPost', 'if false then .error .nothingToPost', 'post_of_nothing_refused'],
  ['TB-02', 'the fee is not checked on a post', 'else if donation < p.fee * outs.length then .error .donationBelowFee', 'else if false then .error .donationBelowFee', 'post_below_the_fee_refused'],
  ['TB-03', 'the fee is charged once per transaction, not per tip asset', 'else if donation < p.fee * outs.length then', 'else if donation < p.fee then', 'post_below_the_fee_refused'],
  ['TB-04', 'the fee is charged for one more tip asset than the post mints', 'else if donation < p.fee * outs.length then', 'else if donation < p.fee * (outs.length + 1) then', 'post_accepted_exactly_when_the_donation_covers_the_fee'],
  ['TB-05', 'a donation above the fee is refused', 'else if donation < p.fee * outs.length then', 'else if donation ≠ p.fee * outs.length then', 'post_accepted_exactly_when_the_donation_covers_the_fee'],
  ['TB-06', 'a post adds nothing to the board', '      else .ok (b.addAll outs)', '      else .ok b', 'post_adds_exactly_its_tips'],
  ['TB-07', 'a post is refused when a tip asset with the same name exists', '      else .ok (b.addAll outs)', '      else if outs.any (fun o => b.tips.any (fun t => t.name == o.name)) then .error .donationBelowFee\n      else .ok (b.addAll outs)', 'existing_asset_name_does_not_prevent_a_post'],
  ['TB-08', 'a post with empty content is refused', 'if outs.isEmpty then', 'if outs.isEmpty ∨ outs.any (fun o => o.content = "") then', 'outcome_does_not_depend_on_the_content'],
  ['TB-09', 'an edit does not need the holder', '          | some why => .error why\n          | none => .ok (b.setContent r c)', '          | some _ => .ok (b.setContent r c)\n          | none => .ok (b.setContent r c)', 'only_the_holder_edits_hands_over_or_burns'],
  ['TB-10', 'a hand-over does not need the holder', '          | some why => .error why\n          | none => .ok (b.setHolder r h)', '          | some _ => .ok (b.setHolder r h)\n          | none => .ok (b.setHolder r h)', 'only_the_holder_edits_hands_over_or_burns'],
  ['TB-11', 'a burn does not need the holder', '          | some why => .error why\n          | none => .ok (b.remove r)', '          | some _ => .ok (b.remove r)\n          | none => .ok (b.remove r)', 'only_the_holder_edits_hands_over_or_burns'],
  ['TB-12', 'anyone authorizes a tip', 'if ev.authorizes t.holder then none else some .holderDidNotAuthorize', 'none', 'only_the_holder_edits_hands_over_or_burns'],
  ['TB-13', 'an edit changes nothing', '| none => .ok (b.setContent r c)', '| none => .ok b', 'edit_with_any_content_replaces'],
  ['TB-14', 'an edit also resets the holder', 'if t.ref = r then { t with content := c } else t', 'if t.ref = r then { t with content := c, holder := "" } else t', 'accepted_edit_changes_only_the_content'],
  ['TB-15', 'an edit replaces every tip', 'if t.ref = r then { t with content := c } else t', 'if true then { t with content := c } else t', 'other_tips_untouched'],
  ['TB-16', 'a hand-over changes nothing', '| none => .ok (b.setHolder r h)', '| none => .ok b', 'hand_over_to_any_wallet_moves_the_tip'],
  ['TB-17', 'a hand-over hands over every tip', 'if t.ref = r then { t with holder := h } else t', 'if true then { t with holder := h } else t', 'other_tips_untouched'],
  ['TB-18', 'a burn removes nothing', '| none => .ok (b.remove r)', '| none => .ok b', 'burned_tip_is_gone'],
  ['TB-19', 'a burn removes every other tip', '⟨b.tips.filter fun t => t.ref ≠ r, b.next⟩', '⟨b.tips.filter fun t => t.ref = r, b.next⟩', 'other_tips_untouched'],
  ['TB-20', 'a burn needs a donation', '  | .burn r _ =>\n      match b.get r with', '  | .burn r d =>\n      if d = 0 then .error .donationBelowFee else\n      match b.get r with', 'burn_does_not_read_the_donation'],
  ['TB-21', 'a post does not move the next identity', 'o.content⟩], b.next + 1⟩', 'o.content⟩], b.next⟩', 'reachable_tips_have_distinct_identities'],
  ['TB-22', 'an edit of a tip that is not live is accepted', '  | .edit r c =>\n      match b.get r with\n      | none => .error .noSuchTip', '  | .edit r c =>\n      match b.get r with\n      | none => .ok b', 'action_on_a_missing_tip_refused'],
];

const SOURCES = {
  model: 'TipBoard/Model.lean',
  support: 'TipBoard/Support.lean',
  goals: 'TipBoard/Goals.lean',
};
const modOf = file => file.replace(/\.lean$/, '').split('/').join('.');
const stemOf = file => file.replace(/\.lean$/, '');
const read = file => readFileSync(join(LEAN, file), 'utf8');
const write = (file, text) => writeFileSync(join(LEAN, file), text);

if (import.meta.url === `file://${process.argv[1]}` && process.argv.includes('--needles')) {
  let bad = 0;
  const model = read(SOURCES.model);
  for (const [id, , needle] of MUTANTS) {
    const n = model.split(needle).length - 1;
    if (n !== 1) { console.log(id, 'NEEDLE-' + n); bad++; }
  }
  console.log(bad === 0 ? 'every needle applies once' : bad + ' needles do not apply once');
  process.exit(bad === 0 ? 0 : 1);
}

function failuresOf(text) {
  const out = [];
  for (const m of text.matchAll(/error: (TipBoard\/\w+\.lean):(\d+):\d+:/g)) out.push({ file: m[1], line: +m[2] });
  return out;
}

function declarationAt(source, line) {
  const lines = source.split('\n');
  let found = null;
  for (let i = 0; i < Math.min(line, lines.length); i++) {
    const m = lines[i].match(/^(theorem|def|structure|inductive|abbrev|instance) (\w+)/);
    if (m) found = { kind: m[1], name: m[2], start: i };
  }
  return found;
}

function sorried(source, failing) {
  const lines = source.split('\n');
  const spans = new Map();
  for (const f of failing) {
    const d = declarationAt(source, f.line);
    if (!d || d.kind !== 'theorem') return null;
    spans.set(d.start, d);
  }
  const edits = [...spans.keys()].sort((a, b) => b - a);
  for (const start of edits) {
    let end = start + 1;
    while (end < lines.length && !/^(theorem|def|structure|inductive|abbrev|instance|namespace|end|\/--|\/-!|open|#print|set_option)/.test(lines[end])) end++;
    let k = start;
    while (k < end && !/:=\s*(by\b.*)?$/.test(lines[k])) k++;
    if (k >= end) return null;
    lines.splice(k, end - k, lines[k].slice(0, lines[k].search(/:=\s*(by\b.*)?$/)) + ':= by', '  sorry', '');
  }
  return lines.join('\n');
}

function qualifiedFailures(text) {
  const out = new Set();
  for (const f of failuresOf(text)) {
    const d = declarationAt(read(f.file), f.line);
    out.add(stemOf(f.file) + ':' + (d ? d.kind + ' ' + d.name : 'outside any declaration'));
  }
  return [...out];
}

function evaluate() {
  const failing = new Set();
  const backups = new Map();
  const save = file => { if (!backups.has(file)) backups.set(file, read(file)); };
  try {
    const r = run(['build', modOf(SOURCES.model)]);
    if (r.status !== 0) {
      const q = qualifiedFailures(r.stdout + r.stderr);
      if (q.length === 0) return { setup: (r.stdout + r.stderr).slice(-1500) };
      return { setup: 'the edited model does not build: ' + q.join(', ') };
    }
    const rs = run(['build', modOf(SOURCES.support)]);
    if (rs.status !== 0) {
      const text = rs.stdout + rs.stderr;
      const fails = failuresOf(text).filter(f => f.file === SOURCES.support);
      for (const q of qualifiedFailures(text)) failing.add(q);
      save(SOURCES.support);
      const variant = sorried(read(SOURCES.support), fails);
      if (variant === null) return { setup: 'a failing declaration of the support module is not a theorem', failing: [...failing] };
      write(SOURCES.support, variant);
      const r2 = run(['build', modOf(SOURCES.support)]);
      if (r2.status !== 0) return { setup: 'the variant of the support module does not build', failing: [...failing] };
    }
    const g = run(['build', modOf(SOURCES.goals)]);
    if (g.status !== 0) for (const q of qualifiedFailures(g.stdout + g.stderr)) failing.add(q);
    return { failing: [...failing].sort() };
  } finally {
    for (const [file, text] of backups) write(file, text);
  }
}

if (import.meta.url === `file://${process.argv[1]}` && !process.argv.includes('--needles')) {
  const only = process.argv.slice(2).filter(a => !a.startsWith('--'));
  const original = read(SOURCES.model);
  const results = [];
  try {
    const control = evaluate();
    console.log('CONTROL', JSON.stringify(control));
    if (control.setup || control.failing.length) throw new Error('control is not clean');
    for (const [id, what, needle, replacement] of MUTANTS) {
      if (only.length && !only.includes(id)) continue;
      const count = original.split(needle).length - 1;
      if (count !== 1) { results.push({ id, what, verdict: 'NEEDLE-' + count }); console.log(id, 'NEEDLE-' + count); continue; }
      write(SOURCES.model, original.replace(needle, replacement));
      let r;
      try { r = evaluate(); } finally { write(SOURCES.model, original); }
      const verdict = r.setup ? 'SETUP-FAILURE' : (r.failing.length ? 'KILLED' : 'SURVIVED');
      results.push({ id, what, verdict, failing: r.failing ?? [], setup: r.setup });
      console.log(id, verdict, JSON.stringify(r.failing ?? r.setup));
    }
  } finally {
    write(SOURCES.model, original);
    run(['build', modOf(SOURCES.goals)]);
  }
  console.log('RESULT ' + JSON.stringify(results));
}
