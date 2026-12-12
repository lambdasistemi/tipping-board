#!/usr/bin/env node
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { MUTANTS } from './tip-board-mutants.mjs';

const LEAN = dirname(fileURLToPath(import.meta.url));
const LEDGER = 'TIP-BOARD-MUTANTS.md';
const hash = file => createHash('sha256').update(readFileSync(join(LEAN, file))).digest('hex');
const checking = process.argv.includes('--check');
if (checking) {
  const text = readFileSync(join(LEAN, LEDGER), 'utf8');
  const problems = [];
  for (const [id, , , , owner] of MUTANTS) {
    const row = text.split('\n').find(l => l.startsWith('| ' + id + ' |'));
    if (!row) { problems.push(id + ': no row'); continue; }
    if (!row.includes('`' + owner + '`')) problems.push(id + ': expected theorem differs');
    if (!/\| killed \|$/.test(row)) problems.push(id + ': not killed');
  }
  const rowCount = text.split('\n').filter(l => /^\| TB-/.test(l)).length;
  if (rowCount !== MUTANTS.length) problems.push('the ledger has ' + rowCount + ' rows for ' + MUTANTS.length + ' mutants');
  const bound = text.match(/Runner SHA-256: `([a-f0-9]{64})`/)?.[1];
  if (bound !== hash('tip-board-mutants.mjs')) problems.push('the ledger was written for another runner');
  const goals = text.match(/Goals SHA-256 at this page: `([a-f0-9]{64})`/)?.[1];
  if (goals !== hash('TipBoard/Goals.lean')) problems.push('the ledger was written for another goals module');
  const model = text.match(/Model SHA-256 at this page: `([a-f0-9]{64})`/)?.[1];
  if (model !== hash('TipBoard/Model.lean')) problems.push('the ledger was written for another model');
  const policy = text.match(/Policy SHA-256 at this page: `([a-f0-9]{64})`/)?.[1];
  if (policy !== hash('TipBoard/Policy.lean')) problems.push('the ledger was written for another policy module');
  const policyGoals = text.match(/Policy goals SHA-256 at this page: `([a-f0-9]{64})`/)?.[1];
  if (policyGoals !== hash('TipBoard/PolicyGoals.lean')) problems.push('the ledger was written for another policy goals module');
  if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
  console.log('ledger rows match the runner: ' + MUTANTS.length + ' killed');
  process.exit(0);
}
const rows = new Map();
for (const log of process.argv.slice(2).filter(a => !a.startsWith('--'))) {
  const line = readFileSync(log, 'utf8').split('\n').find(l => l.startsWith('RESULT '));
  if (!line) throw new Error('no RESULT line in ' + log);
  for (const r of JSON.parse(line.slice(7))) rows.set(r.id, r);
}
const cell = list => list.length ? list.map(x => '`' + x + '`').join(', ') : 'none';
const body = MUTANTS.map(([id, what, , , owner]) => {
  const r = rows.get(id);
  if (!r) return `| ${id} | ${what} | \`${owner}\` | pending | pending | pending |`;
  const failing = r.failing ?? [];
  const isGoal = x => /^TipBoard\/(Policy)?Goals:theorem /.test(x);
  const goals = failing.filter(isGoal).map(x => x.replace(/^TipBoard\/(Policy)?Goals:theorem /, ''));
  const others = failing.filter(x => !isGoal(x));
  const killed = r.verdict === 'KILLED' && failing.length > 0;
  return `| ${id} | ${what} | \`${owner}\` | ${cell(goals)} | ${cell(others)} | ${killed ? 'killed' : r.verdict} |`;
});
const killed = [...rows.values()].filter(r => r.verdict === 'KILLED' && (r.failing ?? []).length > 0).length;
const status = rows.size === 0
  ? 'No run yet: every row is pending.'
  : `Ended by: the finite list of ${MUTANTS.length} edits was exhausted. Killed: ${killed} of the ${rows.size} edits run.`;
const retired = `## Retirements

The theorems of earlier designs of the tip board, retired when their subject left the model, each with its reason.

| retired declaration | reason |
|---|---|
| the date grammar, instant and comparison theorems, the update-order theorems | the tip board reads no date: the content is opaque |
| the asset-name prefix, the witness-record kind and its switch | the asset name is never read; a witness is listed with an ordinary tip |
| the deposit, its split on burn, the writer key and its signature, the board address, the odd-deposit refusal at deployment | a post pays a fee to the treasury, a tip lives in its holder's wallet and there is no holding script |
`;
writeFileSync(join(LEAN, LEDGER), `# Tip board mutant ledger

One single-edit mutant per guard of \`lean/TipBoard/Model.lean\` and of \`lean/TipBoard/Policy.lean\`. The run is
\`node lean/tip-board-mutants.mjs\` (inside \`nix develop\`) and this page is
\`node lean/tip-board-mutants-ledger.mjs <run logs>\`. The runner applies one edit at a time, builds
the model and the support module, elaborates \`TipBoard/Goals.lean\` (a mutant of the policy builds the policy and elaborates \`TipBoard/PolicyGoals.lean\`) and names each failing declaration
qualified by its file; the unedited tree is the control.

- A mutant is **killed** when at least one declaration fails to build, named by file and declaration.
  An edit that does not apply once, or a model that does not build, is not counted.
- The column "expected theorem" is the theorem the mutant is expected to redden; "guarantee that fails" is what
  the run observed in \`TipBoard/Goals.lean\` or \`TipBoard/PolicyGoals.lean\`; "other declaration" is a failing declaration of another
  module.
- ${status}
- Runner SHA-256: \`${hash('tip-board-mutants.mjs')}\`
- Model SHA-256 at this page: \`${hash('TipBoard/Model.lean')}\`
- Goals SHA-256 at this page: \`${hash('TipBoard/Goals.lean')}\`
- Policy SHA-256 at this page: \`${hash('TipBoard/Policy.lean')}\`
- Policy goals SHA-256 at this page: \`${hash('TipBoard/PolicyGoals.lean')}\`
- Reading the columns: a mutant that breaks only a lemma of the support module is killed, because that declaration no longer builds, while no statement of the goals module reddens (the statements are proved through those lemmas, and the run admits the broken lemma so that the goals module can be elaborated at all). Such a row says that the edit is caught by the proofs, not that a guarantee statement is false under it.
- Limits: a finite list of single edits; mutants of the proof lemmas, of the JSON driver and of the
  simulator are outside it (the simulator has its own controls in
  \`simulator/tip-board-*-gate.mjs --selftest\`). Equivalent mutants are possible.

| id | edit | expected theorem | guarantee that fails | other declaration | result |
|---|---|---|---|---|---|
${body.join('\n')}

${retired}`);
console.log(MUTANTS.length, killed);
