import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join, resolve } from 'node:path';

// usage: check-version.mjs TIP_BOARD CWT BOARD_COMMIT
// The packaged tip board states the release and the commit it was built from and
// the release and the commit of the wallet library it embeds, wherever it states a
// version, and states exactly that. Every expected value is read from where it is
// produced: the board's release from the release manifest, the library's commit
// from the pin of cabal.project, the library's release from the cwt built from that
// pin, the board's commit from the build that stamped it. Only the way they are put
// together is this program's: RELEASE-commit-COMMIT-wallet-RELEASE-commit-COMMIT.
const root = resolve(new URL('..', import.meta.url).pathname);
// usage: check-version.mjs --selftest
// The check refuses what it must: a release that only starts like the right one, a
// missing reference, and a version stated in one place and not the other.
if (process.argv[2] === '--selftest') {
  const { chmodSync, mkdtempSync, rmSync, writeFileSync } = await import('node:fs');
  const { tmpdir } = await import('node:os');
  const scratch = mkdtempSync(join(tmpdir(), 'cv-'));
  const program = (name, text) => {
    const path = join(scratch, name);
    writeFileSync(path, `#!/usr/bin/env bash\n${text}\n`);
    chmodSync(path, 0o755);
    return path;
  };
  const manifest = JSON.parse(readFileSync(join(root, '.release-please-manifest.json'), 'utf8'))['.'];
  const pin = /location: https:\/\/github.com\/lambdasistemi\/cardano-wallet-tools\n\s+tag: ([0-9a-f]{40})/.exec(readFileSync(join(root, 'offchain/cabal.project'), 'utf8'))[1];
  const commit = 'abcdef0';
  const good = `${manifest}-commit-${commit}-wallet-0.2.0-commit-${pin}`;
  let made = 0;
  const board = (version, row = version) => program(`tb-${(made += 1)}`, `case "$1" in --version) echo "tip-board ${version}" ;; --help) echo "Usage: tip-board COMMAND"; echo "  Output version information: ${row}" ;; esac`);
  const reference = program('cwt-ok', 'echo "cwt 0.2.0-commit-unknown"');
  const silent = program('cwt-silent', 'exit 0');
  const failing = program('cwt-failing', 'echo "cwt 0.2.0-commit-unknown"; exit 3');
  const attempt = (tb, cw) => spawnSync(process.execPath, [new URL(import.meta.url).pathname, tb, cw, commit], { encoding: 'utf8' });
  const cases = [
    ['the right version passes', board(good), reference, 0],
    ['a release that only starts like the board release is refused', board(good.replace(`${manifest}-`, `${manifest}1-`)), reference, 1],
    ['a wallet release that only starts like the library release is refused', board(good.replace('wallet-0.2.0', 'wallet-0.2.01')), reference, 1],
    ['a version missing from the overview is refused', board(good, 'unknown'), reference, 1],
    ['a reference that prints nothing is refused', board(good), silent, 1],
    ['a reference that fails is refused', board(good), failing, 1],
    ['an unstamped board is refused', board(good.replace(commit, 'unknown')), reference, 1],
  ];
  const problems = cases.flatMap(([name, tb, cw, status]) => {
    const result = attempt(tb, cw);
    return result.status === status ? [] : [`${name}: exit ${result.status}, expected ${status}: ${result.stdout}${result.stderr}`];
  });
  rmSync(scratch, { recursive: true, force: true });
  if (problems.length > 0) {
    for (const problem of problems) console.log(`VERSION SELFTEST FAIL: ${problem}`);
    process.exit(1);
  }
  console.log(`VERSION SELFTEST PASS: ${cases.length} cases`);
  process.exit(0);
}

const [tipBoard, cwt, boardCommit] = process.argv.slice(2);
if (!tipBoard || !cwt || !boardCommit) {
  console.error('usage: check-version.mjs TIP_BOARD CWT BOARD_COMMIT');
  process.exit(2);
}

const boardRelease = JSON.parse(readFileSync(join(root, '.release-please-manifest.json'), 'utf8'))['.'];
const walletCommit = /location: https:\/\/github.com\/lambdasistemi\/cardano-wallet-tools\n\s+tag: ([0-9a-f]{40})/.exec(readFileSync(join(root, 'offchain/cabal.project'), 'utf8'))?.[1];
if (!/^\d+\.\d+\.\d+$/.test(boardRelease ?? '') || !walletCommit) {
  console.error('the board release or the wallet library pin could not be read');
  process.exit(2);
}

const run = (program, args) => {
  const result = spawnSync(program, args, { encoding: 'utf8' });
  if (result.error || result.status === null) throw new Error(`${program} ${args.join(' ')} did not run: ${result.error ?? result.signal}`);
  return result;
};

const failures = [];

// the reference: the release the wallet library states, from the cwt of the same pin
const reference = run(cwt, ['--version']);
const referenceWords = reference.stdout.trim().split(/\s+/);
const walletRelease = /^(\d+\.\d+\.\d+)-commit-\S+$/.exec(referenceWords[1] ?? '')?.[1];
if (reference.status !== 0 || referenceWords[0] !== 'cwt' || referenceWords.length !== 2 || !walletRelease) {
  failures.push(`the reference cwt gave no release: exit ${reference.status}, ${JSON.stringify(reference.stdout)}`);
}
if (!/^[0-9a-f]{7,40}(-dirty)?$/.test(boardCommit)) failures.push(`the commit the board was built from is not a commit: ${boardCommit}`);

const expected = `${boardRelease}-commit-${boardCommit}-wallet-${walletRelease}-commit-${walletCommit}`;

if (failures.length === 0) {
  const version = run(tipBoard, ['--version']);
  const words = version.stdout.trim().split(/\s+/);
  if (version.status !== 0 || words.length !== 2 || words[0] !== 'tip-board' || words[1] !== expected) {
    failures.push(`--version: expected "tip-board ${expected}", got exit ${version.status} ${JSON.stringify(version.stdout)}`);
  }
  const help = run(tipBoard, ['--help']);
  const rows = help.stdout.split('\n').filter((line) => line.includes('Output version information'));
  if (help.status !== 0 || rows.length !== 1 || rows[0].trim() !== `Output version information: ${expected}`) {
    failures.push(`the version row of --help: expected "Output version information: ${expected}", got exit ${help.status} ${JSON.stringify(rows)}`);
  }
}

if (failures.length > 0) {
  for (const failure of failures) console.log(`VERSION FAIL: ${failure}`);
  process.exit(1);
}
console.log(`VERSION PASS: tip-board ${expected}`);
