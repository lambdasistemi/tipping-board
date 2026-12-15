import { spawn, spawnSync } from 'node:child_process';
import { closeSync, mkdtempSync, openSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { fetchLog, hunt, readTips } from './hunter.mjs';
import { parseChangeLines, parseReadLines } from './journey-lib.mjs';

export const identifier = 'EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2';
export const fee = 1000000;
export const oobiUrls = {
  first: `http://5.161.69.25:5623/oobi/${identifier}/controller`,
  second: `http://51.161.130.60:5623/oobi/${identifier}/controller`,
};

const usage = `usage:
  preprod-run.mjs devnet
  preprod-run.mjs preprod --first-vault FILE --first-passphrase-file FILE --second-vault FILE --second-passphrase-file FILE --koios-url URL [--koios-token-file FILE] [--dry]
the executables come from TIP_BOARD, SINGULAR (the provider inspection of a bundle) and, for devnet, DEVNET`;

export function parseArguments(argv) {
  const [mode, ...rest] = argv;
  if (mode !== 'devnet' && mode !== 'preprod') throw new Error(usage);
  const valued = new Set(['--first-vault', '--first-passphrase-file', '--second-vault', '--second-passphrase-file', '--koios-url', '--koios-token-file']);
  const options = new Map();
  for (let index = 0; index < rest.length; ) {
    const name = rest[index];
    if (name === '--dry') {
      options.set(name, true);
      index += 1;
    } else if (!valued.has(name)) {
      throw new Error(`${name} is not an option\n${usage}`);
    } else {
      const value = rest[index + 1];
      if (value === undefined || value.startsWith('--')) throw new Error(`${name} needs a value\n${usage}`);
      options.set(name, value);
      index += 2;
    }
  }
  if (mode === 'devnet' && options.size > 0) throw new Error(`devnet takes no option\n${usage}`);
  if (mode === 'preprod') for (const required of ['--first-vault', '--first-passphrase-file', '--second-vault', '--second-passphrase-file', '--koios-url']) if (!options.has(required)) throw new Error(`${required} is missing\n${usage}`);
  return { mode, options };
}

function execute(command, args, stdinFile) {
  const descriptor = stdinFile === undefined ? 'ignore' : openSync(stdinFile, 'r');
  try {
    const result = spawnSync(command, args, { stdio: [descriptor, 'pipe', 'pipe'], encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    if (result.error || result.status === null) throw new Error(`${command} ${args[0] ?? ''} did not run to an exit status: ${result.error ?? result.signal}`);
    return result;
  } finally {
    if (typeof descriptor === 'number') closeSync(descriptor);
  }
}

const must = (what, result) => {
  if (result.status !== 0) throw new Error(`${what} failed: ${result.stderr.trim()} ${result.stdout.slice(0, 600)}`);
  return result;
};

export function createSession({ tipBoard, singular, provider, wallets, work, dry, say }) {
  let counter = 0;
  const fresh = (name) => join(work, `${(counter += 1)}-${name}`);
  const labelOf = new Map(Object.entries(wallets).map(([label, wallet]) => [wallet.address, label]));
  const contentFile = (text) => {
    const path = fresh('content');
    writeFileSync(path, text);
    return path;
  };
  const tool = (args) => execute(tipBoard, [...args, ...provider]);
  const wallet = (args, stdinFile) => execute(tipBoard, ['wallet', ...args], stdinFile);
  const board = (about) => parseReadLines(must('read', tool(['read', '--fee', String(fee), '--about', about])).stdout);

  const heightOf = async (identity) => {
    const response = await fetch(`${provider[1]}/tx_info`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ _tx_hashes: [identity] }) });
    return (await response.json())[0].block_height;
  };
  const waitHeight = async (identity) => {
    for (let attempt = 0; attempt < 90; attempt += 1) {
      const height = await heightOf(identity).catch(() => null);
      if (height) return height;
      await new Promise((accept) => setTimeout(accept, 10000));
    }
    throw new Error(`transaction ${identity} is not in a block after 15 minutes`);
  };

  const checked = (bundle, what) => {
    const offline = wallet(['bundle', 'check', bundle]);
    if (offline.status !== 0) throw new Error(`${what}: the offline bundle check did not pass: ${offline.stderr.trim()}`);
    // The provider inspection of the bundle (fee, script integrity, execution budget, collateral,
    // balance) is Singular's: neither signing nor submission, and not part of the wallet tree.
    const result = execute(singular, ['bundle-check', bundle, ...provider]);
    const report = JSON.parse(result.stdout || '{}');
    if (result.status !== 0 || report.passed !== true) throw new Error(`${what}: the bundle check did not pass: ${result.stderr.trim()}`);
    const details = Object.fromEntries(report.transactions[0].checks.map((check) => [check.check, check.detail]));
    const budget = /total memory (\d+) of \d+, steps (\d+) of/.exec(details['execution-budget']);
    return { identity: report.transactions[0].identity, fee: /fee (\d+) lovelace/.exec(details['minimum-fee'])[1], memory: budget[1], steps: budget[2] };
  };

  const taken = [];
  let firstHeight = null;
  const step = async (what, signer, build, { about = identifier, expectBoard } = {}) => {
    const bundle = fresh('bundle');
    const built = tool([...build, '--bundle', bundle]);
    if (built.status !== 0) throw new Error(`${what}: the tool refused: ${built.stderr.trim()}`);
    const result = checked(bundle, what);
    say(`${what}: bundle ${result.identity}, fee ${result.fee} lovelace, execution units memory ${result.memory} steps ${result.steps}`);
    if (dry) return { ...result, what, dry: true };
    const witnesses = fresh('witnesses');
    must(`${what}: sign`, wallet(['sign', bundle, '--signing-key-vault', wallets[signer].vault, '--passphrase-fd', '0', '--out', witnesses], wallets[signer].passphraseFile));
    must(`${what}: submit`, wallet(['submit', bundle, '--witnesses', witnesses, ...provider]));
    const height = await waitHeight(result.identity);
    firstHeight ??= height;
    taken.push({ about, identity: result.identity, kind: build[0] });
    say(`${what}: submitted, in block ${height}`);
    const rows = board(about);
    say(`read after ${what}:`);
    for (const row of rows) say(`  ${row.txin}\t${row.address}\t${row.content}`);
    const seen = rows.map((row) => `${labelOf.get(row.address) ?? row.address} ${row.content}`).sort();
    if (expectBoard && JSON.stringify(seen) !== JSON.stringify([...expectBoard].sort())) throw new Error(`${what}: the board is\n  ${seen.join('\n  ')}\nand should be\n  ${[...expectBoard].sort().join('\n  ')}`);
    const changes = parseChangeLines(must('changes', tool(['changes', '--fee', String(fee), '--about', about, '--since', String(firstHeight - 1)])).stdout);
    say(`changes after ${what}: ${changes.map((change) => `${change.height} ${change.kind} ${change.transaction}`).join('; ')}`);
    const listed = changes.map((change) => `${change.kind} ${change.transaction}`);
    const expected = taken.filter((entry) => entry.about === about).map((entry) => `${entry.kind} ${entry.identity}`);
    if (JSON.stringify(listed) !== JSON.stringify(expected)) throw new Error(`${what}: changes lists\n  ${listed.join('\n  ')}\nand should list\n  ${expected.join('\n  ')}`);
    return { ...result, what, height };
  };
  return { step, board, contentFile, tool, fresh, tipBoard, provider };
}

const record = (url, date) => JSON.stringify({ target: identifier, url, date });

export async function runSequence({ session, wallets, urls, say }) {
  const { step, board, contentFile } = session;
  const content = (url, date) => contentFile(record(url, date));
  const holds = (label, url, date) => `${label} ${record(url, date)}`;
  const firstDate = '2026-12-13T09:00:00.000000+00:00';
  const secondDate = '2026-12-13T09:05:00.000000+00:00';
  const editedDate = '2026-12-13T10:00:00.000000+00:00';
  const post = (url, date, holder) => ['post', '--fee', String(fee), '--about', identifier, '--output', `${wallets[holder].address}=${content(url, date)}`, '--donation', String(fee), '--wallet-address', wallets.first.address];
  const tipAt = (url) => {
    const row = board(identifier).find((candidate) => candidate.content.includes(url));
    if (!row) throw new Error(`the tip naming ${url} is not on the board`);
    return row.txin;
  };

  const steps = [];
  steps.push(await step('post of the first tip', 'first', post(urls.first, firstDate, 'first'), { expectBoard: [holds('first', urls.first, firstDate)] }));
  if (steps[0].dry) {
    say('dry run: nothing submitted');
    return { steps, accepted: null };
  }
  steps.push(await step('post of the second tip, held by the second wallet', 'first', post(urls.second, secondDate, 'second'), { expectBoard: [holds('first', urls.first, firstDate), holds('second', urls.second, secondDate)] }));
  steps.push(await step('edit of the first tip', 'first', ['edit', '--fee', String(fee), '--tip', tipAt(urls.first), '--content', content(urls.first, editedDate)], { expectBoard: [holds('first', urls.first, editedDate), holds('second', urls.second, secondDate)] }));
  steps.push(await step('hand-over of the second tip to the first wallet', 'second', ['hand-over', '--fee', String(fee), '--tip', tipAt(urls.second), '--to', wallets.first.address], { expectBoard: [holds('first', urls.first, editedDate), holds('first', urls.second, secondDate)] }));
  steps.push(await step('burn of the first tip', 'first', ['burn', '--fee', String(fee), '--tip', tipAt(urls.first)], { expectBoard: [holds('first', urls.second, secondDate)] }));

  const tips = readTips(session.tipBoard, session.provider, fee, identifier);
  const outcome = await hunt({ about: identifier, tips, fetchText: (url) => fetchLog(url, 20000) });
  say(`hunter: ${outcome.accepted === null ? 'accepted nothing' : `accepted ${outcome.accepted}`}`);
  for (const rejection of outcome.rejections) say(`  rejected ${rejection.txin} ${rejection.url ?? ''}: ${rejection.reason}`);
  if (outcome.accepted !== urls.second) throw new Error(`the hunter should accept ${urls.second} and accepted ${outcome.accepted}`);
  return { steps, accepted: outcome.accepted };
}

async function main(argv) {
  const { mode, options } = parseArguments(argv);
  const tipBoard = process.env.TIP_BOARD;
  const singular = process.env.SINGULAR;
  if (!tipBoard || !singular) throw new Error(`TIP_BOARD and SINGULAR must be set\n${usage}`);
  const work = mkdtempSync(join(process.env.RUN_TMP ?? tmpdir(), 'pr-'));
  const say = (line) => console.log(line);
  const wallets = {};
  let provider;
  let devnet = null;
  let devnetDirectory = null;
  try {
    if (mode === 'devnet') {
      if (!process.env.DEVNET) throw new Error(`DEVNET must be set\n${usage}`);
      const passphraseFile = join(work, 'development-passphrase');
      writeFileSync(passphraseFile, 'a development passphrase\n');
      for (const name of ['first', 'second', 'third']) {
        const vault = join(work, `${name}.vault`);
        must(`wallet create ${name}`, execute(tipBoard, ['wallet', 'create', '--out', vault, '--network-magic', '42', '--work-factor', '10', '--passphrase-fd', '0'], passphraseFile));
        const address = must(`wallet address ${name}`, execute(tipBoard, ['wallet', 'address', '--signing-key-vault', vault, '--network-magic', '42', '--passphrase-fd', '0'], passphraseFile)).stdout.trim();
        wallets[name] = { vault, passphraseFile, address };
      }
      devnetDirectory = mkdtempSync(join('/tmp', 'dn'));
      devnet = spawn(process.env.DEVNET, ['--fund-address', `${wallets.first.address}:6:500000000`, '--fund-address', `${wallets.second.address}:1:5000000`], { env: { ...process.env, TMPDIR: devnetDirectory }, stdio: ['ignore', 'pipe', 'inherit'] });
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
      say(`network: development chain, magic ${settings.networkMagic}`);
    } else {
      for (const name of ['first', 'second']) {
        const vault = options.get(`--${name}-vault`);
        const passphraseFile = options.get(`--${name}-passphrase-file`);
        const address = must(`wallet address ${name}`, execute(tipBoard, ['wallet', 'address', '--signing-key-vault', vault, '--network-magic', '1', '--passphrase-fd', '0'], passphraseFile)).stdout.trim();
        wallets[name] = { vault, passphraseFile, address };
      }
      provider = ['--koios-url', options.get('--koios-url'), '--network-magic', '1', ...(options.has('--koios-token-file') ? ['--koios-token-file', options.get('--koios-token-file')] : [])];
      say('network: preprod, magic 1');
    }
    say(`first wallet ${wallets.first.address}`);
    say(`second wallet ${wallets.second.address}`);
    say(`${must('policy', execute(tipBoard, ['policy', '--fee', String(fee)])).stdout.split('\n')[0]} (fee ${fee})`);
    const session = createSession({ tipBoard, singular, provider, wallets, work, dry: options.get('--dry') === true, say });
    await runSequence({ session, wallets, urls: oobiUrls, say });
    if (mode === 'devnet') {
      const other = 'EAnotherIdentifierForTheUnfundedWallet__';
      const content = session.contentFile(JSON.stringify({ target: other, url: oobiUrls.second, date: '2026-12-13T11:00:00.000000+00:00' }));
      await session.step('post to a wallet that holds no ada', 'first', ['post', '--fee', String(fee), '--about', other, '--output', `${wallets.third.address}=${content}`, '--donation', String(fee), '--wallet-address', wallets.first.address], { about: other });
      const row = session.board(other)[0];
      const refused = session.tool(['burn', '--fee', String(fee), '--tip', row.txin, '--bundle', session.fresh('bundle')]);
      say(`burn of a tip by a wallet that holds only that tip: exit ${refused.status}, ${refused.stderr.trim()}`);
      if (refused.status === 0) throw new Error('the tool built a burn for a wallet with no ada-only output');
    }
  } finally {
    if (devnet && devnet.exitCode === null) {
      const exited = new Promise((accept) => devnet.on('exit', accept));
      devnet.kill('SIGTERM');
      await Promise.race([exited, new Promise((accept) => setTimeout(accept, 120000))]);
      if (devnet.exitCode === null) devnet.kill('SIGKILL');
    }
    if (devnetDirectory) rmSync(devnetDirectory, { recursive: true, force: true });
    rmSync(work, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then(
    () => process.exit(0),
    (failure) => {
      console.error(failure.message);
      process.exit(1);
    },
  );
}
