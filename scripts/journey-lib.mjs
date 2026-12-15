export const nameOf = (modelName) => modelName.replace(/^hash-of-/, '');

export const tipKey = (tip) => JSON.stringify([tip.ref, tip.holder, tip.name, tip.content]);

export const sortedTips = (tips) => [...tips].sort((a, b) => a.ref - b.ref);

export function compareBoards(actualTips, expectedBoard) {
  const actual = sortedTips(actualTips).map(tipKey);
  const expected = sortedTips(expectedBoard.tips).map(tipKey);
  if (actual.length !== expected.length || actual.some((entry, index) => entry !== expected[index])) {
    return { ok: false, actual, expected };
  }
  return { ok: true, actual, expected };
}

export function unescapeContent(rendered) {
  if (!rendered.startsWith('text:')) return rendered;
  let out = '';
  const body = rendered.slice(5);
  for (let index = 0; index < body.length; index += 1) {
    const character = body[index];
    if (character !== '\\') {
      out += character;
      continue;
    }
    index += 1;
    const next = body[index];
    if (next === 'n') out += '\n';
    else if (next === 't') out += '\t';
    else if (next === 'r') out += '\r';
    else if (next === '\\') out += '\\';
    else if (next === 'u') {
      out += String.fromCharCode(Number.parseInt(body.slice(index + 1, index + 5), 16));
      index += 4;
    } else throw new Error(`an escape this reader does not know: \\${next}`);
  }
  return out;
}

export function parseReadLines(text) {
  return text
    .split('\n')
    .filter((line) => line.length > 0)
    .map((line) => {
      const first = line.indexOf('\t');
      const second = line.indexOf('\t', first + 1);
      if (first < 0 || second < 0) throw new Error(`a read line without three fields: ${line}`);
      const rest = line.slice(second + 1);
      if (rest.includes('\t')) throw new Error(`a content with a raw tab in a read row: ${line}`);
      return { txin: line.slice(0, first), address: line.slice(first + 1, second), content: unescapeContent(rest) };
    });
}

export function parseChangeLines(text) {
  return text
    .split('\n')
    .filter((line) => line.length > 0)
    .map((line) => {
      const fields = line.split('\t');
      if (fields.length < 5) throw new Error(`a change line without five fields: ${line}`);
      if (fields.length !== 5) throw new Error(`a change row with ${fields.length} fields: ${line}`);
      return { height: Number(fields[0]), transaction: fields[1], kind: fields[2], holder: fields[3], content: unescapeContent(fields[4]) };
    });
}

export const kindOfMove = { post: 'post', edit: 'edit', handOver: 'hand-over', burn: 'burn' };

export function mutations(tips) {
  const out = [];
  if (tips.length >= 1) {
    out.push(['content changed', tips.map((tip, index) => (index === 0 ? { ...tip, content: tip.content + ' ' } : tip))]);
    out.push(['holder swapped', tips.map((tip, index) => (index === 0 ? { ...tip, holder: tip.holder + 'x' } : tip))]);
    out.push(['name changed', tips.map((tip, index) => (index === 0 ? { ...tip, name: tip.name + 'x' } : tip))]);
    out.push(['tip dropped', tips.slice(1)]);
    out.push(['tip duplicated', [...tips, { ...tips[0], ref: 1000 }]]);
  }
  out.push(['phantom tip', [...tips, { ref: 999, holder: 'nobody', name: 'hash-of-nothing', content: 'none' }]]);
  return out;
}

export function selftest(corpus) {
  const problems = [];
  let identical = 0;
  let mutated = 0;
  let multi = 0;
  for (const [index, board] of corpus.boards.entries()) {
    const same = compareBoards(board.tips, board);
    if (!same.ok) problems.push(`board ${index} differs from itself`);
    else identical += 1;
    if (board.tips.length >= 2) multi += 1;
    for (const [label, tips] of mutations(board.tips)) {
      if (compareBoards(tips, board).ok) problems.push(`board ${index}: the mutant "${label}" was not detected`);
      else mutated += 1;
    }
  }
  if (identical < 10) problems.push(`only ${identical} boards compared: the corpus is too small to trust`);
  if (multi < 1) problems.push('no board with several tips: counting cannot be exercised');
  if (mutated < identical) problems.push('fewer mutants than boards');
  return { problems, identical, mutated, multi };
}

// The development chain records every exchange it has (independent-facade-sources.jsonl, one
// JSON value per line). What the node itself said of a transaction it was given is the exchange
// of that transaction whose source is an actual node submission; an answer of the facade that
// never reached the node (a source failure) is no word of the node.
export function nodeRefusalOf(exchanges, identity) {
  return exchanges
    .filter((exchange) => exchange.path === '/api/v1/submittx' && exchange.status === 400)
    .filter((exchange) => exchange.source?.kind === 'actual-node-submission' && exchange.source.transactionId === identity)
    .map((exchange) => String(exchange.source.result));
}

export function nodeRefusalSelftest() {
  const problems = [];
  const identity = 'a'.repeat(64);
  const node = { path: '/api/v1/submittx', status: 400, source: { kind: 'actual-node-submission', transactionId: identity, result: 'ApplyTxError PlutusFailure' } };
  const cases = [
    ['the node refused this transaction', [node], 1],
    ['the facade failed before the node and said so', [{ path: '/api/v1/submittx', status: 400, source: null }], 0],
    ['the node refused another transaction', [{ ...node, source: { ...node.source, transactionId: 'b'.repeat(64) } }], 0],
    ['the node accepted it', [{ ...node, status: 200 }], 0],
    ['an exchange on another path', [{ ...node, path: '/api/v1/tx_info' }], 0],
    ['nothing was recorded', [], 0],
  ];
  for (const [label, exchanges, found] of cases) {
    const got = nodeRefusalOf(exchanges, identity).length;
    if (got !== found) problems.push(`${label}: ${got} refusals found, ${found} expected`);
  }
  return problems;
}
