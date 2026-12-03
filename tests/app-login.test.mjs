import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHash, randomBytes } from 'node:crypto';
import { EventEmitter } from 'node:events';
import { Passkeys } from '../auth.mjs';
import { application } from '../server.mjs';

const verifierFor = () => randomBytes(32).toString('base64url');
const challengeFor = verifier => createHash('sha256').update(verifier).digest('base64url');

async function fixture(t) {
  let now = Date.now(); t.mock.method(Date, 'now', () => now);
  const auth = new Passkeys({ origin: 'http://localhost', ownerLogin: 'fixture', file: new URL('../state/unused-app-login-fixture.json', import.meta.url) });
  auth.credentials = [];
  auth.persistSessions = async () => {};
  const safari = 'b'.repeat(64);
  auth.sessions.set(safari, { authenticated: true, expires: now + 3600000 });
  const app = application({ bridge: Object.assign(new EventEmitter(), { connected: false }), auth });
  await new Promise(resolve => app.listen(0, '127.0.0.1', resolve));
  auth.origin = `http://localhost:${app.address().port}`;
  const post = (path, body, { cookie = '', origin = auth.origin } = {}) =>
    fetch(auth.origin + '/api/' + path, { method: 'POST', headers: { ...(origin && { Origin: origin }), ...(cookie && { Cookie: cookie }), 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  const issueCode = async challenge => (await (await post('app/code', { challenge }, { cookie: 'pokemux=' + safari })).json()).code;
  return { auth, app, post, issueCode, safari, advance: ms => { now += ms; }, close: () => { app.closeAllConnections(); return new Promise(resolve => app.close(resolve)); } };
}

test('app login hands a Safari passkey session to the app through a one-use code bound to a secret', async t => {
  const { auth, post, issueCode, close } = await fixture(t);
  try {
    const verifier = verifierFor(), challenge = challengeFor(verifier);
    const code = await issueCode(challenge);
    assert.match(code, /^[a-f0-9]{64}$/);
    const exchange = await post('app/exchange', { code, verifier });
    assert.equal(exchange.status, 200);
    const cookie = exchange.headers.get('set-cookie').split(';')[0];
    assert.notEqual(cookie, 'pokemux=' + 'b'.repeat(64), 'The app gets its own session, not the Safari one');
    assert.match(exchange.headers.get('set-cookie'), /HttpOnly/);
    const status = await fetch(auth.origin + '/api/auth', { headers: { Cookie: cookie } });
    assert.equal((await status.json()).authenticated, true);
    assert.equal((await post('app/exchange', { code, verifier })).status, 400, 'A code works once');
  } finally { await close(); }
});

test('app login rejects unauthenticated, malformed, wrong-secret, expired, cross-origin and flooded requests', async t => {
  const { post, issueCode, advance, close } = await fixture(t);
  try {
    const verifier = verifierFor(), challenge = challengeFor(verifier);
    assert.equal((await post('app/code', { challenge })).status, 401, 'The code needs a signed-in Safari session');
    assert.equal((await post('app/code', { challenge: 'short' }, { cookie: 'pokemux=' + 'b'.repeat(64) })).status, 400);
    assert.equal((await post('app/exchange', { code: 'f'.repeat(64), verifier })).status, 400, 'Unknown code');

    const burned = await issueCode(challenge);
    assert.equal((await post('app/exchange', { code: burned, verifier: verifierFor() })).status, 403, 'Wrong secret');
    assert.equal((await post('app/exchange', { code: burned, verifier })).status, 400, 'A wrong secret burns the code');

    const stale = await issueCode(challenge);
    advance(60001);
    assert.equal((await post('app/exchange', { code: stale, verifier })).status, 400, 'Expired code');

    const crossOrigin = await issueCode(challenge);
    assert.equal((await post('app/exchange', { code: crossOrigin, verifier }, { origin: 'https://attacker.invalid' })).status, 403);
    assert.equal((await post('app/exchange', { code: crossOrigin, verifier }, { origin: '' })).status, 403, 'Origin header is required');

    for (let i = 0; i < 16; i++) await issueCode(challenge);
    assert.equal((await post('app/code', { challenge }, { cookie: 'pokemux=' + 'b'.repeat(64) })).status, 429);
  } finally { await close(); }
});
