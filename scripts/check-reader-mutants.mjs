import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const root = resolve(new URL('..', import.meta.url).pathname);
const runner = process.env.RUNNER ?? 'nix develop .#offchain --quiet -c bash scripts/run-unit-tests-interpreted.sh';

const mutants = [
  {
    name: 'counts units instead of outputs',
    file: 'src/TipBoard/Counting.hs',
    from: '        , holdsUnits policy name output >= 1\n',
    to: '        , _ <- [1 .. holdsUnits policy name output]\n',
  },
  {
    name: 'counts outputs with no inline datum',
    file: 'src/TipBoard/Counting.hs',
    from: '    _ -> Nothing\n\ncountTips',
    to: '    _ -> Just (ContentBytes mempty)\n\ncountTips',
  },
  {
    name: 'asks the history from the height itself, not after it',
    file: 'src/TipBoard/Changes.hs',
    from: 'Just (height + 1)',
    to: 'Just height',
  },
  {
    name: 'charges the fee once for every tip of a post',
    file: 'src/TipBoard/Transaction.hs',
    from: 'donation < policyFee policy * toInteger (length outputs\')',
    to: 'donation < policyFee policy',
  },
  {
    name: 'lists the outputs of a body whose script failed',
    file: 'src/TipBoard/Changes.hs',
    from: '    | not (scriptValid transaction) = []\n',
    to: '    | False = []\n',
  },
  {
    name: 'takes an output with no inline datum for a tip',
    file: 'src/TipBoard/Transaction.hs',
    from: '    | isNothing (inlineDatum output) =\n',
    to: '    | False =\n',
  },
  {
    name: 'writes a line break of the content into the row',
    file: 'src/TipBoard/Options.hs',
    from: "    '\\n' -> \"\\\\n\"\n",
    to: "    '\\n' -> \"\\n\"\n",
  },
  {
    name: 'pairs the tips of a reshaped transaction by position',
    file: 'src/TipBoard/Changes.hs',
    edits: [
      ['    | length spent > 1 || length created > 1 = [named Reshaped]\n', '    | False = [named Reshaped]\n'],
      ['        ([before], [after])\n', '        (before : _, after : _)\n'],
    ],
  },
  {
    name: 'names a burn without a burned unit',
    file: 'src/TipBoard/Changes.hs',
    from: '        ([_], []) | minted < 0 -> [named Burned]\n',
    to: '        ([_], []) -> [named Burned]\n',
  },
  {
    name: 'drops burns from the changes',
    file: 'src/TipBoard/Changes.hs',
    from: '        ([_], []) | minted < 0 -> [named Burned]\n',
    to: '        ([_], []) | minted < 0 -> []\n',
  },
  {
    name: 'names a post without a minted unit',
    file: 'src/TipBoard/Changes.hs',
    from: '        ([], [_]) | minted > 0 -> [named Posted]\n',
    to: '        ([], [_]) -> [named Posted]\n',
  },
  {
    name: 'takes an output holding only another policy for a tip',
    file: 'src/TipBoard/Transaction.hs',
    from: '        maybe\n            False\n            (any (> 0) . Map.elems)\n            (Map.lookup (policyId policy) assets)\n',
    to: '        any (any (> 0) . Map.elems) (Map.elems assets)\n',
  },
];

function attempt(directory) {
  const [command, ...rest] = runner.split(' ');
  return spawnSync(command, [...rest, directory], { cwd: root, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
}

function copyOffchain() {
  const directory = mkdtempSync(join(process.env.MUTANT_TMP ?? tmpdir(), 'mutant-'));
  cpSync(join(root, 'offchain'), directory, { recursive: true });
  return directory;
}

let problems = 0;
const control = copyOffchain();
const controlRun = attempt(control);
if (controlRun.status !== 0) {
  console.log(`CONTROL FAIL: the unmutated tests do not pass\n${controlRun.stdout}\n${controlRun.stderr}`);
  process.exit(1);
}
console.log(`control: the unmutated tests pass (${(controlRun.stdout.match(/(\d+) examples?/) ?? [])[0] ?? 'examples ran'})`);
rmSync(control, { recursive: true, force: true });

for (const mutant of mutants) {
  const directory = copyOffchain();
  const path = join(directory, mutant.file);
  const source = readFileSync(path, 'utf8');
  const edits = mutant.edits ?? [[mutant.from, mutant.to]];
  const missing = edits.filter(([from]) => source.split(from).length - 1 !== 1);
  if (missing.length > 0) {
    console.log(`MUTANT NOT APPLIED: "${mutant.name}" did not find exactly one place for ${missing.length} of its edits in ${mutant.file}`);
    problems += 1;
    rmSync(directory, { recursive: true, force: true });
    continue;
  }
  writeFileSync(path, edits.reduce((text, [from, to]) => text.replace(from, to), source));
  const result = attempt(directory);
  const summary = result.stdout.match(/(\d+) examples?, (\d+) failures?/);
  const failed = summary && Number(summary[2]) > 0 ? (result.stdout.match(/^\s+\d+\) .*$/gm) ?? [`${summary[2]} failures`]).map((line) => line.trim()) : [];
  if (result.status === 0) {
    console.log(`MUTANT SURVIVED: "${mutant.name}"`);
    problems += 1;
  } else if (failed.length === 0) {
    console.log(`MUTANT BROKE THE BUILD, NOT A TEST: "${mutant.name}"\n${result.stdout.slice(-600)}\n${result.stderr.slice(-600)}`);
    problems += 1;
  } else {
    console.log(`killed: "${mutant.name}" by ${failed.length} failing examples, first: ${failed[0]}`);
  }
  rmSync(directory, { recursive: true, force: true });
}
if (problems > 0) process.exit(1);
console.log(`MUTANTS PASS: ${mutants.length} mutants, each killed by a failing test`);
