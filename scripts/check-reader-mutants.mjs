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
    name: 'drops burns from the classified changes',
    file: 'src/TipBoard/Changes.hs',
    from: '    burned = [change Burned tip | tip <- take burnedCount extraSpent]',
    to: '    burned = []',
  },
  {
    name: 'charges the fee once for every tip of a post',
    file: 'src/TipBoard/Transaction.hs',
    from: 'donation < policyFee policy * toInteger (length outputs\')',
    to: 'donation < policyFee policy',
  },
  {
    name: 'labels every unmatched spent tip a burn, whatever was minted',
    file: 'src/TipBoard/Changes.hs',
    from: '    burned = [change Burned tip | tip <- take burnedCount extraSpent]',
    to: '    burned = [change Burned tip | tip <- extraSpent]',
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
  const occurrences = source.split(mutant.from).length - 1;
  if (occurrences !== 1) {
    console.log(`MUTANT NOT APPLIED: "${mutant.name}" found ${occurrences} places in ${mutant.file}`);
    problems += 1;
    rmSync(directory, { recursive: true, force: true });
    continue;
  }
  writeFileSync(path, source.replace(mutant.from, mutant.to));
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
