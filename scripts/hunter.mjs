import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { unescapeContent } from './journey-lib.mjs';

export const logLimit = 256 * 1024;

export function firstEvent(text) {
  const start = text.search(/\S/);
  if (start < 0 || text[start] !== '{') return null;
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let index = start; index < text.length; index += 1) {
    const character = text[index];
    if (inString) {
      if (escaped) escaped = false;
      else if (character === '\\') escaped = true;
      else if (character === '"') inString = false;
    } else if (character === '"') inString = true;
    else if (character === '{') depth += 1;
    else if (character === '}') {
      depth -= 1;
      if (depth === 0) {
        try {
          return JSON.parse(text.slice(start, index + 1));
        } catch {
          return null;
        }
      }
    }
  }
  return null;
}

export function inceptionIdentifier(text) {
  const event = firstEvent(text);
  if (event === null || typeof event !== 'object' || typeof event.v !== 'string' || !event.v.startsWith('KERI')) return { reason: 'its response is not a key event log' };
  if (event.t !== 'icp' && event.t !== 'dip') return { reason: `the first event of its log is not an inception but ${JSON.stringify(event.t)}` };
  if (typeof event.i !== 'string' || event.i.length === 0) return { reason: 'the inception event of its log names no identifier' };
  return { identifier: event.i };
}

export function oobiUrl(content) {
  if (!content.startsWith('text:')) return { reason: 'its content is not text, so it is not an OOBI record' };
  let record;
  try {
    record = JSON.parse(unescapeContent(content));
  } catch {
    return { reason: 'its content is not an OOBI record' };
  }
  if (record === null || typeof record !== 'object' || typeof record.url !== 'string') return { reason: 'its content is not an OOBI record' };
  if (!/^https?:\/\//.test(record.url)) return { reason: `its URL ${JSON.stringify(record.url)} is not http or https` };
  return { url: record.url };
}

export async function fetchLog(url, timeoutMs) {
  const response = await fetch(url, { signal: AbortSignal.timeout(timeoutMs), redirect: 'follow' });
  if (!response.ok) throw new Error(`the server answered ${response.status}`);
  const reader = response.body.getReader();
  const chunks = [];
  let size = 0;
  while (size < logLimit) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    size += value.length;
  }
  await reader.cancel();
  return Buffer.concat(chunks).toString('latin1').slice(0, logLimit);
}

export async function hunt({ about, tips, fetchText }) {
  const rejections = [];
  if (tips.length === 0) return { accepted: null, rejections, empty: true };
  for (const tip of tips) {
    const record = oobiUrl(tip.content);
    if (record.reason) {
      rejections.push({ txin: tip.txin, url: null, reason: record.reason });
      continue;
    }
    let text;
    try {
      text = await fetchText(record.url);
    } catch (failure) {
      rejections.push({ txin: tip.txin, url: record.url, reason: `it cannot be fetched: ${failure.cause?.code ?? failure.message}` });
      continue;
    }
    const found = inceptionIdentifier(text);
    if (found.reason) rejections.push({ txin: tip.txin, url: record.url, reason: found.reason });
    else if (found.identifier !== about) rejections.push({ txin: tip.txin, url: record.url, reason: `it serves the key event log of ${found.identifier}` });
    else return { accepted: record.url, rejections, empty: false };
  }
  return { accepted: null, rejections, empty: false };
}

export function readTips(tipBoard, providerArgs, fee, about) {
  const result = spawnSync(tipBoard, ['read', ...providerArgs, '--fee', String(fee), '--about', about], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (result.error || result.status !== 0) throw new Error(`tip-board read failed: ${result.error ?? result.stderr.trim()}`);
  return result.stdout
    .split('\n')
    .filter((line) => line.length > 0)
    .map((line) => {
      const fields = line.split('\t');
      if (fields.length !== 3) throw new Error(`a read row without three fields: ${line}`);
      return { txin: fields[0], address: fields[1], content: fields[2] };
    });
}

const usage = 'usage: hunter.mjs --about ID --fee N --koios-url URL --network-magic N [--koios-token-file FILE] [--network-time DIR] [--tip-board PATH] [--timeout-ms N]';

export function parseArguments(argv) {
  const options = new Map();
  for (let index = 0; index < argv.length; index += 2) {
    if (!argv[index].startsWith('--') || index + 1 >= argv.length) throw new Error(usage);
    options.set(argv[index], argv[index + 1]);
  }
  for (const required of ['--about', '--fee', '--koios-url', '--network-magic']) if (!options.has(required)) throw new Error(`${required} is missing\n${usage}`);
  const known = new Set(['--about', '--fee', '--koios-url', '--network-magic', '--koios-token-file', '--network-time', '--tip-board', '--timeout-ms']);
  for (const key of options.keys()) if (!known.has(key)) throw new Error(`${key} is not an option of the hunter\n${usage}`);
  return options;
}

function selftest() {
  const problems = [];
  const expect = (name, actual, expected) => {
    if (JSON.stringify(actual) !== JSON.stringify(expected)) problems.push(`${name}: ${JSON.stringify(actual)} instead of ${JSON.stringify(expected)}`);
  };
  const icp = (id, extra = '') => `{"v":"KERI10JSON0000fd_","t":"icp","d":"${id}","i":"${id}","s":"0","kt":"1","k":["D"],"nt":"1","n":["E"],"bt":"0","b":[],"c":[],"a":[]${extra}}`;
  const stream = (id) => `${icp(id)}-VAA-AABAA${'x'.repeat(64)}{"v":"KERI10JSON0000a1_","t":"ixn","d":"Eother","i":"${id}","s":"1","p":"${id}","a":[]}-VAA-AABAA`;
  expect('a log with attachments and a later event', inceptionIdentifier(stream('EAAA')), { identifier: 'EAAA' });
  expect('braces and quotes inside a string', inceptionIdentifier(icp('EBBB', ',"x":"a}\\"{b"')), { identifier: 'EBBB' });
  expect('a later event of another identifier is not the first', inceptionIdentifier(`${icp('ECCC')}${icp('EDDD')}`), { identifier: 'ECCC' });
  expect('a delegated inception', inceptionIdentifier(icp('EEEE').replace('"icp"', '"dip"')), { identifier: 'EEEE' });
  expect('a log starting with a rotation', typeof inceptionIdentifier(icp('EFFF').replace('"icp"', '"rot"')).reason, 'string');
  expect('an html page showing a matching inception', typeof inceptionIdentifier(`<html><body><pre>${icp('EHHH')}</pre></body></html>`).reason, 'string');
  expect('a log after leading whitespace', inceptionIdentifier(`\n  ${icp('EIII')}`), { identifier: 'EIII' });
  expect('an html page with braces', typeof inceptionIdentifier('<html><style>a { color: red }</style></html>').reason, 'string');
  expect('json that is not a key event', typeof inceptionIdentifier('{"target":"x","url":"http://x"}').reason, 'string');
  expect('an empty response', typeof inceptionIdentifier('').reason, 'string');
  expect('a truncated event', typeof inceptionIdentifier(icp('EGGG').slice(0, 40)).reason, 'string');
  expect('an inception naming no identifier', typeof inceptionIdentifier('{"v":"KERI10JSON0000fd_","t":"icp","s":"0"}').reason, 'string');
  expect('an oobi record', oobiUrl('text:{"target":"E","url":"http://h/oobi/E/controller","date":"d"}'), { url: 'http://h/oobi/E/controller' });
  expect('content with an escape the reader does not know', oobiUrl('text:{\\"x\\":1}'), { reason: 'its content is not an OOBI record' });
  expect('hex content', typeof oobiUrl('hex:00ff').reason, 'string');
  expect('a record without a url', typeof oobiUrl('text:{"target":"E"}').reason, 'string');
  expect('a record with another scheme', typeof oobiUrl('text:{"url":"file:///etc/passwd"}').reason, 'string');
  return problems;
}

async function main(argv) {
  if (argv.includes('--selftest')) {
    const problems = selftest();
    for (const problem of problems) console.error(`SELFTEST FAIL: ${problem}`);
    if (problems.length > 0) return 1;
    console.log('SELFTEST PASS: the hunter reads the inception identifier of a log and the url of an OOBI record');
    return 0;
  }
  const options = parseArguments(argv);
  const about = options.get('--about');
  const timeoutMs = Number(options.get('--timeout-ms') ?? 20000);
  const providerArgs = ['--koios-url', '--network-magic', '--koios-token-file', '--network-time'].flatMap((name) => (options.has(name) ? [name, options.get(name)] : []));
  const tips = readTips(options.get('--tip-board') ?? process.env.TIP_BOARD ?? 'tip-board', providerArgs, options.get('--fee'), about);
  const outcome = await hunt({ about, tips, fetchText: (url) => fetchLog(url, timeoutMs) });
  for (const rejection of outcome.rejections) console.error(`rejected ${rejection.txin}${rejection.url ? ` ${rejection.url}` : ''}: ${rejection.reason}`);
  if (outcome.accepted !== null) {
    console.log(outcome.accepted);
    return 0;
  }
  console.error(outcome.empty ? `no tip names the identifier ${about}` : `no tip led to a key event log of ${about}`);
  return 1;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then(
    (code) => process.exit(code),
    (failure) => {
      console.error(failure.message);
      process.exit(2);
    },
  );
}
