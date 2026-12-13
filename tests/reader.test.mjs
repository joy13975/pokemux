import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';
import { createServer } from 'node:net';
import { createInterface } from 'node:readline';
import { CmuxBridge } from '../bridge.mjs';
import { socketPath } from './socket-fixture.mjs';

const target = { workspace_id: randomUUID(), surface_id: randomUUID() };
const session = randomUUID();

async function tab(t, agent, records, options) {
  const dir = await mkdtemp(join(tmpdir(), 'reader-'));
  const file = join(dir, 'history.jsonl');
  const bridge = new CmuxBridge(options);
  t.after(async () => { bridge.close(); await rm(dir, { recursive: true }); });
  await writeFile(file, records.map(x => JSON.stringify(x)).join('\n') + '\n{"partial"');
  bridge.target = async () => ({});
  bridge.boundAgent = async () => ({ session, agent, file });
  return bridge;
}

test('a cmux retry checks the live session again before delivery', async t => {
  const path = socketPath();
  let calls = 0, liveSession = session;
  const server = createServer(socket => {
    createInterface({ input: socket }).on('line', line => {
      const {id} = JSON.parse(line);
      liveSession = randomUUID();
      const response = ++calls === 1 ? {id,ok:false,error:{code:'rate_limited'}} : {id,ok:true,result:{}};
      socket.write(JSON.stringify(response) + '\n');
    });
  });
  await new Promise(resolve => server.listen(path, resolve));
  const bridge = await tab(t, 'Claude', [], {socketPath:path});
  t.after(() => new Promise(resolve => server.close(resolve)));
  const bound = await bridge.boundAgent();
  bridge.boundAgent = async () => ({...bound, session:liveSession});
  await assert.rejects(bridge.action({...target,action:'paste',text:'stale',reader_session:session}), {status:409});
  assert.equal(calls, 1);
});

test('Reader keeps visible Codex messages and attached images, without tool inputs, output or system messages', async t => {
  const completed = item => ({ type: 'event_msg', payload: { type: 'item_completed', item } });
  const url = 'data:image/png;base64,iVBORw0KGgo=';
  const bridge = await tab(t, 'Codex', [
    { type: 'response_item', payload: { type: 'message', role: 'user', content: [{type:'input_text',text:'hidden'}, {type:'input_image',image_url:url}] } },
    completed({type:'UserMessage', content:[{type:'local_image',path:'/private'}, {type:'text',text:'Review'}]}),
    completed({type:'CommandExecution', command:'secret', aggregated_output:'private'}),
    completed({type:'Reasoning',raw_content:'private'}),
    completed({type:'AgentMessage',content:[{type:'Text',text:'Done'}]})
  ]);
  const page = await bridge.action({ ...target, action:'reader' });
  assert.deepEqual(page.messages.map(m => [m.role,m.text,m.images]), [['user','Review',[url]],['tool','Command',undefined],['assistant','Done',undefined]]);
});

test('Claude history pages keep chronological order and stable anchors, excluding sidechains and tool payloads', async t => {
  const record = (role,content,fields={}) => ({type:role,sessionId:session,message:{role,content},...fields});
  const prompts = Array.from({length:100},(_,i)=>record('user','Question '+i));
  const bridge = await tab(t, 'Claude', [...prompts,
    record('user','hidden',{isMeta:true}), record('user','hidden',{isSidechain:true}),
    record('assistant',[{type:'tool_use',name:'Read',input:{file_path:'private'}}]),
    record('user',[{type:'tool_result',content:'private'}]),
    record('assistant',[{type:'thinking',thinking:'private'},{type:'text',text:'Done'}])
  ]);
  const read = before => bridge.action({...target,action:'reader',reader_session:session,before});
  const newest = await read();
  const older = await read(newest.before);
  const history = [...older.messages,...newest.messages];
  assert.deepEqual(history.map(m=>m.text), [...prompts.map(p=>p.message.content),'Read','Done']);
  assert.deepEqual((await read()).messages.map(m=>m.id),newest.messages.map(m=>m.id));
  await assert.rejects(read('8'), {status:400});
});

test('a different live session cannot receive the old session’s input or paging request', async t => {
  const bridge = await tab(t,'Claude',[]);
  bridge.rpc = async (_method, _params, beforeSend) => {
    await beforeSend();
    assert.fail('sent stale input');
  };
  for (const action of ['reader','input','paste','key','image']) {
    await assert.rejects(bridge.action({...target, action, reader_session:randomUUID(), text:'x', key:'Enter',
      bytes:Buffer.from('89504e470d0a1a0a','hex'), type:'image/png'}), {status:409});
  }
});

test('an agent replacement during image staging receives no image path', async t => {
  const bridge = await tab(t, 'Claude', []);
  const bound = await bridge.boundAgent();
  let checks = 0;
  bridge.boundAgent = async () => ++checks === 1 ? bound : {...bound, session:randomUUID()};
  bridge.rpc = async (_method, _params, beforeSend) => {
    await beforeSend();
    assert.fail('sent an image path after the agent changed');
  };
  await assert.rejects(bridge.action({...target, action:'image', reader_session:session,
    bytes:Buffer.from('89504e470d0a1a0a','hex'), type:'image/png'}), {status:409});
});

test('a Claude reply with text and tool use keeps both, without tool inputs', async t => {
  const reply = (...content) => ({type:'assistant',message:{role:'assistant',content}});
  const bridge = await tab(t, 'Claude', [
    reply({type:'text',text:'I will check.'}, {type:'tool_use',name:'Read',input:{path:'/private'}},
      {type:'tool_use',name:'Grep',input:{pattern:'private'}}),
    reply({type:'image',source:{type:'base64',media_type:'image/png',data:'invalid'}}, {type:'tool_use',name:'Glob'})
  ]);
  const {messages} = await bridge.action({...target, action:'reader'});
  assert.deepEqual(messages.map(({role,text,calls}) => ({role,text,calls})), [
    {role:'assistant',text:'I will check.',calls:['Read','Grep']}, {role:'tool',text:'Glob',calls:['Glob']}
  ]);
});

test('an abandoned resume record cannot expose a transcript after the foreground agent has exited', async t => {
  const bridge = new CmuxBridge();
  t.after(()=>bridge.close());
  bridge.target = async () => ({});
  bridge.tab = async () => ({ processes: [{command:'-zsh',pid:'1',foreground:true}] });
  bridge.rpc = async () => ({resume_binding:{execution_location:'local',kind:'codex',checkpoint_id:session}});
  await assert.rejects(bridge.action({...target,action:'reader'}), {status:409});
});

test('a cursor from an old tab cannot read the new transcript without its original session', async t => {
  const message = {type:'user',message:{role:'user',content:'private'}};
  const bridge = await tab(t, 'Claude',[message]);
  const before = String(Buffer.byteLength(JSON.stringify(message)+'\n'));
  await assert.rejects(bridge.action({...target,action:'reader',before}), {status:409});
});

test('polling a live session omits identical history and reveals appended replies', async t => {
  const entry = content => ({type:'assistant',message:{role:'assistant',content}});
  const bridge = await tab(t,'Claude',[entry('First')]);
  const read = reader_revision => bridge.action({...target,action:'reader',reader_session:session,reader_revision});
  const first = await read();
  const next = await read(first.revision);
  assert.equal(next.unchanged,true);
  assert.deepEqual(next.messages,[]);
  await writeFile((await bridge.boundAgent()).file,[entry('First'),entry('Second')].map(x=>JSON.stringify(x)+'\n').join(''));
  assert.deepEqual((await read(first.revision)).messages.map(m=>m.text),['First','Second']);
});

test('Reader rejects a replaced transcript even when the session and record offsets match', async t => {
  const record = content => ({type:'assistant',message:{role:'assistant',content}});
  const bridge = await tab(t,'Claude',[record('First')]);
  const read = reader_revision => bridge.action({...target,action:'reader',reader_session:session,reader_revision});
  const first = await read();
  const {file} = await bridge.boundAgent();
  await writeFile(file + '.swap', JSON.stringify(record('Other')) + '\n');
  await rename(file + '.swap', file);
  await assert.rejects(read(first.revision), {status:409});
});
