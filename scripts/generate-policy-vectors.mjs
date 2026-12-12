#!/usr/bin/env node
import { readFileSync } from 'node:fs';

const POLICY = 'e1'.repeat(28);

const hex = text => Buffer.from(text, 'utf8').toString('hex');
const slug = text => text.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
const entries = mint => '[' + mint.map(e => `(#"${hex(e.name)}", ${e.quantity})`).join(', ') + ']';
const donation = d => (d === null ? 'None' : `Some(${d})`);

const input = JSON.parse(readFileSync(0, 'utf8'));
if (input.schema !== 'tip-board.policy-vectors' || input.version !== 1) {
  throw new Error('not a policy vectors document');
}

const cases = [
  ...input.stories.map(c => ({ ...c, group: 'story' })),
  ...input.grid.map(c => ({ ...c, group: 'grid' })),
];
const width = String(cases.length).length;
const names = new Set();
const tests = cases.map((c, i) => {
  const name = `${c.group}_${String(i + 1).padStart(width, '0')}_${c.group === 'story' ? slug(c.label) : 'case'}`;
  if (names.has(name)) throw new Error('duplicate test name ' + name);
  names.add(name);
  const verdict = `verdict(${c.fee}, ${entries(c.mint)}, ${donation(c.donation)})`;
  return `test ${name}() {\n  ${verdict} == ${c.accepted ? 'True' : 'False'}\n}\n`;
});

process.stdout.write(`use aiken/builtin
use aiken/collection/list
use cardano/assets.{PolicyId, Value, add, zero}
use cardano/transaction.{Transaction, placeholder}
use tip_asset

const policy: PolicyId =
  #"${POLICY}"

fn minted(mint: List<(ByteArray, Int)>) -> Value {
  list.foldl(
    mint,
    zero,
    fn(entry, total) {
      let (name, quantity) = entry
      add(total, policy, name, quantity)
    },
  )
}

fn verdict(fee: Int, mint: List<(ByteArray, Int)>, donation: Option<Int>) -> Bool {
  let transaction =
    Transaction { ..placeholder, mint: minted(mint), treasury_donation: donation }
  tip_asset.tip_asset.mint(fee, builtin.i_data(0), policy, transaction)
}

${tests.join('\n')}`);
