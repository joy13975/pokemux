import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CmuxBridge, RequestError } from '../bridge.mjs';
import { application } from '../server.mjs';
import { RenderGrid } from '../grid.mjs';
test('SSE cold attach delivers ordered full snapshots and releases its local reader on close', async () => {
  const bridge = new CmuxBridge(); bridge.connected = true; bridge.target = async () => {}; bridge.connect = async () => {}; bridge.observeMetadata = () => {};
  let replay, requested, count = 0;
  const waiting = new Promise(resolve => replay = resolve);
  const baseline = { format:'cmux.render-grid.v1', surface_id:'owned', render_epoch:'owned-epoch', full:true, render_revision:1, rows:3, columns:20, row_spans:[{row:0,column:0,text:'before'}] };
  bridge.rpc = async (method, params) => { requested = params; return ++count === 1 ? waiting : {workspace_id:'owned',surface_id:'owned',render_grid:{...baseline, render_revision:2, row_spans:[{row:0,column:0,text:'after'}]}}; };
  const auth = { origin: 'http://localhost', session: () => ({ authenticated: true }), require: () => ({ authenticated: true }), renew: async () => {} };
  const server = application({ bridge, auth }); await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  auth.origin = `http://localhost:${server.address().port}`;
  const abort = new AbortController();
  try {
    const fetching = fetch(auth.origin + '/api/events?workspace=owned&surface=owned', { signal: abort.signal });
    const deadline = Date.now() + 1000;
    while (!requested && Date.now() < deadline) await new Promise(resolve => setTimeout(resolve, 1));
    assert.ok(requested, 'Replay requested by accepted SSE connection'); assert.equal(count,1);
    replay({workspace_id:'owned',surface_id:'owned',render_grid:baseline});
    const response = await fetching, reader = response.body.getReader();
    let text='', events=[];
    const timer=setTimeout(()=>abort.abort(),1000);
    try { while(events.length<2){text+=new TextDecoder().decode((await reader.read()).value);events=text.split('\n\n').filter(s=>s.startsWith('event: terminal.render_grid')).map(s=>JSON.parse(s.split('data: ')[1]));} }
    finally {clearTimeout(timer);}
    assert.equal(events[0].full, true); assert.equal(requested.anchor, 'screen');
    const grid=new RenderGrid();for(const frame of events)grid.apply(frame);
    assert.equal(grid.revision,2);assert.equal(grid.screen[0][0].text,'after');
    abort.abort();await new Promise(r=>setTimeout(r,100));assert.equal(bridge.watches.size,0);
  } finally { abort.abort(); bridge.close(); server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); }
});

test('an SSE request disconnected during target validation never starts a terminal reader', async () => {
  const bridge = new CmuxBridge(); bridge.connected = true; bridge.connect = async () => {}; bridge.observeMetadata = () => {};
  let releaseTarget, enteredTarget, readers = 0;
  const entered = new Promise(resolve => enteredTarget = resolve);
  bridge.target = () => { enteredTarget(); return new Promise(resolve => releaseTarget = resolve); };
  bridge.watch = () => { readers++; return () => readers--; };
  const auth = { origin:'http://localhost', session:()=>({authenticated:true}), require:()=>({authenticated:true}), renew: async () => {} };
  const server = application({bridge,auth}); await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  auth.origin = `http://localhost:${server.address().port}`;
  const abort = new AbortController();
  const closed = new Promise(resolve=>server.once('request',(_req,res)=>res.once('close',resolve)));
  const fetching = fetch(auth.origin+'/api/events?workspace=owned&surface=owned',{signal:abort.signal}).catch(error=>error);
  try {
    await entered; abort.abort(); await closed; releaseTarget();
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(readers,0,'Disconnected requests must not start a polling reader');
  } finally { releaseTarget?.(); abort.abort(); await fetching; bridge.close(); server.closeAllConnections(); await new Promise(resolve=>server.close(resolve)); }
});

test('large cold replay remains connected and delivers subsequent terminal changes', async () => {
  const bridge = new CmuxBridge(); bridge.connected = true; bridge.target = async () => {}; bridge.connect = async () => {}; bridge.observeMetadata = () => {};
  let captures=0;
  bridge.rpc = async () => ({workspace_id:'owned',surface_id:'owned',render_grid:{format:'cmux.render-grid.v1',surface_id:'owned',render_epoch:'large',render_revision:++captures,full:true,rows:3,columns:80,history_rows:4000,scrollback_rows:4000,scrollback_spans:Array.from({length:4000},(_,row)=>({row,column:0,text:'x'.repeat(80)})),row_spans:[{row:0,column:0,text:captures===1?'before':'after'}]}});
  const auth={origin:'http://localhost',session:()=>({authenticated:true}),require:()=>({authenticated:true}), renew: async () => {}};
  const server=application({bridge,auth}); await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));auth.origin=`http://localhost:${server.address().port}`;
  const abort=new AbortController(),timeout=setTimeout(()=>abort.abort(),3000);
  try {
    const response=await fetch(auth.origin+'/api/events?workspace=owned&surface=owned',{signal:abort.signal}),reader=response.body.getReader();
    let output='',events=[];
    while(events.length<2){const chunk=await reader.read();assert.equal(chunk.done,false,'Backpressure must not end a healthy stream');output+=new TextDecoder().decode(chunk.value);events=output.split('\n\n').slice(0,-1).filter(s=>s.startsWith('event: terminal.render_grid')).map(s=>JSON.parse(s.split('data: ')[1]));}
    assert.equal(events[0].scrollback_spans.length,4000);assert.equal(events[1].row_spans[0].text,'after');
  } finally {clearTimeout(timeout);abort.abort();bridge.close();server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}
});

test('a phone viewport can reconnect cmux before the stream comes back',async()=>{
 const bridge=new CmuxBridge();
 bridge.connected=false;
 bridge.rpc=async method=>{assert.equal(method,'system.ping');return {pong:true}};
 bridge.action=async data=>{assert.equal(bridge.connected,true);assert.equal(data.action,'viewport');return {columns:52,rows:42}};
 const auth={origin:'http://localhost',require:()=>({authenticated:true}), renew: async () => {},sameOrigin(){}};
 const server=application({bridge,auth});
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 auth.origin=`http://localhost:${server.address().port}`;
 try{
  const response=await fetch(auth.origin+'/api/action',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'viewport'})});
  assert.equal(response.status,200,'Sizing recovers even if its request beats the SSE reconnect');
  assert.deepEqual(await response.json(),{columns:52,rows:42});
 }finally{bridge.close();await new Promise(resolve=>server.close(resolve))}
});

test('phone sizing covers a background gap and stops after Mac reclaim, expiry or explicit release',async t=>{
 t.mock.timers.enable({apis:['setTimeout','Date']});
 const advance=async seconds=>{for(let i=0;i<seconds;i++){t.mock.timers.tick(1000);await new Promise(setImmediate)}};
 const bridge=new CmuxBridge(),calls=[];
 const target={workspace_id:'11111111-1111-4111-8111-111111111111',surface_id:'22222222-2222-4222-8222-222222222222'};
 const client_id='33333333-3333-4333-8333-333333333333';
 const mac={id:'mac',priority_key:'owner/mac/desktop',counts:true};
 let policy={mode:'smallest',priority:[]},phone,phoneReportedAt;
 const state=(cols=99,rows=35)=>({policy,cols,rows,participants:phone?[mac,phone]:[mac]});
 bridge.target=async()=>({});
 bridge.rpc=async(method,params)=>{
  calls.push([method,params]);
  if(method==='terminal.size_policy.set')policy={mode:params.mode,priority:params.priority??[]};
  if(method==='terminal.replay'){
   phoneReportedAt=Date.now();
   const counts_override=params.counts_override??phone?.counts_override??null;
   phone={id:'mobile',priority_key:'owner/iphone/'+params.device_id,counts_override,counts:counts_override??policy.mode==='smallest'};
   const owns=policy.mode==='priority'&&policy.priority[0]===phone.priority_key&&phone.counts;
   const cols=owns?params.viewport_columns:Math.min(params.viewport_columns,99);
   const rows=owns?params.viewport_rows:Math.min(params.viewport_rows,35);
   return {size_state:state(cols,rows),self_participant_id:phone.id,render_grid:{columns:cols,rows}};
  }
  return {size_state:state()};
 };
 const action={...target,action:'viewport',client_id,viewport_columns:55,viewport_rows:46};
 const run=async promise=>{let done=false;promise.then(()=>done=true,()=>done=true);while(!done){t.mock.timers.tick(10);await new Promise(setImmediate)}return promise};
 const claim=generation=>run(bridge.action({...action,viewport_generation:generation,claim:true}));
 assert.deepEqual(await claim(1),{columns:55,rows:46,viewport_generation:2});
 assert.ok(calls.some(([method,params])=>method==='terminal.replay'&&params.counts_override===true));
 assert.ok(calls.every(([method,params])=>method!=='terminal.viewport'||params.clear===true),'A view report must expire without keepalives');
 assert.deepEqual(await run(bridge.action({...action,viewport_columns:121,viewport_rows:16,viewport_generation:3})),{columns:121,rows:16,viewport_generation:3});
 const beforeBackground=calls.length;
 await advance(6);
 const backgroundCalls=calls.slice(beforeBackground);
 assert.ok(Date.now()-phoneReportedAt<5000,'Sizing survives past the stock five-second cmux lease when the phone stops polling');
 assert.ok(backgroundCalls.every(([method,params])=>method==='terminal.replay'&&params.viewport_columns===121&&params.viewport_rows===16&&!params.counts_override));
 policy={...policy,priority:[mac.priority_key]};
 const before=calls.length;
 await advance(6);
 const afterReclaim=calls.length;
 assert.deepEqual(calls.at(-1),['terminal.viewport',{...target,client_id,viewport_generation:3,clear:true}],'Mac reclaim explicitly releases the background lease');
 await advance(6);
 assert.equal(calls.length,afterReclaim,'Background refresh stops after Mac reclaim');
 assert.deepEqual(await run(bridge.action({...action,viewport_generation:4})),{released:true});
 assert.ok(calls.slice(afterReclaim).every(([,params])=>!params.counts_override),'Resuming cannot count against the Mac override');
 assert.ok(calls.slice(before).every(([method])=>method!=='terminal.size_policy.set'));
 assert.deepEqual(await claim(5),{columns:55,rows:46,viewport_generation:6},'An explicit foreground claim can retake the grid from Mac Size to My Window');
 await advance(40);
 const afterExpiry=calls.length;
 assert.deepEqual(calls.at(-1),['terminal.viewport',{...target,client_id,viewport_generation:6,clear:true}],'The bridge explicitly releases an abandoned fit before native expiry');
 await advance(6);
 assert.equal(calls.length,afterExpiry,'An abandoned phone view stops renewing on its own');
 phone=undefined;
 const restored=await run(bridge.action({...action,viewport_generation:7}));
 assert.deepEqual(restored,{columns:55,rows:46,viewport_generation:8},'An ordinary phone report restores its expired viewport without needing an activation event');
 phone.counts=false;phone.counts_override=false;
 assert.deepEqual(await run(bridge.action({...action,viewport_generation:9})),{released:true},'A deliberate cmux viewer setting still takes effect');
 await bridge.action({...target,action:'viewport',client_id,viewport_generation:10,clear:true});
 assert.deepEqual(calls.at(-1),['terminal.viewport',{...target,client_id,viewport_generation:10,clear:true}]);
 const afterRelease=calls.length;
 await advance(6);
 assert.equal(calls.length,afterRelease,'A delayed renew cannot reattach after explicit release');
 policy={mode:'priority',priority:[mac.priority_key]};
 bridge.phoneSettleMs=0;
 assert.deepEqual(await bridge.action({...action,viewport_generation:11,claim:true}),{pending:true,claimed:true,viewport_generation:11});
 await advance(4);
 assert.deepEqual(calls.at(-1),['terminal.viewport',{...target,client_id,viewport_generation:11,clear:true}],'Leaving before a claim settles still releases its report');
 bridge.close();
});

test('one viewport request settles the whole phone-fit handshake against cmux', async () => {
  const bridge = new CmuxBridge(), seen = [];
  const outcomes = [{pending:true}, {pending:true,claimed:true}, {columns:52,rows:28}];
  bridge.phoneViewport = async (_target, body) => { seen.push([body.claim, body.viewport_generation]); return outcomes[seen.length - 1]; };
  const body = {client_id:'33333333-3333-4333-8333-333333333333',viewport_generation:10,viewport_columns:52,viewport_rows:28,claim:true};
  const result = await bridge.leasePhoneViewport({workspace_id:'w',surface_id:'s'}, body);
  assert.deepEqual(result, {columns:52,rows:28,viewport_generation:12});
  assert.deepEqual(seen, [[true,10],[true,11],[false,12]], 'A claim persists until cmux reports it claimed; every report carries a newer generation');
  bridge.close();
});

test('a terminal whose workspace or tab cmux no longer has is a 404 the client can act on', async () => {
  const bridge = new CmuxBridge();
  const params = {workspace_id:'11111111-1111-4111-8111-111111111111',surface_id:'22222222-2222-4222-8222-222222222222'};
  bridge.rpc = async () => { throw Object.assign(new RequestError(502, 'cmux surface.health rejected (not_found)'), {cmuxCode:'not_found'}); };
  await assert.rejects(bridge.target(params), {status:404, message:'Terminal is no longer in this workspace'});
  bridge.rpc = async () => { throw Object.assign(new RequestError(502, 'cmux surface.health rejected (internal)'), {cmuxCode:'internal'}); };
  await assert.rejects(bridge.target(params), {status:502});
  bridge.close();
});

test('a phone fit is reported applied only once the terminal grid has the requested size', async () => {
  const bridge = new CmuxBridge();
  const target = {workspace_id:'11111111-1111-4111-8111-111111111111',surface_id:'22222222-2222-4222-8222-222222222222'};
  const phone = {id:'mobile',priority_key:'owner/iphone/pokemux-x',counts:true,counts_override:true};
  let gridRows = 38;
  bridge.rpc = async method => {
    assert.equal(method, 'terminal.replay');
    return {self_participant_id:'mobile', render_grid:{full:true,columns:69,rows:gridRows},
      size_state:{cols:69,rows:43,policy:{mode:'priority',priority:[phone.priority_key]},participants:[phone]}};
  };
  const body = {client_id:'33333333-3333-4333-8333-333333333333',viewport_generation:1,viewport_columns:69,viewport_rows:43};
  assert.deepEqual(await bridge.phoneViewport(target, body), {pending:true,awaitingGrid:true}, 'cmux sizing 43 rows while its grid still has 38 is not yet a fit');
  gridRows = 43;
  assert.deepEqual(await bridge.phoneViewport(target, body), {columns:69,rows:43});
  bridge.close();
});

test('a fit whose grid has not caught up answers at once and leaves the tab free for the next request', async () => {
  const bridge = new CmuxBridge();
  const target = {workspace_id:'11111111-1111-4111-8111-111111111111',surface_id:'22222222-2222-4222-8222-222222222222'};
  const phone = {id:'mobile',priority_key:'owner/iphone/pokemux-x',counts:true,counts_override:true};
  let replays = 0;
  bridge.rpc = async () => {
    replays++;
    return {self_participant_id:'mobile', render_grid:{full:true,columns:69,rows:38},
      size_state:{cols:69,rows:43,policy:{mode:'priority',priority:[phone.priority_key]},participants:[phone]}};
  };
  const body = {client_id:'33333333-3333-4333-8333-333333333333',viewport_generation:1,viewport_columns:69,viewport_rows:43};
  const started = Date.now();
  const result = await bridge.leasePhoneViewport(target, body);
  assert.equal(result.pending, true);
  assert.equal(replays, 1, 'the phone asks again itself; the server does not re-report the size while it waits');
  assert.ok(Date.now() - started < bridge.phoneSettleMs / 2);
  bridge.close();
});

test('a handshake that never settles returns pending with the claim state intact', async () => {
  const bridge = new CmuxBridge(); bridge.phoneSettleMs = 40;
  bridge.phoneViewport = async () => ({pending:true,claimed:true});
  const result = await bridge.leasePhoneViewport({workspace_id:'w',surface_id:'s'}, {client_id:'33333333-3333-4333-8333-333333333333',viewport_generation:1,viewport_columns:52,viewport_rows:28,claim:true});
  assert.equal(result.pending, true); assert.equal(result.claimed, true);
  bridge.close();
});

const readyGrid = revision => ({format:'cmux.render-grid.v1',surface_id:'owned',render_epoch:'owned-epoch',full:true,render_revision:revision,rows:3,columns:20,row_spans:[{row:0,column:0,text:'ready'}]});
async function attachStream(bridge, { query = '', headers = {} } = {}) {
  const auth = { origin:'http://localhost', session:()=>({authenticated:true}), require:()=>({authenticated:true}), renew: async () => {} };
  const server = application({bridge,auth}); await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  auth.origin = `http://localhost:${server.address().port}`;
  const abort = new AbortController(), timeout = setTimeout(()=>abort.abort(),3000);
  const response = await fetch(auth.origin+'/api/events?workspace=owned&surface=owned'+query,{signal:abort.signal,headers}), reader = response.body.getReader();
  const read = async () => { let text=''; for(;;){const chunk=await reader.read(); if(chunk.done)return {ended:true,text}; text+=new TextDecoder().decode(chunk.value); if(text.includes('\n\n'))return {ended:false,text};} };
  const events = async count => { let text=''; for(;;){const chunk=await reader.read(); if(chunk.done)return {ended:true,events:[]}; text+=new TextDecoder().decode(chunk.value); const parsed=text.split('\n\n').slice(0,-1).map(block=>({event:/^event: (.*)$/m.exec(block)?.[1],data:JSON.parse(/^data: (.*)$/m.exec(block)[1])})); if(parsed.length>=count)return {ended:false,events:parsed};} };
  return {read, events, close:async()=>{clearTimeout(timeout);abort.abort();bridge.close();server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}};
}
const stubbed = bridge => { bridge.connected = true; bridge.target = async () => {}; bridge.connect = async () => {}; bridge.observeMetadata = () => {}; return bridge; };

test('a brand-new tab whose cmux terminal is not yet complete is waited for, not failed', async () => {
  const bridge = stubbed(new CmuxBridge());
  let replays = 0;
  bridge.rpc = async () => ({workspace_id:'owned',surface_id:'owned',render_grid:++replays < 3 ? {...readyGrid(0),full:false} : readyGrid(replays)});
  const stream = await attachStream(bridge);
  try {
    const first = await stream.read();
    assert.equal(first.ended, false, 'A transient incomplete replay must not end the stream: the browser would wait seconds to reconnect');
    assert.equal(JSON.parse(first.text.split('data: ')[1]).full, true);
    assert.ok(replays >= 3);
  } finally { await stream.close(); }
});

test('a terminal that never becomes complete still ends the stream loudly', async t => {
  t.mock.method(console, 'error', () => {});
  const bridge = stubbed(new CmuxBridge());
  bridge.terminalReadyTimeoutMs = 50;
  bridge.rpc = async () => ({workspace_id:'owned',surface_id:'owned',render_grid:{...readyGrid(0),full:false}});
  const stream = await attachStream(bridge);
  try { assert.equal((await stream.read()).ended, true); } finally { await stream.close(); }
  assert.match(console.error.mock.calls[0].arguments.join(' '), /not complete/);
});

test('a replay for a different surface ends the stream at once', async t => {
  t.mock.method(console, 'error', () => {});
  const bridge = stubbed(new CmuxBridge());
  bridge.rpc = async () => ({workspace_id:'owned',surface_id:'other',render_grid:readyGrid(1)});
  const stream = await attachStream(bridge);
  try { assert.equal((await stream.read()).ended, true); } finally { await stream.close(); }
  assert.match(console.error.mock.calls[0].arguments.join(' '), /mismatched/);
});

const fitQuery = '&fit=52x28&client=33333333-3333-4333-8333-333333333333&generation=7';
const fitStub = () => { const bridge = stubbed(new CmuxBridge()); bridge.rpc = async () => ({workspace_id:'owned',surface_id:'owned',render_grid:readyGrid(1)}); bridge.leaseCalls = []; return bridge; };

test('a stream request carrying a phone fit claims it before the first frame', async () => {
  const bridge = fitStub();
  bridge.leasePhoneViewport = async (target, body) => { bridge.leaseCalls.push([target, body]); return {columns:52,rows:28,viewport_generation:8}; };
  const stream = await attachStream(bridge, { query: fitQuery });
  try {
    const { events } = await stream.events(2);
    assert.deepEqual(events.map(e => e.event), ['phone.fit', 'terminal.render_grid']);
    assert.deepEqual(events[0].data, {columns:52,rows:28,viewport_generation:8});
    assert.deepEqual(bridge.leaseCalls, [[{workspace_id:'owned',surface_id:'owned'},{client_id:'33333333-3333-4333-8333-333333333333',viewport_generation:7,viewport_columns:52,viewport_rows:28,claim:true}]]);
  } finally { await stream.close(); }
});

test('a phone fit that cmux rejects is reported on the stream and the terminal still streams', async () => {
  const bridge = fitStub();
  bridge.leasePhoneViewport = async () => { throw new RequestError(409, 'Choose Last Active or Fit Everyone in the cmux terminal size menu first'); };
  const stream = await attachStream(bridge, { query: fitQuery });
  try {
    const { events } = await stream.events(2);
    assert.deepEqual(events.map(e => e.event), ['phone.fit', 'terminal.render_grid']);
    assert.deepEqual(events[0].data, {error:'Choose Last Active or Fit Everyone in the cmux terminal size menu first',status:409});
  } finally { await stream.close(); }
});

test('an automatic browser reconnect does not claim the phone fit again', async () => {
  const bridge = fitStub();
  bridge.leasePhoneViewport = async (...args) => { bridge.leaseCalls.push(args); return {columns:52,rows:28,viewport_generation:8}; };
  const stream = await attachStream(bridge, { query: fitQuery, headers: {'Last-Event-ID': '1'} });
  try {
    const { events } = await stream.events(1);
    assert.deepEqual(events.map(e => e.event), ['terminal.render_grid']);
    assert.equal(bridge.leaseCalls.length, 0);
  } finally { await stream.close(); }
});
