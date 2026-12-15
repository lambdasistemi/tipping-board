import { readFileSync } from 'node:fs';

// usage: check-linked.mjs EXECUTABLE
// The executable links no code of Singular's command-line library, which carried
// the signing and the submission the wallet library now owns. The registry library
// is still linked, and the check shows it is able to see it: an executable whose
// symbols were stripped would pass the first condition for the wrong reason.
const [path] = process.argv.slice(2);
if (!path) {
  console.error('usage: check-linked.mjs EXECUTABLE');
  process.exit(2);
}
const bytes = readFileSync(path);
const count = (needle) => {
  let found = 0;
  for (let at = bytes.indexOf(needle); at >= 0; at = bytes.indexOf(needle, at + needle.length)) found += 1;
  return found;
};
const command = count('SingularziCLIzi');
const registry = count('SingularziRegistryzi');
if (registry === 0) {
  console.log('LINKED FAIL: the executable shows no symbol of the registry library, so the check cannot see the command-line library either');
  process.exit(1);
}
if (command > 0) {
  console.log(`LINKED FAIL: ${command} symbols of Singular's command-line library are linked`);
  process.exit(1);
}
console.log(`LINKED PASS: no symbol of Singular's command-line library, ${registry} of the registry library`);
