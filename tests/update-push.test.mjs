import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { test } from 'node:test';
import { application } from '../server.mjs';

async function listen(t, updates, restart = () => {}) {
  const bridge = new EventEmitter();
  bridge.connected = true; bridge.connect = async () => {}; bridge.observeMetadata = () => {}; bridge.target = async () => {};
  bridge.watch = (_target, deliver) => { deliver({ format: 'cmux.render-grid.v1', full: true, render_epoch: 'e', render_revision: 1, rows: 1, columns: 4, row_spans: [] }); return () => {}; };
  const auth = { require: () => ({ authenticated: true }), renew: async () => {}, session: () => ({ authenticated: true }), sameOrigin: () => {} };
  const server = application({ bridge, auth, updates, restart });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  auth.origin = 'http://127.0.0.1:' + server.address().port;
  t.after(async () => { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); });
  return auth.origin + '/api/events?workspace=test&surface=test';
}
async function* events(response) {
  let pending = '';
  for await (const chunk of response.body.pipeThrough(new TextDecoderStream())) {
    pending += chunk;
    let end;
    while ((end = pending.indexOf('\n\n')) >= 0) {
      const [event, data] = pending.slice(0, end).split('\n'); pending = pending.slice(end + 2);
      if (event.startsWith('event: ')) yield [event.slice(7), JSON.parse(data.slice(6))];
    }
  }
}
const status = (revision, state = 'current') => ({ running: 'a'.repeat(40), local: 'a'.repeat(40), origin: { state, ref: 'refs/heads/main', revision, commits: state === 'ahead' ? 1 : 0 } });
const next = async (stream, name) => { for (;;) { const { value, done } = await stream.next(); assert.ok(!done, 'stream ended before ' + name); if (value[0] === name) return value[1]; } };

test('an open stream gets the update status when it opens and whenever the status changes, once per change', async t => {
  const listeners = new Set(); let current = status('b'.repeat(40));
  const updates = { running: 'a'.repeat(40), check: async () => current, subscribe: listener => { listeners.add(listener); return () => listeners.delete(listener); } };
  const response = await fetch(await listen(t, updates), { signal: AbortSignal.timeout(5000) });
  const stream = events(response);
  assert.deepEqual(await next(stream, 'update.status'), current, 'The status arrives as the stream opens');
  const ahead = status('c'.repeat(40), 'ahead');
  for (const listener of listeners) { listener(current); listener(ahead); listener(ahead); }
  assert.deepEqual(await next(stream, 'update.status'), ahead, 'An unchanged status is not sent again');
  for (const listener of listeners) listener(status('d'.repeat(40), 'ahead'));
  assert.equal((await next(stream, 'update.status')).origin.revision, 'd'.repeat(40));
  await stream.return();
  await new Promise(resolve => setTimeout(resolve, 100));
  assert.equal(listeners.size, 0, 'Closing the stream stops its subscription');
});

test('a failing update check is logged and leaves the stream open', async t => {
  const errors = []; t.mock.method(console, 'error', (...args) => errors.push(args.join(' ')));
  const updates = { running: 'a'.repeat(40), check: async () => { throw new Error('origin unreachable'); }, subscribe: () => () => {} };
  const response = await fetch(await listen(t, updates), { signal: AbortSignal.timeout(5000) });
  const stream = events(response);
  await next(stream, 'terminal.render_grid');
  await new Promise(resolve => setTimeout(resolve, 100));
  assert.ok(errors.some(line => line.includes('origin unreachable')));
  await stream.return();
});

test('POST /api/update applies the update, answers, and only then restarts the process', async t => {
  const order = [];
  const updates = { running: 'a'.repeat(40), canRestart: true, check: async () => status('b'.repeat(40)), subscribe: () => () => {}, apply: async () => { order.push('apply'); } };
  const origin = (await listen(t, updates, () => order.push('restart'))).replace(/\/api\/events.*/, '');
  const response = await fetch(origin + '/api/update', { method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' }, body: '{}' });
  assert.deepEqual(await response.json(), { restarting: true });
  await new Promise(resolve => setTimeout(resolve, 50));
  assert.deepEqual(order, ['apply', 'restart']);
});

test('POST /api/update reports why it failed and does not restart', async t => {
  t.mock.method(console, 'error', () => {});
  const order = [];
  const updates = { running: 'a'.repeat(40), canRestart: true, check: async () => status('b'.repeat(40)), subscribe: () => () => {}, apply: async () => { throw new Error('error: Your local changes would be overwritten'); } };
  const origin = (await listen(t, updates, () => order.push('restart'))).replace(/\/api\/events.*/, '');
  const response = await fetch(origin + '/api/update', { method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' }, body: '{}' });
  assert.equal(response.status, 409);
  assert.match((await response.json()).error, /local changes would be overwritten/);
  assert.deepEqual(order, []);
});
