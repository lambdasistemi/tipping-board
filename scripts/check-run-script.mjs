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

const report = '{"passed":true,"transactions":[{"identity":"aaaa","checks":[{"check":"minimum-fee","detail":"fee 200000 lovelace, minimum 200000 lovelace"},{"check":"execution-budget","detail":"1 redeemer(s), 0 with the placeholder budget; total memory 1 of 2, steps 3 of 4"}]}]}';
const fakeSingular = executable(
  'singular',
  `echo "singular $1 $2" >> ${log}
case "$1 $2" in
  "wallet address")
    vault=""; while [ $# -gt 0 ]; do [ "$1" = "--vault" ] && vault="$2"; shift; done
    echo "stdin $(readlink /proc/$$/fd/0)" >> ${log}
    echo "addr_test1$(basename "$vault")" ;;
  "wallet sign") echo "SIGN" >> ${log} ;;
  bundle-check*) echo '${report}' ;;
esac`,
);
const fakeTipBoard = executable(
  'tip-board',
  `echo "tip-board $1" >> ${log}
case "$1" in
  policy) echo "policy-id 00" ;;
  submit) echo "SUBMIT" >> ${log} ;;
  post) while [ $# -gt 0 ]; do [ "$1" = "--bundle" ] && echo "{}" > "$2"; shift; done ;;
esac`,
);
const first = join(scratch, 'first-passphrase');
const second = join(scratch, 'second-passphrase');
writeFileSync(first, 'not a real passphrase 1\n');
writeFileSync(second, 'not a real passphrase 2\n');

const valid = ['preprod', '--first-vault', 'first.vault', '--first-passphrase-file', first, '--second-vault', 'second.vault', '--second-passphrase-file', second, '--koios-url', 'http://127.0.0.1:1/api/v1'];

const play = (script, args) => {
  rmSync(log, { force: true });
  const result = spawnSync(process.execPath, [script, ...args], { encoding: 'utf8', env: { PATH: process.env.PATH, TIP_BOARD: fakeTipBoard, SINGULAR: fakeSingular, RUN_TMP: scratch }, timeout: 8000 });
  const calls = existsSync(log) ? readFileSync(log, 'utf8') : '';
  return { status: result.status, stderr: result.stderr, stdout: result.stdout, calls };
};

const cases = [
  ['a dry request builds and checks the first post and signs and submits nothing', [...valid, '--dry'], (r) => r.status === 0 && r.calls.includes('tip-board post') && r.calls.includes('singular bundle-check') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, calls ${JSON.stringify(r.calls)}`],
  ['the passphrase reaches the signer as the file itself, not as a pipe', [...valid, '--dry'], (r) => (r.calls.includes(`stdin ${first}`) && r.calls.includes(`stdin ${second}`) ? null : `calls ${JSON.stringify(r.calls)}`)],
  ['a stray separator before --dry is refused and nothing runs', [...valid, '--', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('-- is not an option') && !r.calls.includes('SIGN') && !r.calls.includes('SUBMIT') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['an unknown option with a value before --dry is refused', [...valid, '--bogus', 'x', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('--bogus is not an option') && !r.calls.includes('SIGN') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['an option with no value is refused', [...valid.slice(0, -1)], (r) => (r.status !== 0 && r.stderr.includes('needs a value') ? null : `exit ${r.status}, ${r.stderr.trim()}`)],
  ['an option whose value is another option is refused, so --dry is not swallowed', [...valid.slice(0, -1), '--koios-url', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('needs a value') && !r.calls.includes('SIGN') ? null : `exit ${r.status}, ${r.stderr.trim()}, calls ${JSON.stringify(r.calls)}`)],
  ['a missing required option is refused', ['preprod', '--dry'], (r) => (r.status !== 0 && r.stderr.includes('is missing') ? null : `exit ${r.status}, ${r.stderr.trim()}`)],
];

const failures = [];
const judge = (script) => cases.flatMap(([name, args, check]) => {
  const outcome = check(play(script, args));
  return outcome === null ? [] : [`${name}: ${outcome}`];
});

const mutants = [
  ['accepts an option it does not know', '!valued.has(name)', 'false'],
  ['takes an option as the value of the one before it', 'value === undefined || value.startsWith(\'--\')', 'value === undefined'],
  ['hands the passphrase to the signer as text held by the script', "stdio: [descriptor, 'pipe', 'pipe']", "input: readFileSync(stdinFile), stdio: ['pipe', 'pipe', 'pipe']"],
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
