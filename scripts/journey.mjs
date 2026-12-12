import { spawn, spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync, existsSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { compareBoards, kindOfMove, nameOf, parseChangeLines, parseReadLines, selftest } from './journey-lib.mjs';

const root = resolve(new URL('..', import.meta.url).pathname);
const corpusPath = process.env.CORPUS ?? join(root, 'simulator/tip-board-corpus.json');
const corpus = JSON.parse(readFileSync(corpusPath, 'utf8'));

if (process.argv.includes('--selftest')) {
  const report = selftest(corpus);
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
const FIXTURE = need('TIP_BOARD_FIXTURE');
const SINGULAR = need('SINGULAR');
const DEVNET = need('DEVNET');
const journeyCorpus = JSON.parse(readFileSync(need('JOURNEY_CORPUS'), 'utf8'));
const only = process.env.ONLY ? process.env.ONLY.split(',') : null;
const passphrase = 'a development passphrase\n';
const work = mkdtempSync(join(process.env.JOURNEY_TMP ?? tmpdir(), 'tb-'));
let counter = 0;
const fresh = (name) => join(work, `${(counter += 1)}-${name}`);
const failures = [];
const log = (line) => console.log(line);
const fail = (line) => {
  failures.push(line);
  console.log(`FAIL: ${line}`);
};

function run(command, args, input) {
  const result = spawnSync(command, args, { input, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '' };
}

const played = ['controller-posts-a-tip-about-its-own-identifier', 'a-third-party-posts-a-tip-about-another-identifier', 'a-post-below-the-fee-is-refused', 'holder-edits-its-tip', 'an-edit-by-anyone-but-the-holder-is-refused', 'a-hand-over-moves-control', 'holder-burns-its-tip', 'a-burn-by-anyone-but-the-holder-is-refused', 'two-tips-about-one-target', 'a-keri-witness-is-listed-with-an-ordinary-tip'];
const allStories = [...corpus.stories.filter((story) => played.includes(story.slug)), ...journeyCorpus.stories];
const stories = allStories.filter((story) => !only || only.includes(story.slug));

const labelsOf = (story) => {
  const labels = new Set();
  for (const cell of story.cells) {
    if (cell.m.outs) for (const out of cell.m.outs) labels.add(out.holder);
    if (cell.m.holder) labels.add(cell.m.holder);
    for (const label of corpusOf(story).evidences[cell.e].authorizes) labels.add(label);
  }
  return labels;
};
const corpusOf = (story) => (journeyCorpus.stories.includes(story) ? journeyCorpus : corpus);
const labels = new Set(allStories.flatMap((story) => [...labelsOf(story)]));
const magic = 42;

const wallets = new Map();
for (const label of labels) {
  const vault = join(work, `${label.slice(0, 8)}.vault`);
  const created = run(SINGULAR, ['wallet', 'create', '--vault', vault, '--network-magic', String(magic), '--passphrase-fd', '0'], passphrase);
  if (created.status !== 0) throw new Error(`wallet create: ${created.stderr}`);
  const shown = run(SINGULAR, ['wallet', 'address', '--vault', vault, '--network-magic', String(magic), '--passphrase-fd', '0'], passphrase);
  if (shown.status !== 0) throw new Error(`wallet address: ${shown.stderr}`);
  wallets.set(label, { vault, address: shown.stdout.trim() });
}
const labelOfAddress = new Map([...wallets].map(([label, wallet]) => [wallet.address, label]));
const addressOf = (label) => wallets.get(label).address;

const fundingArguments = [...wallets.values()].flatMap((wallet) => ['--fund-address', `${wallet.address}:4:500000000`]);
const devnetTmp = mkdtempSync(join('/tmp', 'dn'));
const devnet = spawn(DEVNET, fundingArguments, { env: { ...process.env, TMPDIR: devnetTmp }, stdio: ['ignore', 'pipe', 'inherit'] });
const settings = await new Promise((accept, reject) => {
  let buffer = '';
  devnet.stdout.on('data', (chunk) => {
    buffer += chunk;
    const newline = buffer.indexOf('\n');
    if (newline >= 0) accept(JSON.parse(buffer.slice(0, newline)));
  });
  devnet.on('exit', (code) => reject(new Error(`the devnet exited with ${code}`)));
});
const cleanup = () => {
  devnet.kill('SIGTERM');
  rmSync(devnetTmp, { recursive: true, force: true });
};
process.on('exit', cleanup);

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
  const result = run(SINGULAR, ['wallet', 'sign', bundle, '--vault', wallets.get(label).vault, '--passphrase-fd', '0', '--out', out], passphrase);
  return { ...result, out };
}

function inspect(bundle, name) {
  const result = run(SINGULAR, ['bundle-check', bundle, ...provider]);
  if (result.status !== 0) fail(`${name}: Singular's bundle inspection refused the bundle: ${result.stderr.trim().split('\n').slice(-3).join(' | ')}`);
}

function submit(bundle, witnesses) {
  return run(TIP_BOARD, ['submit', bundle, '--witnesses', witnesses, ...provider]);
}

function read(story, fee, id) {
  const result = run(TIP_BOARD, ['read', ...provider, '--fee', String(fee), '--about', id]);
  if (result.status !== 0) throw new Error(`read: ${result.stderr}`);
  return parseReadLines(result.stdout);
}

async function playStory(story) {
  const source = corpusOf(story);
  const fee = source.switches[story.cells[0].p].fee;
  const targets = new Map();
  const bindings = new Map();
  const steps = [];
  let nextRef = 0;
  const idOf = (modelName) => {
    if (!targets.has(modelName)) targets.set(modelName, `${story.slug}/${nameOf(modelName)}`);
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
      for (const line of read(story, fee, id)) {
        const binding = bindings.get(line.txin);
        const holder = labelOfAddress.get(line.address);
        if (!binding) fail(`${story.slug}: the read shows ${line.txin}, which no step created`);
        else if (!holder) fail(`${story.slug}: the read shows the holder ${line.address}, which is no wallet of the journey`);
        else tips.push({ ref: binding.ref, holder, name: modelName, content: line.content });
      }
    }
    return tips;
  };
  for (const [index, cell] of story.cells.entries()) {
    const name = `${story.slug} step ${index + 1} (${cell.m.kind})`;
    const expectOk = cell.r.ok !== undefined;
    const expectedBoard = source.boards[expectOk ? cell.r.ok : cell.b];
    const authorizes = source.evidences[cell.e].authorizes;
    const bundle = fresh('bundle');
    let built;
    let holderLabel;
    let tipRef;
    const move = cell.m;
    if (move.kind === 'post') {
      const names = new Set(move.outs.map((out) => out.name));
      if (names.size !== 1) throw new Error(`${name}: outputs of several names are not one post`);
      holderLabel = move.outs[0].holder;
      built = run(TIP_BOARD, ['post', ...provider, '--fee', String(fee), '--about', idOf(move.outs[0].name), ...move.outs.flatMap((out) => ['--output', `${addressOf(out.holder)}=${contentFile(out.content)}`]), '--donation', String(move.donation), '--wallet-address', addressOf(holderLabel), '--bundle', bundle]);
    } else {
      tipRef = move.ref;
      const binding = [...bindings.entries()].find(([, value]) => value.ref === tipRef);
      if (!binding) throw new Error(`${name}: the model names ref ${tipRef}, which the journey never created`);
      holderLabel = binding[1].holder;
      const base = ['--tip', binding[0], '--bundle', bundle];
      if (move.kind === 'edit') built = run(TIP_BOARD, ['edit', ...provider, ...base, '--content', contentFile(move.content)]);
      else if (move.kind === 'handOver') built = run(TIP_BOARD, ['hand-over', ...provider, ...base, '--to', addressOf(move.holder)]);
      else {
        const wrong = run(TIP_BOARD, ['burn', ...provider, '--fee', String(fee + 1), ...base]);
        if (wrong.status === 0 || !wrong.stderr.includes('under the policy of this fee')) fail(`${name}: a burn with another fee was not refused by name: ${wrong.stderr.trim()}`);
        built = run(TIP_BOARD, ['burn', ...provider, '--fee', String(fee), ...base]);
      }
    }
    let submitted = null;
    if (built.status !== 0) {
      if (expectOk) fail(`${name}: the tool refused a step the model accepts: ${built.stderr.trim()}`);
      else if (!built.stderr.includes(cell.r.error)) fail(`${name}: the tool refused with other words than the model's: ${built.stderr.trim()} (model: ${cell.r.error})`);
      else log(`ok   ${name}: refused by the tool, as the model refuses it`);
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
    steps.push({ move: move.kind, expectOk, identity: submitted, label: name });
  }
  return { fee, targets, steps };
}

for (const story of stories) {
  const result = await playStory(story);
  if (story.slug === 'a-tip-posted-handed-over-edited-and-burned') {
    const [id] = result.targets.values();
    const sent = result.steps.filter((step) => step.identity);
    const heights = [];
    for (const step of sent) heights.push(await heightOf(step.identity));
    if (heights.some((height, index) => index > 0 && height <= heights[index - 1])) fail(`${story.slug}: the steps are not in strictly increasing blocks: ${heights.join(',')}`);
    const askedFrom = [heights[0] - 1, ...heights];
    for (const [index, since] of askedFrom.entries()) {
      const found = parseChangeLines(run(TIP_BOARD, ['changes', ...provider, '--fee', String(result.fee), '--about', id, '--since', String(since)]).stdout);
      const expected = sent.slice(index).map((step) => ({ transaction: step.identity, kind: kindOfMove[step.move], height: heights[sent.indexOf(step)] }));
      const actual = found.map((change) => ({ transaction: change.transaction, kind: change.kind, height: change.height }));
      if (JSON.stringify(actual) !== JSON.stringify(expected)) fail(`${story.slug}: changes --since ${since} lists ${JSON.stringify(actual)}, the journey did ${JSON.stringify(expected)}`);
      else log(`ok   ${story.slug}: changes --since ${since} lists exactly the ${expected.length} later steps`);
    }
  }
}

async function fixtureStory(slug, kind) {
  const story = corpus.stories.find((candidate) => candidate.slug === slug);
  const cell = story.cells[0];
  const fee = corpus.switches[cell.p].fee;
  const out = cell.m.outs[0];
  const id = `fixture-${kind}/${nameOf(out.name)}`;
  const name = `${kind} fixture of ${slug}`;
  const content = fresh('content');
  writeFileSync(content, out.content);
  const bundle = fresh('bundle');
  const built = run(FIXTURE, [kind, ...provider, '--fee', String(fee), '--about', id, '--holder', addressOf(out.holder), '--content', content, '--wallet-address', addressOf(out.holder), '--bundle', bundle]);
  if (built.status !== 0) {
    fail(`${name}: the fixture could not build: ${built.stderr.trim()}`);
    return;
  }
  if (kind === 'bundled') inspect(bundle, name);
  const signed = sign(bundle, out.holder);
  if (signed.status !== 0) {
    fail(`${name}: the holder's vault could not sign: ${signed.stderr.trim()}`);
    return;
  }
  const sent = kind === 'underpaid' ? run(SINGULAR, ['submit', bundle, '--witnesses', signed.out, ...provider]) : submit(bundle, signed.out);
  const identity = bundleIdentity(bundle);
  const tips = read(story, fee, id).map((line) => ({ ref: 0, holder: labelOfAddress.get(line.address), name: out.name, content: line.content, txin: line.txin }));
  if (kind === 'underpaid') {
    if (cell.m.donation !== fee - 1) fail(`${name}: the fixture donates ${fee - 1}, the model's step donates ${cell.m.donation}`);
    if (sent.status === 0) fail(`${name}: the chain accepted an underpaid post`);
    else if (!sent.stdout.includes('PlutusFailure')) fail(`${name}: the chain refused the underpaid post, but not by failing the policy: ${sent.stdout.slice(0, 600)}`);
    else log(`ok   ${name}: the ledger refuses the underpaid post because the policy script fails`);
    const comparison = compareBoards(tips, corpus.boards[cell.b]);
    if (!comparison.ok) fail(`${name}: the read shows tips after a refused post`);
    else log(`ok   ${name}: the read equals the model's board (${comparison.expected.length} tips)`);
    return;
  }
  if (sent.status !== 0) {
    fail(`${name}: submission failed: ${sent.stderr.trim()} ${sent.stdout.slice(0, 300)}`);
    return;
  }
  if (tips.some((tip) => tip.txin !== `${identity}#0`)) fail(`${name}: the read shows an output the fixture did not create as the counted one`);
  const comparison = compareBoards(tips, corpus.boards[cell.r.ok]);
  if (!comparison.ok) fail(`${name}: the read differs from the model's board\n  read:  ${comparison.actual.join('\n         ')}\n  model: ${comparison.expected.join('\n         ')}`);
  else log(`ok   ${name}: one output of two units with a datum and one unit with none read as the model's board (${comparison.expected.length} tips)`);
}

if (!only || only.includes('fixtures')) {
  await fixtureStory('a-post-below-the-fee-is-refused', 'underpaid');
  await fixtureStory('controller-posts-a-tip-about-its-own-identifier', 'bundled');
}

const verdict = failures.length > 0 ? `\nJOURNEY FAIL: ${failures.length} failures` : `\nJOURNEY PASS: ${stories.length} stories`;
console.log(verdict);
cleanup();
process.exit(failures.length > 0 ? 1 : 0);
