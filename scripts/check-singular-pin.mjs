import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const here = resolve(new URL('..', import.meta.url).pathname);
const root = process.env.PIN_ROOT ?? here;

function verdict(directory) {
  const project = readFileSync(join(directory, 'offchain/cabal.project'), 'utf8');
  const flake = readFileSync(join(directory, 'flake.nix'), 'utf8');
  const lock = JSON.parse(readFileSync(join(directory, 'flake.lock'), 'utf8'));
  const cabal = [...project.matchAll(/location: https:\/\/github.com\/lambdasistemi\/singular\n\s+tag: ([0-9a-f]{40})/g)].map((match) => match[1]);
  const nix = [...flake.matchAll(/github:lambdasistemi\/singular\/([0-9a-f]{40})/g)].map((match) => match[1]);
  const locked = lock.nodes[lock.nodes[lock.root].inputs.singular].locked.rev;
  const found = new Set([...cabal, ...nix, locked]);
  if (cabal.length !== 1 || nix.length !== 1 || found.size !== 1) return { ok: false, text: `PIN MISMATCH: cabal.project ${cabal.join(',') || 'none'}, flake.nix ${nix.join(',') || 'none'}, flake.lock ${locked}` };
  return { ok: true, text: `PIN AGREE: Singular ${locked} in cabal.project, flake.nix and flake.lock` };
}

if (process.argv.includes('--selftest')) {
  const scratch = mkdtempSync(join(tmpdir(), 'pin-'));
  mkdirSync(join(scratch, 'offchain'));
  cpSync(join(here, 'flake.nix'), join(scratch, 'flake.nix'));
  cpSync(join(here, 'flake.lock'), join(scratch, 'flake.lock'));
  const project = readFileSync(join(here, 'offchain/cabal.project'), 'utf8');
  const tag = verdict(here).text.match(/Singular ([0-9a-f]{40})/)[1];
  writeFileSync(join(scratch, 'offchain/cabal.project'), project.replace(tag, `${'0'.repeat(40)}`));
  const refused = spawnSync(process.execPath, [join(here, 'scripts/check-singular-pin.mjs')], { env: { ...process.env, PIN_ROOT: scratch }, encoding: 'utf8' });
  rmSync(scratch, { recursive: true, force: true });
  if (refused.status !== 1 || !refused.stdout.includes('PIN MISMATCH')) {
    console.log('PIN SELFTEST FAIL: a changed tag was not refused');
    process.exit(1);
  }
  console.log('PIN SELFTEST PASS: a changed tag in cabal.project is refused');
  process.exit(0);
}

const result = verdict(root);
console.log(result.text);
process.exit(result.ok ? 0 : 1);
