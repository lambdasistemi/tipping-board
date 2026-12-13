import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const root = resolve(new URL('..', import.meta.url).pathname);
const source = readFileSync(join(root, 'scripts/hunter.mjs'), 'utf8');
const libraryUrl = pathToFileURL(join(root, 'scripts/journey-lib.mjs')).href;

const about = 'EAboutThisIdentifier_____________________';
const other = 'EAnotherIdentifier_______________________';
const kel = (...ids) => ids.map((id, index) => `{"v":"KERI10JSON0000fd_","t":"${index === 0 ? 'icp' : 'ixn'}","d":"D${index}","i":"${id}","s":"${index}"}-VAA-AABAA`).join('');
const rotation = '{"v":"KERI10JSON0000fd_","t":"rot","d":"D","i":"' + about + '","s":"1"}';
const record = (url) => `text:{"target":"${about}","url":"${url}","date":"d"}`;
const tip = (name, url) => ({ txin: `${name}#0`, content: url === undefined ? 'hex:00ff' : record(url) });

const pages = new Map([
  ['http://h/ours', kel(about)],
  ['http://h/foreign', kel(other)],
  ['http://h/foreign-first', kel(other, about)],
  ['http://h/rotation', rotation],
  ['http://h/document', `{"v":"1","t":"icp","i":"${about}"}`],
  ['http://h/embedded', `<html><body><pre>${kel(about)}</pre></body></html>`],
  ['http://h/page', '<html><style>a { color: red }</style></html>'],
  ['https://h/secure', kel(about)],
  ['ftp://h/ours', kel(about)],
]);
const fetchText = async (url) => {
  if (!pages.has(url)) throw new Error('refused');
  return pages.get(url);
};

const cases = [
  ['accepts the url whose log is the identifier\'s', [tip('a', 'http://h/ours')], { accepted: 'http://h/ours', rejected: 0 }],
  ['rejects a foreign log and accepts the next tip', [tip('a', 'http://h/foreign'), tip('b', 'http://h/ours')], { accepted: 'http://h/ours', rejected: 1, words: ['serves the key event log of ' + other] }],
  ['rejects an unreachable url and accepts the next tip', [tip('a', 'http://h/dead'), tip('b', 'http://h/ours')], { accepted: 'http://h/ours', rejected: 1, words: ['it cannot be fetched'] }],
  ['accepts nothing from a foreign log alone', [tip('a', 'http://h/foreign')], { accepted: null, rejected: 1, words: [other] }],
  ['accepts nothing from an unreachable url alone', [tip('a', 'http://h/dead')], { accepted: null, rejected: 1, words: ['it cannot be fetched'] }],
  ['an empty board is reported as empty', [], { accepted: null, rejected: 0, empty: true }],
  ['content that is not an OOBI record is rejected', [tip('a'), tip('b', 'http://h/ours')], { accepted: 'http://h/ours', rejected: 1, words: ['not text'] }],
  ['decides by the first event, not a later one', [tip('a', 'http://h/foreign-first')], { accepted: null, rejected: 1, words: [other] }],
  ['a log that does not start with an inception is rejected', [tip('a', 'http://h/rotation')], { accepted: null, rejected: 1, words: ['not an inception'] }],
  ['a page that is not a log is rejected', [tip('a', 'http://h/page')], { accepted: null, rejected: 1, words: ['not a key event log'] }],
  ['a page that shows the identifier\'s inception is not the log', [tip('a', 'http://h/embedded')], { accepted: null, rejected: 1, words: ['not a key event log'] }],
  ['a json document that is not a key event is rejected', [tip('a', 'http://h/document')], { accepted: null, rejected: 1, words: ['not a key event log'] }],
  ['an https url is accepted', [tip('a', 'https://h/secure')], { accepted: 'https://h/secure', rejected: 0 }],
  ['a url of another scheme is rejected before it is fetched', [tip('a', 'ftp://h/ours')], { accepted: null, rejected: 1, words: ['not http or https'] }],
];

async function problemsOf(module) {
  const problems = [];
  for (const [name, tips, expected] of cases) {
    const outcome = await module.hunt({ about, tips, fetchText });
    const words = (expected.words ?? []).filter((word) => !outcome.rejections.some((rejection) => rejection.reason.includes(word)));
    if (outcome.accepted !== expected.accepted) problems.push(`${name}: accepted ${outcome.accepted}`);
    else if (outcome.rejections.length !== expected.rejected) problems.push(`${name}: ${outcome.rejections.length} rejections`);
    else if (words.length > 0) problems.push(`${name}: the rejections do not name ${words.join(', ')}`);
    else if ((expected.empty ?? false) !== outcome.empty) problems.push(`${name}: empty is ${outcome.empty}`);
  }
  return problems;
}

const mutants = [
  ['accepts any log whatever its identifier', 'found.identifier !== about', 'false'],
  ['reads the last event of a log, not the first', 'text.search(/\\S/)', "text.lastIndexOf('{')"],
  ['accepts a response that only contains a log', 'text.search(/\\S/)', "text.indexOf('{')"],
  ['accepts a log whose first event is not an inception', "event.t !== 'icp' && event.t !== 'dip'", 'false'],
  ['accepts a response that is no key event log', "!event.v.startsWith('KERI')", 'false'],
  ['treats an empty board as one with no matching tip', 'return { accepted: null, rejections, empty: true };', 'return { accepted: null, rejections, empty: false };'],
  ['stops at a url that cannot be fetched', "reason: `it cannot be fetched: ${failure.cause?.code ?? failure.message}` });\n      continue;", "reason: `it cannot be fetched: ${failure.cause?.code ?? failure.message}` });\n      break;"],
  ['stops at a tip that is no OOBI record', "rejections.push({ txin: tip.txin, url: null, reason: record.reason });\n      continue;", "rejections.push({ txin: tip.txin, url: null, reason: record.reason });\n      break;"],
  ['fetches any scheme', '/^https?:\\/\\//', '/^/'],
  ['forgets to name a foreign log', 'it serves the key event log of ${found.identifier}', 'it serves another log'],
  ['reports every tip as accepted when the first is read', 'else return { accepted: record.url, rejections, empty: false };', 'else return { accepted: tips[0].content, rejections, empty: false };'],
];

const scratch = mkdtempSync(join(tmpdir(), 'hm-'));
const failures = [];
let counter = 0;
const load = async (text) => {
  counter += 1;
  const path = join(scratch, `hunter-${counter}.mjs`);
  writeFileSync(path, text.replace("'./journey-lib.mjs'", JSON.stringify(libraryUrl)));
  return import(pathToFileURL(path).href);
};

try {
  const baseline = await problemsOf(await load(source));
  for (const problem of baseline) failures.push(`the hunter itself: ${problem}`);
  for (const [name, from, to] of mutants) {
    const occurrences = source.split(from).length - 1;
    if (occurrences !== 1) {
      failures.push(`mutant "${name}": its text occurs ${occurrences} times in the hunter, not once`);
      continue;
    }
    const caught = await problemsOf(await load(source.replace(from, () => to)));
    if (caught.length === 0) failures.push(`mutant "${name}" survives every case`);
    else console.log(`killed: ${name} (${caught[0]})`);
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

if (failures.length > 0) {
  for (const failure of failures) console.error(`HUNTER MUTANTS FAIL: ${failure}`);
  process.exit(1);
}
console.log(`HUNTER MUTANTS PASS: ${cases.length} cases hold on the hunter and ${mutants.length} mutants are each killed`);
