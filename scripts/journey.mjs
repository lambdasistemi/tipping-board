import { spawn, spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createSession, identifier as runIdentifier, runSequence } from './preprod-run.mjs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { compareBoards, kindOfMove, nameOf, nodeRefusalOf, nodeRefusalSelftest, parseChangeLines, parseReadLines, selftest } from './journey-lib.mjs';

const hunterWallet = 'hunter-poster';
const sendRecipient = 'send-recipient';
const runWallets = ['run-first', 'run-second'];
const root = resolve(new URL('..', import.meta.url).pathname);
const corpusPath = process.env.CORPUS ?? join(root, 'simulator/tip-board-corpus.json');
const corpus = JSON.parse(readFileSync(corpusPath, 'utf8'));

if (process.argv.includes('--selftest')) {
  const report = selftest(corpus);
  report.problems.push(...nodeRefusalSelftest());
  if (report.problems.length > 0) {
    for (const problem of report.problems) console.error(`SELFTEST FAIL: ${problem}`);
    process.exit(1);
  }
  console.log(`SELFTEST PASS: ${report.identical} boards compared equal to themselves, ${report.mutated} mutated reads all detected, ${report.multi} boards with several tips`);
  process.exit(0);
}

const need = (name) => {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
};
const TIP_BOARD = need('TIP_BOARD');
const SINGULAR = need('SINGULAR'); // the provider inspection of a bundle only; the wallet commands are the tip board's
const FIXTURE = need('TIP_BOARD_FIXTURE');
const DEVNET = need('DEVNET');
const journeyCorpus = JSON.parse(readFileSync(need('JOURNEY_CORPUS'), 'utf8'));
const only = process.env.ONLY ? process.env.ONLY.split(',') : null;
const passphrase = 'a development passphrase\n';
const work = mkdtempSync(join(process.env.JOURNEY_TMP ?? tmpdir(), 'tb-'));
const failures = [];
let counter = 0;
const fresh = (name) => join(work, `${(counter += 1)}-${name}`);
const log = (line) => console.log(line);
const fail = (line) => {
  failures.push(line);
  console.log(`FAIL: ${line}`);
};

const wallet = (args, input) => run(TIP_BOARD, ['wallet', ...args], input);

function run(command, args, input, env) {
  const result = spawnSync(command, args, { input, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, ...(env ? { env: { ...process.env, ...env } } : {}) });
  if (result.error || result.status === null) throw new Error(`${command} ${args[0] ?? ''} did not run to an exit status: ${result.error ?? result.signal}`);
  return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}

const withTables = (source, story, cells, slug) => ({ slug, source, cells, fee: source.switches[story.cells[0].p].fee });
const plays = [];
for (const [source, stories] of [
  [corpus, corpus.stories],
  [journeyCorpus, journeyCorpus.stories],
]) {
  for (const story of stories) {
    plays.push(withTables(source, story, story.cells, story.slug));
    for (const fork of story.forks ?? []) plays.push(withTables(source, story, [...story.cells.slice(0, fork.at), ...fork.cells], `${story.slug}--${fork.id}`));
  }
}
const expressible = (play) =>
  play.cells.every((cell) => cell.m.kind !== 'post' || (cell.m.outs.length > 0 && new Set(cell.m.outs.map((out) => out.name)).size === 1));
const selected = plays.filter((play) => expressible(play) && (!only || only.includes(play.slug)));
const skipped = plays.filter((play) => !expressible(play)).map((play) => play.slug);
log(`playing ${selected.length} stories and forks; not expressible as one command per move: ${skipped.join(', ')}`);

const labels = new Set();
for (const play of plays.filter(expressible)) {
  for (const cell of play.cells) {
    if (cell.m.outs) for (const out of cell.m.outs) labels.add(out.holder);
    if (cell.m.holder) labels.add(cell.m.holder);
    for (const label of play.source.evidences[cell.e].authorizes) labels.add(label);
  }
}
labels.add(hunterWallet);
labels.add(sendRecipient);
for (const label of runWallets) labels.add(label);
const magic = 42;
const wallets = new Map();
for (const label of labels) {
  const vault = join(work, `${label.slice(0, 8)}.vault`);
  const created = wallet(['create', '--out', vault, '--network-magic', String(magic), '--work-factor', '10', '--passphrase-fd', '0'], passphrase);
  if (created.status !== 0) throw new Error(`wallet create: ${created.stderr}`);
  const shown = wallet(['address', '--signing-key-vault', vault, '--network-magic', String(magic), '--passphrase-fd', '0'], passphrase);
  if (shown.status !== 0) throw new Error(`wallet address: ${shown.stderr}`);
  if (shown.stdout.trim() !== created.stdout.trim()) throw new Error(`wallet create printed ${created.stdout.trim()} and wallet address ${shown.stdout.trim()}`);
  wallets.set(label, { vault, address: shown.stdout.trim() });
}
const labelOfAddress = new Map([...wallets].map(([label, wallet]) => [wallet.address, label]));
const addressOf = (label) => wallets.get(label).address;

const devnetTmp = mkdtempSync(join('/tmp', 'dn'));
const devnet = spawn(DEVNET, [...wallets.values()].flatMap((wallet) => ['--fund-address', `${wallet.address}:6:500000000`]), { env: { ...process.env, TMPDIR: devnetTmp }, stdio: ['ignore', 'pipe', 'inherit'] });
let devnetExited = false;
const devnetExit = new Promise((accept) =>
  devnet.on('exit', (code, signal) => {
    devnetExited = true;
    accept({ code, signal });
  }),
);
process.on('exit', () => {
  if (!devnetExited) devnet.kill('SIGKILL');
  rmSync(devnetTmp, { recursive: true, force: true });
});
async function shutdown() {
  if (!devnetExited) {
    devnet.kill('SIGTERM');
    const bound = new Promise((accept) => setTimeout(() => accept('late'), 120000));
    if ((await Promise.race([devnetExit, bound])) === 'late') {
      fail('the devnet did not shut down within 120 seconds of SIGTERM');
      devnet.kill('SIGKILL');
      await devnetExit;
    }
  }
  rmSync(devnetTmp, { recursive: true, force: true });
}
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
  devnetExit.then(({ code }) => reject(new Error(`the devnet exited with ${code} before its settings`)));
}).catch(async (failure) => {
  await shutdown();
  throw failure;
});

const provider = ['--koios-url', settings.providerUrl, '--network-magic', String(settings.networkMagic), ...(settings.networkTimeDirectory ? ['--network-time', settings.networkTimeDirectory] : [])];
log(`devnet at ${settings.providerUrl}, magic ${settings.networkMagic}`);

const bundleIdentity = (path) => JSON.parse(readFileSync(path, 'utf8')).transactions[0].identity;

async function heightOf(identity) {
  const response = await fetch(`${settings.providerUrl}/tx_info`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ _tx_hashes: [identity] }) });
  const rows = await response.json();
  return rows[0].block_height;
}

function sign(bundle, label) {
  const out = fresh('witnesses');
  const result = wallet(['sign', bundle, '--signing-key-vault', wallets.get(label).vault, '--passphrase-fd', '0', '--out', out], passphrase);
  return { ...result, out };
}

function inspect(bundle, name) {
  const result = wallet(['bundle', 'check', bundle]);
  if (result.status !== 0) fail(`${name}: the wallet's bundle check refused the bundle: ${result.stderr.trim().split('\n').slice(-3).join(' | ')}`);
  const inspected = run(SINGULAR, ['bundle-check', bundle, ...provider]);
  if (inspected.status !== 0) fail(`${name}: Singular's provider inspection refused the bundle: ${inspected.stderr.trim().split('\n').slice(-3).join(' | ')}`);
}

const submit = (bundle, witnesses) => wallet(['submit', bundle, '--witnesses', witnesses, ...provider]);

function read(fee, id) {
  const result = run(TIP_BOARD, ['read', ...provider, '--fee', String(fee), '--about', id]);
  if (result.status !== 0) throw new Error(`read: ${result.stderr}`);
  return parseReadLines(result.stdout);
}

const toolRefusals = new Map([
  ['the treasury donation is below the fee for the tips posted', 'the treasury donation is below the fee for the tips posted'],
  ['no such tip', 'the tip output is not live'],
]);
const signerRefusal = 'the holder did not authorize';
const absentReference = `${'0'.repeat(64)}#0`;

async function play({ slug, source, cells, fee }) {
  const targets = new Map();
  const bindings = new Map();
  const steps = [];
  let nextRef = 0;
  const idOf = (modelName) => {
    if (!targets.has(modelName)) targets.set(modelName, `${slug}/${nameOf(modelName)}`);
    return targets.get(modelName);
  };
  const files = new Map();
  const contentFile = (content) => {
    if (!files.has(content)) {
      const path = fresh('content');
      writeFileSync(path, content);
      files.set(content, path);
    }
    return files.get(content);
  };
  const actualBoard = () => {
    const tips = [];
    for (const [modelName, id] of targets) {
      for (const line of read(fee, id)) {
        const binding = bindings.get(line.txin);
        const holder = labelOfAddress.get(line.address);
        if (!binding) fail(`${slug}: the read shows ${line.txin}, which no step created`);
        else if (!holder) fail(`${slug}: the read shows the holder ${line.address}, which is no wallet of the journey`);
        else tips.push({ ref: binding.ref, holder, name: modelName, content: line.content });
      }
    }
    return tips;
  };
  for (const [index, cell] of cells.entries()) {
    const name = `${slug} step ${index + 1} (${cell.m.kind})`;
    const expectOk = cell.r.ok !== undefined;
    const expectedBoard = source.boards[expectOk ? cell.r.ok : cell.b];
    const authorizes = source.evidences[cell.e].authorizes;
    const bundle = fresh('bundle');
    const move = cell.m;
    let built;
    let holderLabel;
    let tipRef;
    let tipKey = absentReference;
    if (move.kind === 'post') {
      holderLabel = move.outs[0].holder;
      built = run(TIP_BOARD, ['post', ...provider, '--fee', String(fee), '--about', idOf(move.outs[0].name), ...move.outs.flatMap((out) => ['--output', `${addressOf(out.holder)}=${contentFile(out.content)}`]), '--donation', String(move.donation), '--wallet-address', addressOf(holderLabel), '--bundle', bundle]);
    } else {
      tipRef = move.ref;
      const found = [...bindings.entries()].find(([, value]) => value.ref === tipRef);
      if (found) {
        tipKey = found[0];
        holderLabel = found[1].holder;
      }
      const base = ['--tip', tipKey, '--bundle', bundle];
      const otherFee = () => {
        const wrong = run(TIP_BOARD, [move.kind === 'edit' ? 'edit' : 'hand-over', ...provider, '--fee', String(fee + 1), ...base, ...(move.kind === 'edit' ? ['--content', contentFile(move.content)] : ['--to', addressOf(move.holder)])]);
        if (found && (wrong.status === 0 || !wrong.stderr.includes('holds no unit of the policy for this fee'))) fail(`${name}: a ${move.kind} under another fee was not refused by name: ${wrong.stderr.trim()}`);
      };
      if (move.kind === 'edit') {
        otherFee();
        built = run(TIP_BOARD, ['edit', ...provider, '--fee', String(fee), ...base, '--content', contentFile(move.content)]);
      } else if (move.kind === 'handOver') {
        otherFee();
        built = run(TIP_BOARD, ['hand-over', ...provider, '--fee', String(fee), ...base, '--to', addressOf(move.holder)]);
      }
      else {
        const wrong = run(TIP_BOARD, ['burn', ...provider, '--fee', String(fee + 1), ...base]);
        if (wrong.status === 0 || !(wrong.stderr.includes('holds no unit of the policy for this fee') || wrong.stderr.includes('not live'))) fail(`${name}: a burn with another fee was not refused by name: ${wrong.stderr.trim()}`);
        built = run(TIP_BOARD, ['burn', ...provider, '--fee', String(fee), ...base]);
      }
    }
    let submitted = null;
    if (built.status !== 0) {
      const expectedWords = expectOk ? undefined : toolRefusals.get(cell.r.error);
      if (expectOk) fail(`${name}: the tool refused a step the model accepts: ${built.stderr.trim()}`);
      else if (expectedWords === undefined) fail(`${name}: the tool refused a step the model leaves to the signer or the ledger (${cell.r.error}): ${built.stderr.trim()}`);
      else if (!built.stderr.includes(expectedWords)) fail(`${name}: the tool refused with other words than expected (${expectedWords}): ${built.stderr.trim()}`);
      else log(`ok   ${name}: refused by the tool, as the model refuses it (${cell.r.error})`);
    } else if (!expectOk && toolRefusals.has(cell.r.error)) {
      fail(`${name}: the tool built a step the model refuses (${cell.r.error})`);
    } else {
      inspect(bundle, name);
      const signer = authorizes.includes(holderLabel) || move.kind === 'post' ? holderLabel : authorizes[0];
      if (signer === undefined) {
        if (expectOk) fail(`${name}: nobody signed, and the model accepts the step`);
        else log(`ok   ${name}: nobody authorizes it, nothing is signed`);
      } else {
        const signed = sign(bundle, signer);
        const holderSigned = signer === holderLabel;
        if (signed.status === 0 && !holderSigned) fail(`${name}: a wallet that does not hold the tip signed its bundle`);
        else if (signed.status !== 0 && holderSigned) fail(`${name}: the holder's vault could not sign: ${signed.stderr.trim()}`);
        else if (signed.status !== 0) {
          if (expectOk) fail(`${name}: the signer refused a step the model accepts`);
          else if (cell.r.error !== signerRefusal) fail(`${name}: the signer refused a step whose model refusal is ${cell.r.error}`);
          else if (!signed.stderr.includes('not among the bundle')) fail(`${name}: the signer refused for another reason: ${signed.stderr.trim()}`);
          else log(`ok   ${name}: the signer refuses a wallet that does not hold the tip`);
        } else {
          const sent = submit(bundle, signed.out);
          if (sent.status !== 0 && expectOk) fail(`${name}: submission failed: ${sent.stderr.trim().split('\n').slice(-3).join(' | ')} ${sent.stdout.slice(0, 300)}`);
          else if (sent.status === 0 && !expectOk) fail(`${name}: the chain accepted a step the model refuses`);
          else if (sent.status === 0) {
            submitted = bundleIdentity(bundle);
            const created = (position) => `${submitted}#${position}`;
            if (move.kind === 'post') {
              for (const [position] of move.outs.entries()) bindings.set(created(position), { ref: nextRef++, holder: move.outs[position].holder });
            } else {
              for (const [key, value] of bindings) if (value.ref === tipRef) bindings.delete(key);
              if (move.kind !== 'burn') bindings.set(created(0), { ref: tipRef, holder: move.kind === 'handOver' ? move.holder : holderLabel });
            }
          }
        }
      }
    }
    const comparison = compareBoards(actualBoard(), expectedBoard);
    if (!comparison.ok) fail(`${name}: the read differs from the model's board\n  read:     ${comparison.actual.join('\n            ')}\n  model:    ${comparison.expected.join('\n            ')}`);
    else log(`ok   ${name}: the read equals the model's board (${comparison.expected.length} tips)`);
    steps.push({ move: move.kind, identity: submitted });
  }
  return { fee, targets, steps };
}

const kel = (id) => `{"v":"KERI10JSON0000fd_","t":"icp","d":"${id}","i":"${id}","s":"0","kt":"1","k":["DKeyOfTheJourney"],"nt":"1","n":["ENextKeyDigest"],"bt":"0","b":[],"c":[],"a":[]}-VAA-AABAAattachments`;

async function startLogServer() {
  const served = new Map();
  const server = createServer((request, response) => {
    const body = served.get(request.url);
    response.writeHead(body === undefined ? 404 : 200, { 'content-type': body === undefined ? 'text/plain' : 'application/json+cesr' });
    response.end(body ?? 'not found');
  });
  await new Promise((accept) => server.listen(0, '127.0.0.1', accept));
  const base = `http://127.0.0.1:${server.address().port}`;
  return {
    base,
    serveAt: (path, id) => {
      served.set(path, kel(id));
      return `${base}${path}`;
    },
    close: () => new Promise((accept) => server.close(accept)),
  };
}

async function sequenceStory() {
  const logs = await startLogServer();
  const urls = { first: logs.serveAt(`/first/oobi/${runIdentifier}/controller`, runIdentifier), second: logs.serveAt(`/second/oobi/${runIdentifier}/controller`, runIdentifier) };
  const passphraseFile = fresh('passphrase');
  writeFileSync(passphraseFile, passphrase);
  const sessionWallets = { first: { vault: wallets.get('run-first').vault, passphraseFile, address: addressOf('run-first') }, second: { vault: wallets.get('run-second').vault, passphraseFile, address: addressOf('run-second') } };
  const lines = [];
  try {
    const session = createSession({ tipBoard: TIP_BOARD, singular: SINGULAR, provider, wallets: sessionWallets, work: mkdtempSync(join(work, 'sequence-')), dry: false, say: (line) => lines.push(line) });
    const outcome = await runSequence({ session, wallets: sessionWallets, urls, say: (line) => lines.push(line) });
    const moves = outcome.steps.map((step) => step.what);
    if (moves.length !== 5) fail(`the run's sequence did ${moves.length} steps, not 5: ${moves.join(', ')}`);
    else log(`ok   the run's sequence: ${moves.join('; ')}; the board, the changes after each step and the hunter's answer (${outcome.accepted}) are as expected`);
  } catch (failure) {
    fail(`the run's sequence: ${failure.message}\n${lines.slice(-12).join('\n')}`);
  }
  await logs.close();
}

// A payment made with `tip-board wallet send`, read back from the chain through the
// provider and not from what the command printed.
async function outputsAt(address) {
  const response = await fetch(`${settings.providerUrl}/address_utxos`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ _addresses: [address], _extended: true }) });
  return response.json();
}
const lovelaceMadeBy = (rows, identity) => rows.filter((row) => row.tx_hash === identity).reduce((sum, row) => sum + Number(row.value), 0);

async function sendStory() {
  const sender = wallets.get(hunterWallet);
  const recipient = wallets.get(sendRecipient);
  const name = 'wallet send';
  const before = await outputsAt(recipient.address);
  const sent = wallet(['send', '--to', `${recipient.address} 7 ada`, '--yes', '--signing-key-vault', sender.vault, '--passphrase-fd', '0', '--confirm-timeout', '300', ...provider], passphrase);
  if (sent.status !== 0) return fail(`${name}: the payment was refused: ${sent.stderr.trim()}`);
  const identity = sent.stdout.trim().split(/\s+/).pop();
  const after = await outputsAt(recipient.address);
  if (lovelaceMadeBy(before, identity) !== 0 || lovelaceMadeBy(after, 'f'.repeat(64)) !== 0) fail(`${name}: the reading of the chain shows an output of a transaction nobody made`);
  else if (lovelaceMadeBy(after, identity) !== 7000000) fail(`${name}: the chain shows ${lovelaceMadeBy(after, identity)} lovelace made for the recipient by ${identity}, not 7000000`);
  else log(`ok   ${name}: transaction ${identity} made 7000000 lovelace for the recipient, read from the chain`);
}

// A board command given the provider only by the shared variables, or only by the
// wallet configuration file, reads what the same command reads given the flags.
function sharedSettingsStory() {
  const name = 'shared settings';
  const asked = ['read', '--fee', String(1000000), '--about', runIdentifier];
  const flags = run(TIP_BOARD, [...asked, ...provider]);
  const variables = run(TIP_BOARD, asked, undefined, { CWT_KOIOS_URL: settings.providerUrl, CWT_NETWORK_MAGIC: String(settings.networkMagic), ...(settings.networkTimeDirectory ? { CWT_NETWORK_TIME: settings.networkTimeDirectory } : {}) });
  const file = fresh('wallet-config.yaml');
  writeFileSync(file, [`koios-url: ${settings.providerUrl}`, `network-magic: ${settings.networkMagic}`, ...(settings.networkTimeDirectory ? [`network-time: ${settings.networkTimeDirectory}`] : [])].join('\n') + '\n');
  const configured = run(TIP_BOARD, [...asked, '--wallet-config', file]);
  if (flags.status !== 0 || flags.stdout.trim() === '') return fail(`${name}: the read with flags gave nothing to compare: ${flags.stderr.trim()}`);
  for (const [how, result] of [['variables', variables], ['configuration file', configured]]) {
    if (result.status !== 0 || result.stdout !== flags.stdout) fail(`${name}: the read given the provider by ${how} differs from the read given flags: exit ${result.status}, ${result.stderr.trim()}`);
    else log(`ok   ${name}: the read given the provider by ${how} equals the read given flags (${flags.stdout.trim().split('\n').length} tips)`);
  }
}

function runAsync(command, args) {
  return new Promise((accept, reject) => {
    const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => (stdout += chunk));
    child.stderr.on('data', (chunk) => (stderr += chunk));
    child.on('error', reject);
    child.on('close', (status) => accept({ status, stdout, stderr }));
  });
}

async function hunterStories() {
  const fee = 1000000;
  const aid = (name) => `E${name.padEnd(43, '_')}`;
  const logs = await startLogServer();
  const { base } = logs;
  const closed = createServer();
  await new Promise((accept) => closed.listen(0, '127.0.0.1', accept));
  const deadBase = `http://127.0.0.1:${closed.address().port}`;
  await new Promise((accept) => closed.close(accept));
  const serve = (id) => logs.serveAt(`/oobi/${id}/controller`, id);
  const address = addressOf(hunterWallet);
  const post = (about, url) => {
    const name = `hunter: a tip about ${about} naming ${url}`;
    const content = fresh('content');
    writeFileSync(content, JSON.stringify({ target: about, url, date: '2026-12-13T09:00:00.000000+00:00' }));
    const bundle = fresh('bundle');
    const built = run(TIP_BOARD, ['post', ...provider, '--fee', String(fee), '--about', about, '--output', `${address}=${content}`, '--donation', String(fee), '--wallet-address', address, '--bundle', bundle]);
    if (built.status !== 0) return fail(`${name}: the tool could not build the post: ${built.stderr.trim()}`);
    const signed = sign(bundle, hunterWallet);
    if (signed.status !== 0) return fail(`${name}: the vault could not sign: ${signed.stderr.trim()}`);
    const sent = submit(bundle, signed.out);
    if (sent.status !== 0) fail(`${name}: submission failed: ${sent.stderr.trim().split('\n').slice(-3).join(' | ')}`);
  };
  const hunt = (about) => runAsync(process.execPath, [join(root, 'scripts/hunter.mjs'), '--about', about, '--fee', String(fee), ...provider, '--tip-board', TIP_BOARD, '--timeout-ms', '10000']);
  const lines = (text) => text.split('\n').filter((line) => line.length > 0);
  const urlOf = (row) => JSON.parse(row.content.replace(/^text:/, '')).url;
  const accepts = async (name, about, good, rejectedWords) => {
    const rows = read(fee, about);
    const result = await hunt(about);
    const before = rows.findIndex((row) => urlOf(row) === good);
    if (before < 0) return fail(`${name}: the board does not show the tip naming ${good}`);
    const rejected = lines(result.stderr);
    if (result.status !== 0 || result.stdout.trim() !== good) fail(`${name}: the hunter did not print ${good}: exit ${result.status}, stdout ${result.stdout.trim()}, stderr ${result.stderr.trim()}`);
    else if (rejected.length !== before || rows.slice(0, before).some((row, index) => !rejected[index].startsWith(`rejected ${row.txin} ${urlOf(row)}: `) || !rejected[index].includes(rejectedWords))) fail(`${name}: the rejections before the accepted tip are not the ${before} tips read before it, each naming ${rejectedWords}: ${result.stderr.trim()}`);
    else log(`ok   ${name}: accepted ${good} after rejecting ${before} tips read before it`);
  };
  const fails = async (name, about, words) => {
    const result = await hunt(about);
    if (result.status !== 1 || result.stdout !== '' || !words.every((word) => result.stderr.includes(word))) fail(`${name}: expected exit 1 naming ${JSON.stringify(words)}: exit ${result.status}, stdout ${result.stdout.trim()}, stderr ${result.stderr.trim()}`);
    else log(`ok   ${name}: the hunter fails, naming ${words.join(' and ')}`);
  };

  const found = aid('HunterFindsTheLog');
  const foreign = aid('HunterRejectsAForeignLog');
  const foreignOnly = aid('HunterHasOnlyAForeignLog');
  const foreignOwner = aid('AnotherIdentifierAltogether');
  const empty = aid('HunterFindsNoTip');
  const unreachable = aid('HunterSkipsADeadUrl');
  const unreachableOnly = aid('HunterHasOnlyADeadUrl');

  post(found, serve(found));
  await accepts('hunter finds the log of the identifier', found, `${base}/oobi/${found}/controller`, '');

  const foreignUrl = serve(foreignOwner);
  post(foreign, foreignUrl);
  post(foreign, serve(foreign));
  await accepts('hunter rejects a tip whose url serves another identifier\'s log', foreign, `${base}/oobi/${foreign}/controller`, `it serves the key event log of ${foreignOwner}`);
  post(foreignOnly, foreignUrl);
  await fails('hunter has only a foreign log', foreignOnly, [`rejected `, foreignUrl, `it serves the key event log of ${foreignOwner}`, `no tip led to a key event log of ${foreignOnly}`]);

  await fails('hunter on a board with no tips', empty, [`no tip names the identifier ${empty}`]);

  const deadUrl = `${deadBase}/oobi/${unreachable}/controller`;
  post(unreachable, deadUrl);
  post(unreachable, serve(unreachable));
  await accepts('hunter skips an unreachable url', unreachable, `${base}/oobi/${unreachable}/controller`, 'it cannot be fetched');
  post(unreachableOnly, `${deadBase}/oobi/${unreachableOnly}/controller`);
  await fails('hunter has only an unreachable url', unreachableOnly, ['rejected ', 'it cannot be fetched', `no tip led to a key event log of ${unreachableOnly}`]);

  await logs.close();
}

async function checkChanges(slug, result) {
  const [id] = result.targets.values();
  const sent = result.steps.filter((step) => step.identity);
  const heights = [];
  for (const step of sent) heights.push(await heightOf(step.identity));
  if (heights.some((height, index) => index > 0 && height <= heights[index - 1])) fail(`${slug}: the steps are not in strictly increasing blocks: ${heights.join(',')}`);
  const askedFrom = [heights[0] - 1, ...heights];
  for (const [index, since] of askedFrom.entries()) {
    const asked = run(TIP_BOARD, ['changes', ...provider, '--fee', String(result.fee), '--about', id, '--since', String(since)]);
    if (asked.status !== 0) {
      fail(`${slug}: changes --since ${since} failed: ${asked.stderr.trim()}`);
      continue;
    }
    const actual = parseChangeLines(asked.stdout).map((change) => ({ transaction: change.transaction, kind: change.kind, height: change.height }));
    const expected = sent.slice(index).map((step, offset) => ({ transaction: step.identity, kind: kindOfMove[step.move], height: heights[index + offset] }));
    if (JSON.stringify(actual) !== JSON.stringify(expected)) fail(`${slug}: changes --since ${since} lists ${JSON.stringify(actual)}, the journey did ${JSON.stringify(expected)}`);
    else log(`ok   ${slug}: changes --since ${since} lists exactly the ${expected.length} later steps`);
  }
}

async function fixtureStory(storySlug, kind) {
  const story = corpus.stories.find((candidate) => candidate.slug === storySlug);
  const cell = story.cells[0];
  const fee = corpus.switches[cell.p].fee;
  const out = cell.m.outs[0];
  const id = `fixture-${kind}/${nameOf(out.name)}`;
  const name = `${kind} fixture of ${storySlug}`;
  const content = fresh('content');
  writeFileSync(content, out.content);
  const bundle = fresh('bundle');
  const built = run(FIXTURE, [kind, ...provider, '--fee', String(fee), '--about', id, '--holder', addressOf(out.holder), '--content', content, '--wallet-address', addressOf(out.holder), '--bundle', bundle]);
  if (built.status !== 0) return fail(`${name}: the fixture could not build: ${built.stderr.trim()}`);
  if (kind === 'bundled') inspect(bundle, name);
  const signed = sign(bundle, out.holder);
  if (signed.status !== 0) return fail(`${name}: the holder's vault could not sign: ${signed.stderr.trim()}`);
  const sent = submit(bundle, signed.out);
  const identity = bundleIdentity(bundle);
  const shape = (position) => {
    const described = run(FIXTURE, ['shape', ...provider, '--fee', String(fee), '--about', id, '--tip', `${identity}#${position}`]);
    return described.status === 0 ? described.stdout.trim().split('\n').join(', ') : `not live: ${described.stderr.trim()}`;
  };
  const tips = read(fee, id).map((line) => ({ ref: 0, holder: labelOfAddress.get(line.address), name: out.name, content: line.content, txin: line.txin }));
  if (kind === 'underpaid') {
    if (cell.m.donation !== fee - 1) fail(`${name}: the fixture donates ${fee - 1}, the model's step donates ${cell.m.donation}`);
    // The submission is `tip-board wallet submit`'s and so is its status: the transaction reached the
    // facade and the wallet states that it does not know the outcome (status 15, the entry sent-unknown).
    // What the node said is read from the development chain's own record of its exchanges: the
    // submission of this transaction to the actual node, refused with the policy's failure. An answer
    // of the facade that never reached the node (a source failure) is no word of the node and fails.
    const receiptOf = (result) => {
      try {
        return JSON.parse(result.stdout);
      } catch {
        return {};
      }
    };
    const refusal = receiptOf(sent);
    const recorded = readFileSync(join(settings.independentSourceDirectory, 'independent-facade-sources.jsonl'), 'utf8')
      .split('\n')
      .filter((line) => line.length > 0)
      .map((line) => JSON.parse(line));
    const nodeSaid = nodeRefusalOf(recorded, identity);
    const noWitnesses = fresh('no-witnesses');
    mkdirSync(noWitnesses);
    const before = submit(bundle, noWitnesses);
    const beforeEntry = receiptOf(before).transactions?.[0];
    if (sent.status === 0) fail(`${name}: the chain accepted an underpaid post`);
    else if (sent.status !== 15 || refusal.transactions?.[0]?.outcome !== 'sent-unknown') fail(`${name}: the submission under test did not end as a sent transaction of unknown outcome: status ${sent.status}, ${sent.stdout.slice(0, 400)}`);
    else if (nodeSaid.length === 0) fail(`${name}: the development chain records no submission of this transaction to the node: ${JSON.stringify(recorded.filter((exchange) => exchange.path === '/api/v1/submittx').map((exchange) => exchange.source)).slice(0, 600)}`);
    else if (!nodeSaid.some((answer) => answer.includes('PlutusFailure'))) fail(`${name}: the node refused the underpaid post, but not by failing the policy: ${nodeSaid.join(' | ').slice(0, 600)}`);
    else if (before.status !== 10 || beforeEntry?.outcome !== 'not-sent') fail(`${name}: a submission that stops before sending is not told apart from one that was sent: status ${before.status}, ${before.stdout.slice(0, 400)}`);
    else log(`ok   ${name}: tip-board wallet submit sent the underpaid post (status 15, sent-unknown) and the node's own record says it refused it by failing the policy; without witnesses it stops before sending (status 10, not-sent)`);
    const comparison = compareBoards(tips, corpus.boards[cell.b]);
    if (!comparison.ok) fail(`${name}: the read shows tips after a refused post`);
    else log(`ok   ${name}: the read equals the model's board (${comparison.expected.length} tips)`);
    return;
  }
  if (sent.status !== 0) return fail(`${name}: submission failed: ${sent.stderr.trim()} ${sent.stdout.slice(0, 300)}`);
  const counted = shape(0);
  const datumless = shape(1);
  if (counted !== 'units 2, datum inline') fail(`${name}: the counted output is not two units with an inline datum on the chain: ${counted}`);
  else if (datumless !== 'units 1, datum none') fail(`${name}: the other output is not one unit with no datum on the chain: ${datumless}`);
  else log(`ok   ${name}: on the chain, output 0 holds two units with an inline datum and output 1 one unit with none`);
  const edited = run(TIP_BOARD, ['edit', ...provider, '--fee', String(fee), '--tip', `${identity}#1`, '--content', content, '--bundle', fresh('bundle')]);
  if (edited.status === 0 || !edited.stderr.includes('not a tip')) fail(`${name}: an edit of the datum-less output was not refused as no tip: ${edited.stderr.trim()}`);
  else log(`ok   ${name}: an edit of the datum-less output is refused: ${edited.stderr.trim()}`);
  if (tips.some((tip) => tip.txin !== `${identity}#0`)) fail(`${name}: the read shows an output other than the counted one`);
  const comparison = compareBoards(tips, corpus.boards[cell.r.ok]);
  if (!comparison.ok) fail(`${name}: the read differs from the model's board\n  read:  ${comparison.actual.join('\n         ')}\n  model: ${comparison.expected.join('\n         ')}`);
  else log(`ok   ${name}: the read counts the bundled output once and not the datum-less one, as the model's board (${comparison.expected.length} tips)`);
}

for (const story of selected) {
  const result = await play(story);
  if (story.slug === 'a-tip-posted-handed-over-edited-and-burned') await checkChanges(story.slug, result);
}
if (!only || only.includes('fixtures')) {
  await fixtureStory('a-post-below-the-fee-is-refused', 'underpaid');
  await fixtureStory('controller-posts-a-tip-about-its-own-identifier', 'bundled');
}

if (!only || only.includes('hunter')) await hunterStories();
if (!only || only.includes('sequence')) await sequenceStory();
if (!only || only.includes('send')) await sendStory();
if (!only || only.includes('shared')) sharedSettingsStory();

await shutdown();
console.log(failures.length > 0 ? `\nJOURNEY FAIL: ${failures.length} failures` : `\nJOURNEY PASS: ${selected.length} stories and forks`);
process.exit(failures.length > 0 ? 1 : 0);
