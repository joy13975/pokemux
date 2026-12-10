import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHash, generateKeyPairSync, randomBytes, sign } from 'node:crypto';
import { EventEmitter } from 'node:events';
import { isoCBOR } from '@simplewebauthn/server/helpers';
import { Passkeys } from '../auth.mjs';
import { application } from '../server.mjs';
import { mkdir, unlink, writeFile, readFile, stat } from 'node:fs/promises';
const encode = bytes => Buffer.from(bytes).toString('base64url');
const hash = bytes => createHash('sha256').update(bytes).digest();
test('HTTP authentication verifies signed passkeys, one-use challenge, origin, owner bootstrap and terminal access', async t => {
  let now = Date.now(); const clock = t.mock.method(Date, 'now', () => now);
  const key = generateKeyPairSync('ec', { namedCurve: 'prime256v1' }), jwk = key.publicKey.export({ format: 'jwk' }), id = randomBytes(24);
  const cose = isoCBOR.encode(new Map([[1, 2], [3, -7], [-1, 1], [-2, Buffer.from(jwk.x, 'base64url')], [-3, Buffer.from(jwk.y, 'base64url')]]));
  const file = new URL(`../state/auth-test-${encode(id)}.json`, import.meta.url);
  await mkdir(new URL('../state/', import.meta.url), { recursive: true, mode: 0o700 });
  await writeFile(file, '[]', { mode: 0o600 });
  const bridge = new EventEmitter(); bridge.connected = true; let delivered = 0;
  bridge.action = async body => { delivered++; return { text: body.text }; };
  let auth = new Passkeys({ origin: 'http://localhost', ownerLogin: 'owner@example.invalid', file }); await auth.initialize();
  const server = application({ bridge, auth, origin: 'http://localhost' }); await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const origin = `http://localhost:${server.address().port}`; auth.origin = origin;
  // The origin object passed to the app only supplies host validation, so use that same runtime origin.
  server.close(); await new Promise(resolve => server.once('close', resolve));
  let app = application({ bridge, auth, origin }); await new Promise(resolve => app.listen(Number(new URL(origin).port), '127.0.0.1', resolve));
  let cookie = '', setCookie = '';
  const post = async (path, body = {}, extra = {}) => {
    const r = await fetch(origin + '/api/' + path, { method: 'POST', headers: { Origin: origin, Cookie: cookie, 'Content-Type': 'application/json', ...extra }, body: JSON.stringify(body) });
    if (r.headers.get('set-cookie')) { setCookie = r.headers.get('set-cookie'); cookie = setCookie.split(';')[0]; }
    return { status: r.status, value: await r.json() };
  };
  try {
    assert.equal((await post('action', { text: 'blocked' })).status, 401); assert.equal(delivered, 0);
    assert.equal((await post('passkey/register-options')).status, 403);
    assert.equal((await post('passkey/register-options', {}, { 'tailscale-user-login': 'wrong@example.invalid' })).status, 403);
    const options = (await post('passkey/register-options', {}, { 'tailscale-user-login': 'owner@example.invalid' })).value;
    const client = Buffer.from(JSON.stringify({ type: 'webauthn.create', origin, challenge: options.challenge }));
    const length = Buffer.alloc(2); length.writeUInt16BE(id.length);
    const data = Buffer.concat([hash('localhost'), Buffer.from([0x45]), Buffer.alloc(4), Buffer.alloc(16), length, id, Buffer.from(cose)]);
    const registration = { id: encode(id), rawId: encode(id), type: 'public-key', response: { clientDataJSON: encode(client), attestationObject: encode(isoCBOR.encode(new Map([['fmt', 'none'], ['authData', data], ['attStmt', new Map()]]))), transports: ['internal'] }, clientExtensionResults: {} };
    assert.equal((await post('passkey/register-verify', registration, { 'tailscale-user-login': 'owner@example.invalid' })).status, 200);
    assert.equal((await post('passkey/register-verify', registration)).status, 400);
    assert.equal((await post('action', { text: 'authorized' }, { Origin: 'https://attacker.invalid' })).status, 403); assert.equal(delivered, 0);
    assert.equal((await post('action', { text: 'authorized' })).status, 200); assert.equal(delivered, 1);
    await post('logout'); assert.equal((await post('action')).status, 401);
    for (const failure of ['signature', 'challenge', 'origin', 'rp', 'verification']) {
      const login = (await post('passkey/login-options')).value;
      const data = Buffer.from(JSON.stringify({ type: 'webauthn.get', origin: failure === 'origin' ? 'https://attacker.invalid' : origin, challenge: failure === 'challenge' ? encode(randomBytes(32)) : login.challenge }));
      const authenticator = Buffer.concat([hash(failure === 'rp' ? 'attacker.invalid' : 'localhost'), Buffer.from([failure === 'verification' ? 1 : 5]), Buffer.from([0,0,0,1])]);
      const privateKey = failure === 'signature' ? generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).privateKey : key.privateKey;
      const forged = { id: encode(id), rawId: encode(id), type: 'public-key', response: { clientDataJSON: encode(data), authenticatorData: encode(authenticator), signature: encode(sign('sha256', Buffer.concat([authenticator, hash(data)]), privateKey)), userHandle: null }, clientExtensionResults: {} };
      assert.equal((await post('passkey/login-verify', forged)).status, 403, failure);
      assert.equal((await post('action')).status, 401, failure); assert.equal(delivered, 1);
    }
    const login = (await post('passkey/login-options')).value;
    const loginClient = Buffer.from(JSON.stringify({ type: 'webauthn.get', origin, challenge: login.challenge }));
    const counter = Buffer.alloc(4); counter.writeUInt32BE(1);
    const authenticator = Buffer.concat([hash('localhost'), Buffer.from([5]), counter]);
    const assertion = { id: encode(id), rawId: encode(id), type: 'public-key', response: { clientDataJSON: encode(loginClient), authenticatorData: encode(authenticator), signature: encode(sign('sha256', Buffer.concat([authenticator, hash(loginClient)]), key.privateKey)), userHandle: null }, clientExtensionResults: {} };
    assert.equal((await post('passkey/login-verify', assertion)).status, 200);
    assert.equal((await post('action', { text: 'after-login' })).status, 200);
    assert.equal(auth.credentials[0].counter, 1);
    const signedInCookie = cookie, expiry = auth.session({ headers: { cookie } }).expires;
    const maxAge = () => Number(/; Max-Age=(\d+)/.exec(setCookie)[1]) * 1000;
    assert.equal(maxAge(), expiry - now, 'The cookie lives as long as the login');
    const restart = async () => {
      app.closeAllConnections(); await new Promise(resolve => app.close(resolve));
      auth = new Passkeys({ origin, ownerLogin: 'owner@example.invalid', file }); await auth.initialize();
      app = application({ bridge, auth }); await new Promise(resolve => app.listen(Number(new URL(origin).port), '127.0.0.1', resolve));
    };
    await restart();
    assert.equal((await post('action', { text: 'after-restart' })).status, 200, 'Verified login must survive bridge restart');
    assert.equal(auth.session({ headers: { cookie } }).expires, expiry, 'Restart must not extend expiry');
    assert.equal((await fetch(origin + '/', { headers: { Cookie: cookie }, redirect: 'manual' })).status, 200);
    const sessionFile = new URL(file.href + '.sessions');
    assert.equal((await stat(sessionFile)).mode & 0o777, 0o600);
    const persisted = await readFile(sessionFile, 'utf8');
    assert.equal(persisted.includes('challenge'), false, 'Never persist passkey challenges');
    cookie = '';
    await post('passkey/login-options');
    const pendingCookie = cookie;
    await restart();
    assert.equal((await post('action')).status, 401, 'Pending login cannot become authenticated after restart');
    assert.equal((await post('passkey/login-verify', assertion)).status, 400, 'Pending challenge must expire at restart');
    cookie = signedInCookie;
    now = expiry - 1;
    assert.equal((await post('action')).status, 200, 'Login remains valid until it expires');
    const renewed = auth.session({ headers: { cookie } }).expires;
    assert.ok(renewed > expiry, 'Using the login renews it');
    assert.equal(maxAge(), renewed - now, 'The renewed cookie lives as long as the renewed login');
    await restart();
    assert.equal(auth.session({ headers: { cookie } }).expires, renewed, 'Renewal survives restart');
    now = renewed;
    assert.equal((await post('action')).status, 401, 'An unused login expires');
    await restart();
    assert.equal((await post('action')).status, 401, 'Expired login stays expired after restart');
    clock.mock.restore();
    await restart();
    cookie = signedInCookie;
    assert.equal((await post('logout')).status, 200);
    await restart();
    cookie = signedInCookie;
    assert.equal((await post('action')).status, 401, 'Logout must remain revoked after restart');
    cookie = pendingCookie;
    assert.equal((await post('action')).status, 401);
  } finally { app.closeAllConnections(); await new Promise(resolve => app.close(resolve)); await unlink(file); await unlink(new URL(file.href + '.sessions')).catch(error => { if (error.code !== 'ENOENT') throw error; }); }
});

test('client diagnostics require authentication and origin and reject content-bearing fields',async t=>{
 const bridge=new EventEmitter();bridge.connected=false;
 const auth=new Passkeys({origin:'http://localhost',ownerLogin:'fixture',file:new URL('../state/unused-diagnostic-fixture.json',import.meta.url)});auth.credentials=[];
 const session='a'.repeat(64);auth.sessions.set(session,{authenticated:true,expires:Date.now()+60000});
 const app=application({bridge,auth});await new Promise(resolve=>app.listen(0,'127.0.0.1',resolve));auth.origin=`http://localhost:${app.address().port}`;
 const logged=[];t.mock.method(console,'info',(...values)=>logged.push(values));
 const data={page:'12345678-1234-1234-1234-123456789abc',event:'hide',mode:'custom',focus:'terminal',hidden:false,typing:true,order:1,at:3,callsite:[73,187]};
 const post=(value,headers={})=>fetch(auth.origin+'/api/client-diagnostic',{method:'POST',headers:{Origin:auth.origin,Cookie:'pokemux='+session,'Content-Type':'application/json',...headers},body:JSON.stringify(value)});
 try{
  assert.equal((await post(data,{Cookie:''})).status,401);assert.equal(logged.length,0);
  assert.equal((await post(data,{Origin:'https://other.invalid'})).status,403);assert.equal(logged.length,0);
  for(const bad of [{...data,text:'PRIVATE_CLIPBOARD'}, {...data,event:'PRIVATE_TERMINAL'}, {...data,focus:'PRIVATE_TEXT'}, {...data,toString:'PRIVATE_TEXT'}])assert.equal((await post(bad)).status,400);
  assert.equal(logged.length,0);
  const response=await post(data);assert.equal(response.status,200);assert.equal((await response.json()).recorded,true);
  assert.equal(logged.length,1);assert.deepEqual(JSON.parse(logged[0][1]).callsite,data.callsite);assert.equal(JSON.stringify(logged).includes('PRIVATE_'),false);
  for(const event of ['touchstart','touchend','touchcancel']){
   const target=event==='touchstart'?'shortcut':'keyboard',raw={...data,event,target,hit:target,touch:4,eventAt:1,x:192,y:602,contacts:1,hasKey:true,prevented:false};
   assert.equal((await post(raw)).status,200);assert.equal((await post({...raw,key:'PRIVATE_TYPED_KEY'})).status,400);
  }
  assert.equal(logged.length,4);assert.equal(JSON.stringify(logged).includes('PRIVATE_'),false);
  const layout={...data,event:'keyboard-layout',rects:[[0,550,428,329],[1,556,42,58]]},move={...data,event:'touchmove',touch:2,x:22,y:583,eventAt:140};
  for(const bad of [[],Array(65).fill(data),[data,{...move,text:'PRIVATE_TYPED_TEXT'}],[{...layout,rects:[['PRIVATE_TEXT',0,1,1]]}],[{...layout,rects:[[0,1,2]]}],[{...layout,rects:Array(65).fill([0,0,1,1])}]])assert.equal((await post(bad)).status,400);
  assert.equal(logged.length,4,'Reject the entire batch before recording any valid prefix');
  assert.equal((await post([layout,move])).status,200);assert.equal(logged.length,6);assert.deepEqual(JSON.parse(logged[4][1]).rects,layout.rects);assert.equal(JSON.parse(logged[5][1]).touch,2);assert.equal(JSON.stringify(logged).includes('PRIVATE_'),false);
  const geometry={...data,event:'terminal-gesture',gesture:'pinch',contacts:2,rects:[[0,46,390,600],[13,46,720,600]]};assert.equal((await post(geometry)).status,200);assert.equal((await post({...geometry,gesture:'PRIVATE_TERMINAL'})).status,400);assert.equal((await post({...geometry,text:'PRIVATE_TERMINAL'})).status,400);
  const scratch={...data,event:'floating-action',functionKind:'scratchpad'};assert.equal((await post(scratch)).status,200);assert.equal((await post({...scratch,text:'PRIVATE_DRAFT'})).status,400);assert.equal(JSON.stringify(logged).includes('PRIVATE_DRAFT'),false);

  const bootstrap={...data,event:'bootstrap',phase:'initial',width:840,height:1688,scale:.5,rects:[[0,0,840,1688],[0,0,1680,1688]]};assert.equal((await post(bootstrap)).status,200);assert.deepEqual(JSON.parse(logged.at(-1)[1]).rects,bootstrap.rects);for(const phase of ['PRIVATE_TEXT','constructor'])assert.equal((await post({...bootstrap,phase})).status,400);

 }finally{app.closeAllConnections();await new Promise(resolve=>app.close(resolve))}
});
