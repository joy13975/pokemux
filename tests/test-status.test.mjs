import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { EventEmitter } from 'node:events';
import { application } from '../server.mjs';
import { readTestStatus } from '../test-status.mjs';

async function statusFile(t, contents) {
  const dir = await mkdtemp(join(tmpdir(), 'pokemux-test-status-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const file = join(dir, 'status.json');
  if (contents !== undefined) await writeFile(file, typeof contents === 'string' ? contents : JSON.stringify(contents));
  return file;
}

const finished = { state: 'failed', commit: 'abc1234', startedAt: '2026-12-05T13:00:00Z', finishedAt: '2026-12-05T13:20:00Z', total: 65, failed: ['ScratchpadTests/testA'] };

test('no run recorded yet is null, not an error', async t => {
  assert.equal(await readTestStatus(await statusFile(t)), null);
});

test('a recorded run is returned as written', async t => {
  assert.deepEqual(await readTestStatus(await statusFile(t, finished)), finished);
});

test('a run in progress needs no finish time', async t => {
  const running = { state: 'running', commit: 'abc1234', startedAt: '2026-12-05T13:00:00Z', total: 65, failed: [] };
  assert.deepEqual(await readTestStatus(await statusFile(t, running)), running);
});

for (const [name, contents] of [
  ['unreadable JSON', '{not json'],
  ['an unknown state', { ...finished, state: 'green' }],
  ['no commit', { ...finished, commit: '' }],
  ['failed names that are not a list', { ...finished, failed: 'ScratchpadTests/testA' }],
  ['a passed run that lists failures', { ...finished, state: 'passed' }],
  ['a failed run that lists none', { ...finished, failed: [] }],
]) {
  test(`${name} is refused loudly`, async t => {
    await assert.rejects(readTestStatus(await statusFile(t, contents)), /test status/i);
  });
}

async function get(t, testStatusFile) {
  const auth = { require: () => ({ authenticated: true }), renew: async () => {}, session: () => ({ authenticated: true }), sameOrigin: () => {} };
  const server = application({ bridge: new EventEmitter(), auth, updates: null, testStatusFile });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  auth.origin = 'http://127.0.0.1:' + server.address().port;
  t.after(async () => { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); });
  return fetch(auth.origin + '/api/test-status');
}

test('GET /api/test-status serves the recorded run, and null before the first', async t => {
  const recorded = await get(t, await statusFile(t, finished));
  assert.deepEqual(await recorded.json(), finished);
  assert.equal(await (await get(t, await statusFile(t))).json(), null);
});

test('GET /api/test-status answers 502 and logs when the file is malformed', async t => {
  const errors = []; t.mock.method(console, 'error', (...args) => errors.push(args.join(' ')));
  const response = await get(t, await statusFile(t, '{not json'));
  assert.equal(response.status, 502);
  assert.match(errors.join('\n'), /test status unreadable/i);
});
