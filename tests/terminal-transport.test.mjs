import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { test } from 'node:test';
import { RenderGrid } from '../grid.mjs';
import { application } from '../server.mjs';

const grid = {
  format: 'cmux.render-grid.v1', full: true, render_epoch: 'test', render_revision: 1,
  rows: 2, columns: 12, active_screen: 'primary', scrollback_rows: 1,
  row_spans: [{row: 0, column: 0, text: 'hello', style_id: 1}, {text: '日本', style_id: 1, column: 2, row: 1}],
  scrollback_spans: [{row: 0, column: 0, text: 'old'}, {row: 0, column: 3, text: '!', style_id: 1}],
  styles: [{id: 1, foreground: '#fefefe', bold: true}], cursor: {row: 1, column: 4}
};

async function listen(t) {
  const bridge = new EventEmitter();
  bridge.connected = true;
  bridge.connect = async () => {};
  bridge.observeMetadata = () => {};
  bridge.target = async () => {};
  bridge.watch = (_target, deliver) => { deliver(grid); return () => {}; };
  const auth = {require: () => ({authenticated: true}), renew: async () => {}, session: () => ({authenticated: true})};
  const server = application({bridge, auth});
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  auth.origin = 'http://127.0.0.1:' + server.address().port;
  t.after(async () => { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); });
  return {bridge, url: auth.origin + '/api/events?workspace=test&surface=test'};
}

async function* events(response) {
  let pending = '';
  for await (const chunk of response.body.pipeThrough(new TextDecoderStream())) {
    pending += chunk;
    let end;
    while ((end = pending.indexOf('\n\n')) >= 0) {
      const [event, data] = pending.slice(0, end).split('\n');
      pending = pending.slice(end + 2);
      yield [event, JSON.parse(data.slice('data: '.length))];
    }
  }
}

test('Safari receives a compact full grid and a subsequent workspace event while the Brotli stream stays open', async t => {
  const {bridge, url} = await listen(t);
  const response = await fetch(url + '&grid=columns-v1', {headers: {'Accept-Encoding': 'gzip, deflate, br, zstd'}, signal: AbortSignal.timeout(3000)});
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('content-encoding'), 'br');
  const stream = events(response);
  const [name, frame] = (await stream.next()).value;
  assert.equal(name, 'event: terminal.render_grid');
  assert.ok(!Array.isArray(frame.row_spans), 'compact peers should not receive one object per span');
  const expected = new RenderGrid(), actual = new RenderGrid();
  expected.apply(grid);
  actual.apply(frame);
  assert.deepEqual(actual, expected);
  const tree = {windows: [{id: 'second'}]};
  bridge.emit('event', {topic: 'workspace.updated', payload: tree});
  assert.deepEqual((await stream.next()).value, ['event: workspace.updated', tree]);
  await stream.return();
});

test('older clients keep the full grid and can decline Brotli or all compression', async t => {
  const {url} = await listen(t);
  for (const [offer, encoding] of [['br;q=0, gzip', 'gzip'], ['identity', null]]) {
    const response = await fetch(url, {headers: {'Accept-Encoding': offer}, signal: AbortSignal.timeout(3000)});
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('content-encoding'), encoding);
    const stream = events(response);
    assert.deepEqual((await stream.next()).value, ['event: terminal.render_grid', grid]);
    await stream.return();
  }
});
