import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { parseChangeLines, parseReadLines } from './journey-lib.mjs';

const root = resolve(new URL('..', import.meta.url).pathname);
const identifier = 'EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2';
const fee = 1000000;
const usage = `usage:
  preprod-run.mjs devnet
  preprod-run.mjs preprod --first-vault F --first-passphrase-file F --second-vault F --second-passphrase-file F --koios-url URL [--koios-token-file F] [--dry]
the executables come from TIP_BOARD, SINGULAR and, for devnet, DEVNET`;

const need = (name) => {
  if (!process.env[name]) throw new Error(`${name} is not set\n${usage}`);
  return process.env[name];
};
const [mode, ...rest] = process.argv.slice(2);
const options = new Map();
for (let index = 0; index < rest.length; index += rest[index] === '--dry' ? 1 : 2) options.set(rest[index], rest[index] === '--dry' ? true : rest[index + 1]);
if (mode !== 'devnet' && mode !== 'preprod') throw new Error(usage);
const TIP_BOARD = need('TIP_BOARD');
const SINGULAR = need('SINGULAR');
const work = mkdtempSync(join(process.env.RUN_TMP ?? tmpdir(), 'pr-'));
let counter = 0;
const fresh = (name) => join(work, `${(counter += 1)}-${name}`);
const say = (line) => console.log(line);

function run(command, args, input) {
  const result = spawnSync(command, args, { input, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (result.error || result.status === null) throw new Error(`${command} ${args[0] ?? ''} did not run to an exit status: ${result.error ?? result.signal}`);
  return result;
}

const must = (what, result) => {
  if (result.status !== 0) throw new Error(`${what} failed: ${result.stderr.trim()}`);
  return result;
};

let devnet = null;
let devnetDirectory = null;
const wallets = {};
let provider;
let network;

if (mode === 'devnet') {
  const devnetPassphrase = 'a development passphrase\n';
  for (const name of ['first', 'second', 'third']) {
    const vault = join(work, `${name}.vault`);
    must(`wallet create ${name}`, run(SINGULAR, ['wallet', 'create', '--vault', vault, '--network-magic', '42', '--passphrase-fd', '0'], devnetPassphrase));
    const address = must(`wallet address ${name}`, run(SINGULAR, ['wallet', 'address', '--vault', vault, '--network-magic', '42', '--passphrase-fd', '0'], devnetPassphrase)).stdout.trim();
    wallets[name] = { vault, passphrase: devnetPassphrase, address };
  }
  devnetDirectory = mkdtempSync(join('/tmp', 'dn'));
  devnet = spawn(need('DEVNET'), ['--fund-address', `${wallets.first.address}:6:500000000`, '--fund-address', `${wallets.second.address}:1:5000000`], { env: { ...process.env, TMPDIR: devnetDirectory }, stdio: ['ignore', 'pipe', 'inherit'] });
  const settings = await new Promise((accept, reject) => {
    let buffer = '';
    const timer = setTimeout(() => reject(new Error('the devnet printed no settings within 900 seconds')), 900000);
    devnet.stdout.on('data', (chunk) => {
      buffer += chunk;
      const newline = buffer.indexOf('\n');
      if (newline >= 0) {
        clearTimeout(timer);
        accept(JSON.parse(buffer.slice(0, newline)));
      }
    });
    devnet.on('exit', (code) => reject(new Error(`the devnet exited with ${code} before its settings`)));
  });
  provider = ['--koios-url', settings.providerUrl, '--network-magic', String(settings.networkMagic), ...(settings.networkTimeDirectory ? ['--network-time', settings.networkTimeDirectory] : [])];
  network = `development chain, magic ${settings.networkMagic}`;
} else {
  for (const name of ['first', 'second']) {
    const vault = options.get(`--${name}-vault`);
    const passphraseFile = options.get(`--${name}-passphrase-file`);
    if (!vault || !passphraseFile) throw new Error(usage);
    const passphrase = readFileSync(passphraseFile, 'utf8');
    const address = must(`wallet address ${name}`, run(SINGULAR, ['wallet', 'address', '--vault', vault, '--network-magic', '1', '--passphrase-fd', '0'], passphrase)).stdout.trim();
    wallets[name] = { vault, passphrase, address };
  }
  if (!options.get('--koios-url')) throw new Error(usage);
  provider = ['--koios-url', options.get('--koios-url'), '--network-magic', '1', ...(options.has('--koios-token-file') ? ['--koios-token-file', options.get('--koios-token-file')] : [])];
  network = 'preprod, magic 1';
}

async function stopDevnet() {
  if (devnet && devnet.exitCode === null) {
    const exited = new Promise((accept) => devnet.on('exit', accept));
    devnet.kill('SIGTERM');
    await Promise.race([exited, new Promise((accept) => setTimeout(accept, 120000))]);
    if (devnet.exitCode === null) devnet.kill('SIGKILL');
  }
  if (devnetDirectory) rmSync(devnetDirectory, { recursive: true, force: true });
  rmSync(work, { recursive: true, force: true });
}

const heightOf = async (identity) => {
  const url = provider[1];
  const response = await fetch(`${url}/tx_info`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ _tx_hashes: [identity] }) });
  return (await response.json())[0].block_height;
};

const record = (url, date) => JSON.stringify({ target: identifier, url, date });
const read = () => must('read', run(TIP_BOARD, ['read', ...provider, '--fee', String(fee), '--about', identifier])).stdout;
const tipNamed = (marker) => parseReadLines(read()).find((row) => row.content.includes(marker));

function checked(bundle, what) {
  const checkResult = run(SINGULAR, ['bundle-check', bundle, ...provider]);
  const report = JSON.parse(checkResult.stdout || '{}');
  if (checkResult.status !== 0 || report.passed !== true) throw new Error(`${what}: the bundle check did not pass: ${checkResult.stderr.trim()}`);
  const details = Object.fromEntries(report.transactions[0].checks.map((check) => [check.check, check.detail]));
  return { identity: report.transactions[0].identity, fee: /fee (\d+) lovelace/.exec(details['minimum-fee'])[1], budget: /total memory (\d+) of \d+, steps (\d+) of/.exec(details['execution-budget']) };
}

let changesFrom = null;
async function step(what, wallet, build, expectation = 'submitted') {
  const bundle = fresh('bundle');
  const built = run(TIP_BOARD, [...build, ...provider, '--bundle', bundle]);
  if (built.status !== 0) {
    if (expectation === 'refused') {
      say(`${what}: refused by the tool: ${built.stderr.trim()}`);
      return { refusal: built.stderr.trim() };
    }
    throw new Error(`${what}: the tool refused: ${built.stderr.trim()}`);
  }
  if (expectation === 'refused') throw new Error(`${what}: the tool built a bundle that was expected to be refused`);
  const result = checked(bundle, what);
  say(`${what}: bundle ${result.identity}, fee ${result.fee} lovelace, execution units memory ${result.budget[1]} steps ${result.budget[2]}`);
  if (options.get('--dry') === true) return { ...result, dry: true };
  const witnesses = fresh('witnesses');
  const signed = run(SINGULAR, ['wallet', 'sign', bundle, '--vault', wallets[wallet].vault, '--passphrase-fd', '0', '--out', witnesses], wallets[wallet].passphrase);
  if (signed.status !== 0) throw new Error(`${what}: the vault could not sign: ${signed.stderr.trim()}`);
  must(`${what}: submit`, run(TIP_BOARD, ['submit', bundle, '--witnesses', witnesses, ...provider]));
  const height = await waitHeight(result.identity);
  say(`${what}: submitted, in block ${height}`);
  say(`read after ${what}:`);
  for (const line of read().split('\n').filter((line) => line.length > 0)) say(`  ${line}`);
  const since = changesFrom ?? height - 1;
  const changes = must('changes', run(TIP_BOARD, ['changes', ...provider, '--fee', String(fee), '--about', identifier, '--since', String(since)])).stdout;
  say(`changes after ${what} (since block ${since}):`);
  for (const line of changes.split('\n').filter((line) => line.length > 0)) say(`  ${line}`);
  if (!parseChangeLines(changes).some((change) => change.transaction === result.identity)) throw new Error(`${what}: changes does not list the transaction`);
  changesFrom ??= since;
  return { ...result, height };
}

async function waitHeight(identity) {
  for (let attempt = 0; attempt < 90; attempt += 1) {
    const height = await heightOf(identity).catch(() => null);
    if (height) return height;
    await new Promise((accept) => setTimeout(accept, 10000));
  }
  throw new Error(`transaction ${identity} is not in a block after 15 minutes`);
}

const contentFile = (text) => {
  const path = fresh('content');
  writeFileSync(path, text);
  return path;
};
const first = wallets.first.address;
const second = wallets.second.address;
const firstUrl = `http://5.161.69.25:5623/oobi/${identifier}/controller`;
const secondUrl = `http://51.161.130.60:5623/oobi/${identifier}/controller`;
const post = (url, date, holder) => ['post', '--fee', String(fee), '--about', identifier, '--output', `${holder}=${contentFile(record(url, date))}`, '--donation', String(fee), '--wallet-address', first];

try {
  say(`network: ${network}`);
  say(`first wallet ${first}`);
  say(`second wallet ${second}`);
  const policy = must('policy', run(TIP_BOARD, ['policy', '--fee', String(fee)])).stdout.split('\n')[0];
  say(`${policy} (fee ${fee})`);
  await step('post of the first tip', 'first', post(firstUrl, '2026-12-13T09:00:00.000000+00:00', first));
  if (options.get('--dry') === true) {
    say('dry run: nothing submitted');
  } else {
    await step('post of the second tip, held by the second wallet', 'first', post(secondUrl, '2026-12-13T09:05:00.000000+00:00', second));
    const firstTip = () => tipNamed(firstUrl)?.txin ?? (() => { throw new Error('the first tip is not on the board'); })();
    await step('edit of the first tip', 'first', ['edit', '--fee', String(fee), '--tip', firstTip(), '--content', contentFile(record(firstUrl, '2026-12-13T10:00:00.000000+00:00'))]);
    await step('hand-over of the second tip to the first wallet', 'second', ['hand-over', '--fee', String(fee), '--tip', tipNamed(secondUrl).txin, '--to', first]);
    await step('burn of the first tip', 'first', ['burn', '--fee', String(fee), '--tip', firstTip()]);
    if (mode === 'devnet') {
      const other = 'EAnotherIdentifierForTheUnfundedWallet__';
      const content = contentFile(JSON.stringify({ target: other, url: secondUrl, date: '2026-12-13T11:00:00.000000+00:00' }));
      const bundle = fresh('bundle');
      const posted = run(TIP_BOARD, ['post', ...provider, '--fee', String(fee), '--about', other, '--output', `${wallets.third.address}=${content}`, '--donation', String(fee), '--wallet-address', first, '--bundle', bundle]);
      must('post to the unfunded wallet', posted);
      const witnesses = fresh('witnesses');
      must('sign', run(SINGULAR, ['wallet', 'sign', bundle, '--vault', wallets.first.vault, '--passphrase-fd', '0', '--out', witnesses], wallets.first.passphrase));
      must('submit', run(TIP_BOARD, ['submit', bundle, '--witnesses', witnesses, ...provider]));
      await waitHeight(JSON.parse(readFileSync(bundle, 'utf8')).transactions[0].identity);
      const rows = parseReadLines(must('read', run(TIP_BOARD, ['read', ...provider, '--fee', String(fee), '--about', other])).stdout);
      const refused = run(TIP_BOARD, ['burn', ...provider, '--fee', String(fee), '--tip', rows[0].txin, '--bundle', fresh('bundle')]);
      say(`burn of a tip by a wallet that holds only that tip: exit ${refused.status}, ${refused.stderr.trim()}`);
      if (refused.status === 0) throw new Error('the tool built a burn for a wallet with no ada-only output');
    }
    const hunter = spawnSync(process.execPath, [join(root, 'scripts/hunter.mjs'), '--about', identifier, '--fee', String(fee), ...provider, '--tip-board', TIP_BOARD], { encoding: 'utf8' });
    say(`hunter: exit ${hunter.status}`);
    say(`  stdout: ${hunter.stdout.trim()}`);
    for (const line of hunter.stderr.split('\n').filter((line) => line.length > 0)) say(`  stderr: ${line}`);
    if (hunter.status !== 0 || hunter.stdout.trim() !== secondUrl) throw new Error('the hunter did not accept the identifier\'s OOBI');
  }
} finally {
  await stopDevnet();
}
