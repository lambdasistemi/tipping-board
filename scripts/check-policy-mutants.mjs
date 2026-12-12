#!/usr/bin/env node
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const project = process.argv[2];
if (!project) throw new Error('usage: check-policy-mutants.mjs <staged onchain project>');

const LIB = 'lib/tip_policy.ak';
const VALIDATOR = 'validators/tip_asset.ak';

export const MUTANTS = [
  ['M-01', 'a donation equal to the fee is refused', LIB, 'fee * units <= option.or_else(donation, 0)', 'fee * units < option.or_else(donation, 0)'],
  ['M-02', 'burned units are counted as units minted', LIB, '      } else {\n        total\n      }', '      } else {\n        total - quantity\n      }'],
  ['M-03', 'the donation is ignored', LIB, 'fee * units <= option.or_else(donation, 0)', 'fee * units <= fee * units + option.or_else(donation, 0)'],
  ['M-04', 'the fee is charged once per transaction', LIB, 'fee * units <= option.or_else(donation, 0)', 'fee <= option.or_else(donation, 0)'],
  ['M-05', 'an entry of several units counts as one unit', LIB, 'total + quantity', 'total + 1'],
  ['M-06', 'a missing donation counts as one fee', LIB, 'option.or_else(donation, 0)', 'option.or_else(donation, fee)'],
  ['M-07', 'units under an empty asset name are not counted', LIB, 'fn(_name, quantity, total) {\n      if quantity > 0 {', 'fn(name, quantity, total) {\n      if quantity > 0 && name != "" {'],
  ['M-08', 'units burned offset units minted', LIB, '      if quantity > 0 {', '      if True {'],
  ['M-09', 'the validator reads no donation', VALIDATOR, '      self.treasury_donation,', '      Some(0),'],
  ['M-10', 'the validator reads the units of another policy', VALIDATOR, 'tokens(self.mint, policy_id)', 'tokens(self.mint, #"0202020202020202020202020202020202020202020202020202020202")'],
];

const check = dir => {
  const run = spawnSync('script', ['-qec', 'aiken check', '/dev/null'], {
    cwd: dir,
    encoding: 'utf8',
    env: { ...process.env, NO_COLOR: '1' },
    input: '',
    maxBuffer: 256 * 1024 * 1024,
  });
  const text = (run.stdout ?? '') + (run.stderr ?? '');
  const failed = [...text.matchAll(/FAIL[^\n]*? ([a-z0-9_]+)\s*$/gm)].map(m => m[1]);
  return { status: run.status, text, failed };
};

const scratch = mkdtempSync(join(tmpdir(), 'policy-mutants-'));
let problems = 0;
try {
  const control = check(project);
  if (control.status !== 0) {
    console.error(control.text);
    throw new Error('the unedited policy does not pass its own checks');
  }
  console.log('control: pass');
  for (const [id, what, file, needle, replacement] of MUTANTS) {
    const original = readFileSync(join(project, file), 'utf8');
    const count = original.split(needle).length - 1;
    if (count !== 1) {
      console.error(`${id}: the edit applies ${count} times`);
      problems++;
      continue;
    }
    const copy = join(scratch, id);
    cpSync(project, copy, { recursive: true });
    writeFileSync(join(copy, file), original.replace(needle, () => replacement));
    const result = check(copy);
    if (result.status === 0 || result.failed.length === 0) {
      console.error(`${id} SURVIVED (${what}); status ${result.status}, failing tests ${result.failed.length}`);
      console.error(result.text.slice(-1200));
      problems++;
    } else {
      console.log(`${id} killed by ${result.failed.length} tests (${what})`);
    }
    rmSync(copy, { recursive: true, force: true });
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
if (problems > 0) {
  console.error(problems + ' mutant problems');
  process.exit(1);
}
console.log('every mutant of the policy is killed by a failing test: ' + MUTANTS.length);
