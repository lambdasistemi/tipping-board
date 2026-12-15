import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const root = resolve(new URL('..', import.meta.url).pathname);
const source = readFileSync(join(root, 'scripts/preprod-run.mjs'), 'utf8');
const scratch = mkdtempSync(join(tmpdir(), 'rs-'));
const log = join(scratch, 'calls.log');

const executable = (name, text) => {
  const path = join(scratch, name);
  writeFileSync(path, `#!/usr/bin/env bash\n${text}\n`);
  chmodSync(path, 0o755);
  return path;
};

const check = (name, detail) => `{"check":"${name}","detail":"${detail}"}`;
const report = (passed, fee, budget) => `{"passed":${passed},"transactions":[{"identity":"aaaa","checks":[${check('minimum-fee', fee)},${check('execution-budget', budget)}]}]}`;
const passing = report(true, 'fee 200000 lovelace, minimum 200000 lovelace', '1 redeemer(s), 0 with the placeholder budget; total memory 1 of 2, steps 3 of 4');
const belowMinimum = report(false, 'fee 100000 lovelace, minimum 200000 lovelace', '1 redeemer(s), 0 with the placeholder budget; total memory 1 of 2, steps 3 of 4');
const placeholder = report(false, 'fee 200000 lovelace, minimum 200000 lovelace', '1 redeemer(s), 1 with the placeholder budget; total memory 1 of 2, steps 3 of 4');
const overLimit = report(false, 'fee 200000 lovelace, minimum 200000 lovelace', '1 redeemer(s), 0 with the placeholder budget; total memory 9 of 2, steps 3 of 4');
// what the provider inspection answers, by the INSPECTION variable: the three refusals end with
// status 1 as Singular's does; a report that did not pass is refused whatever the status says
const fakeSingular = executable(
  'singular',
  `echo "singular $1 $2" >> ${log}
case "$1" in
  bundle-check)
    case "$INSPECTION" in
      below-minimum) echo '${belowMinimum}'; exit 1 ;;
      placeholder) echo '${placeholder}'; exit 1 ;;
      over-limit) echo '${overLimit}'; exit 1 ;;
      unpassed-with-status-zero) echo '${belowMinimum}' ;;
      *) echo '${passing}' ;;
    esac ;;
esac`,
);
const fakeTipBoard = executable(
  'tip-board',
  `first="$1"; second="$2"
echo "tip-board $1 $2 $3" >> ${log}
case "$first $second" in
  "wallet address")
    vault=""; while [ $# -gt 0 ]; do [ "$1" = "--signing-key-vault" ] && vault="$2"; shift; done
    echo "stdin $(readlink /proc/$$/fd/0)" >> ${log}
    echo "addr_test1$(basename "$vault")" ;;
  "wallet sign") echo "SIGN" >> ${log} ;;
  "wallet submit") echo "SUBMIT" >> ${log} ;;
  "wallet bundle") echo "ok: transactions=1 signers=1 networkMagic=42" ;;
  "policy "*) echo "policy-id 00" ;;
  "post "*) while [ $# -gt 0 ]; do [ "$1" = "--bundle" ] && echo '{"transactions":[{"identity":"aaaa"}]}' > "$2"; shift; done ;;
esac`,
);
const first = join(scratch, 'first-passphrase');
const second = join(scratch, 'second-passphrase');
writeFileSync(first, 'not a real passphrase 1\n');
writeFileSync(second, 'not a real passphrase 2\n');

const valid = ['preprod', '--first-vault', 'first.vault', '--first-passphrase-file', first, '--second-vault', 'second.vault', '--second-passphrase-file', second, '--koios-url', 'http://127.0.0.1:1/api/v1'];

const play = (script, args, inspection = 'pass') => {
  rmSync(log, { force: true });
  const result = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8', env: { PATH: process.env.PATH, TIP_BOARD: fakeTipBoard, SINGULAR: fakeSingular, INSPECTION: inspection, RUN_TMP: scratch }, timeout: 8000 });
  const calls = existsSync(log) ? readFileSync(log, 'utf8') : '';
  return { status: result.status, stderr: result.stderr, stdout: result.stdout, calls };
};

const cases = [
  ['a dry request builds and checks the first post and signs and submits nothing', [...valid, '--dry'], (r) => r.status === 0 && r.calls.includes('tip-board post') && r.calls.includes('tip-board wallet bundle check') && r.calls.includes('singular bundle-check') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, calls ${JSON.stringify(r.calls)}`],
  ['the passphrase reaches the signer as the file itself, not as a pipe', [...valid, '--dry'], (r) => (r.calls.includes(`stdin ${first}`) && r.calls.includes(`stdin ${second}`) ? null : `calls ${JSON.stringify(r.calls)}`)],
  ['a stray separator before --dry is refused and nothing runs', [...valid, '--', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('-- is not an option') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['an unknown option with a value before --dry is refused', [...valid, '--bogus', 'x', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('--bogus is not an option') && !r.calls.includes('SIGN') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['an option with no value is refused', [...valid.slice(0, -1)], (r) => (r.status !== 0 && r.stderr.includes('needs a value') ? null : `exit ${r.status}, ${r.stderr.trim()}`)],
  ['an option whose value is another option is refused, so --dry is not swallowed', [...valid.slice(0, -1), '--koios-url', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('needs a value') && !r.calls.includes('SIGN') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['a missing required option is refused', ['preprod', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('is missing') ? null : `exit ${r.status}, ${r.stderr.trim()}`)],
  ['the provider inspection reports the fee and the execution units of the bundle', [...valid, '--dry'], (r) => (r.stdout.includes('fee 200000 lovelace') && r.stdout.includes('execution units memory 1 steps 3') ? null : `stdout ${JSON.stringify(r.stdout)}`)],
  ...[
    ['a fee below the minimum', 'below-minimum'],
    ['a placeholder execution budget', 'placeholder'],
    ['an execution budget over the limit', 'over-limit'],
    ['a report that did not pass whatever the status says', 'unpassed-with-status-zero'],
  ].flatMap(([what, inspection]) => [
    [`a dry request is refused for ${what}`, [...valid, '--dry'], (r) => (r.status !== 0 && r.stderr.includes('did not pass') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`), inspection],
    [`a live request is refused for ${what} before anything is signed`, valid, (r) => (r.status !== 0 && r.stderr.includes('did not pass') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`), inspection],
  ]),
];

const failures = [];
const judge = (script) => cases.flatMap(([name, args, check, inspection]) => {
  const outcome = check(play(script, args, inspection));
  return outcome === null ? [] : [`${name}: ${outcome}`];
});

const mutants = [
  ['accepts an option it does not know', '!valued.has(name)', 'false'],
  ['takes an option as the value of the one before it', 'value === undefined || value.startsWith(\'--\')', 'value === undefined'],
  ['hands the passphrase to the signer as text held by the script', "stdio: [descriptor, 'pipe', 'pipe']", "input: readFileSync(stdinFile), stdio: ['pipe', 'pipe', 'pipe']"],
  ['accepts a report that did not pass', 'result.status !== 0 || report.passed !== true', 'false'],
  ['signs although the request is dry', 'if (dry) return { ...result, what, dry: true };', 'if (false) return { ...result, what, dry: true };'],
];

const library = pathToFileURL(join(root, 'scripts')).href;
try {
  for (const problem of judge(join(root, 'scripts/preprod-run.mjs'))) failures.push(`the script itself: ${problem}`);
  for (const [name, from, to] of mutants) {
    const occurrences = source.split(from).length - 1;
    if (occurrences !== 1) {
      failures.push(`mutant "${name}": its text occurs ${occurrences} times in the script, not once`);
      continue;
    }
    const path = join(scratch, 'mutant.mjs');
    writeFileSync(path, source.replace(from, () => to).replace(/from '\.\/([a-z-]+\.mjs)'/g, (_, file) => `from '${library}/${file}'`));
    const caught = judge(path);
    if (caught.length === 0) failures.push(`mutant "${name}" survives every case`);
    else console.log(`killed: ${name} (${caught[0].slice(0, 120)})`);
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

if (failures.length > 0) {
  for (const failure of failures) console.error(`RUN SCRIPT CHECK FAIL: ${failure}`);
  process.exit(1);
}
console.log(`RUN SCRIPT CHECK PASS: ${cases.length} cases hold on the script and ${mutants.length} mutants are each killed`);
