import { homedir } from 'node:os';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, readFile, writeFile, unlink } from 'node:fs/promises';
import { randomBytes, randomUUID } from 'node:crypto';
import { CmuxBridge, RequestError, privateJSON } from '../bridge.mjs';
import { Passkeys } from '../auth.mjs';
import { application } from '../server.mjs';
import { validateFixtureRPC } from './fixture-ownership.mjs';
const cli='/Applications/cmux.app/Contents/Resources/bin/cmux';
const rpc=(method,params)=>JSON.parse(execFileSync(cli,['--socket',`${homedir()}/.local/state/cmux/cmux.sock`,'--json','--id-format','both','rpc',method,JSON.stringify(params)],{encoding:'utf8',stdio:['ignore','pipe','pipe']}));
const before=rpc('system.tree',{all_windows:true}),userWindow=before.windows[0],beforeWorkspaceIds=new Set(before.windows.flatMap(w=>w.workspaces.map(ws=>ws.id))),beforeGroups=rpc('workspace.group.list',{window_id:userWindow.id}).groups;
// Everything the fixture and the UI tests create lives in a window of its own, which cleanup closes, so the working window never holds test workspaces.
const window={id:rpc('window.create',{focus:false}).window_id};
const ownership={windowId:window.id,workspaces:new Set(),groups:new Set(),surfaces:new Set(),panes:new Set()};let metadata;
const persistInfo=()=>privateJSON(info,{...metadata,ownedWorkspaceIds:[...ownership.workspaces],ownedGroupIds:[...ownership.groups]});
function rememberTree(tree){for(const win of tree.windows)for(const ws of win.workspaces)if(ownership.workspaces.has(ws.id))for(const pane of ws.panes){ownership.panes.add(pane.id);for(const surface of pane.surfaces)ownership.surfaces.add(surface.id)}}
const prefix=new URL('../state/browser-fixture-'+randomUUID()+'-',import.meta.url).pathname;
const info=new URL('../state/browser-fixture-info.json',import.meta.url);
const log=prefix+'terminal.log', readerFile=prefix+'reader.jsonl';
const command=`/usr/bin/python3 -u ${new URL('terminal-fixture.py',import.meta.url).pathname} ${log}`;
let workspaceId, groupedWorkspaceId, groupId, bridge, server, auth, closing=false, published=false;
async function cleanup(){
 if(closing)return;closing=true;let passed=false,unchanged=false;
 try{
 if(server?.listening){server.closeAllConnections();await new Promise(r=>server.close(r));}
 bridge?.close();
 const liveGroups=rpc('workspace.group.list',{window_id:window.id}).groups;for(const group of liveGroups)if(ownership.groups.has(group.id)){assert.ok(group.member_workspace_ids.every(id=>ownership.workspaces.has(id)),'Owned cleanup group contains only owned workspaces');rpc('workspace.group.ungroup',{window_id:window.id,group_id:group.id})}
 const remaining=rpc('system.tree',{all_windows:true}).windows.flatMap(w=>w.workspaces).map(w=>w.id);
 for(const id of ownership.workspaces)if(remaining.includes(id))rpc('workspace.close',{workspace_id:id,force:true});
 if(rpc('system.tree',{all_windows:true}).windows.some(w=>w.id===window.id))rpc('window.close',{window_id:window.id});
 let after;const deadline=Date.now()+10000;
 do{after=rpc('system.tree',{all_windows:true});if(!after.windows.some(w=>w.id===window.id||w.workspaces.some(ws=>ownership.workspaces.has(ws.id))))break;assert.ok(Date.now()<deadline,'Owned window and workspaces close');await new Promise(r=>setTimeout(r,50));}while(true);
 // What the fixture can leave behind: windows, workspaces, panes and tabs. Which of them the owner has selected is theirs and changes while a run lasts.
 const shape=t=>({windows:t.windows.map(w=>({id:w.id,workspaces:w.workspaces.map(ws=>({id:ws.id,title:ws.title,panes:ws.panes.map(p=>({id:p.id,surfaces:p.surfaces.map(s=>({id:s.id,title:s.title}))}))}))}))});
 assert.deepEqual(shape(after),shape(before));assert.deepEqual(rpc('workspace.group.list',{window_id:userWindow.id}).groups,beforeGroups);
 unchanged=true;
 for(const path of [log,log+'-second',readerFile,...(published?[info]:[])])try{await unlink(path);}catch(error){if(error.code!=='ENOENT')throw error;}
 passed=true;console.log('Owned browser fixtures removed; existing workspace state unchanged.');
 }finally{await writeFile(new URL('../BROWSER_FIXTURE_CLEANUP.json',import.meta.url),JSON.stringify({passed,time:new Date().toISOString(),existingWorkspaceStateUnchanged:unchanged},null,2)+'\n');}
}
function finish(code){cleanup().then(()=>process.exit(code),error=>{console.error(error);process.exit(1);});}
process.on('uncaughtException',error=>{console.error(error);finish(1);});
process.on('SIGINT',()=>finish(0));process.on('SIGTERM',()=>finish(0));
process.on('SIGUSR1',()=>{bridge.local.close();console.log('Disconnected owned fixture RPC socket.');});
process.on('SIGUSR2',()=>{auth.sessions.clear();bridge.local.close();console.log('Expired owned fixture browser session.');});
async function main(){
const created=rpc('workspace.create',{window_id:window.id,title:'Pokemux live browser test',initial_command:command,focus:false});
console.log('Created fixture:',JSON.stringify(created));
workspaceId=created.workspace_id;ownership.workspaces.add(workspaceId);const surfaceId=created.surface_id;
assert.match(workspaceId,/^[0-9a-f-]{36}$/i);
const owned=()=>({workspace_id:workspaceId,surface_id:surfaceId});
let ws;const deadline=Date.now()+10000;
while(!ws){ws=rpc('system.tree',{all_windows:true}).windows.flatMap(w=>w.workspaces).find(w=>w.id===workspaceId);if(!ws){assert.ok(Date.now()<deadline);await new Promise(r=>setTimeout(r,50));}}
const second=rpc('surface.create',{workspace_id:workspaceId,pane_id:ws.panes[0].id,type:'terminal',initial_command:command+'-second',focus:false}).surface_id;
const shellSurfaceId=process.env.POKEMUX_CANARY_SHELL==='1'?rpc('surface.create',{workspace_id:workspaceId,pane_id:ws.panes[0].id,type:'terminal',initial_command:process.env.POKEMUX_CANARY_TUI==='1'?`${homedir()}/.local/bin/claude --bare`:process.env.POKEMUX_CANARY_GLYPHS==='1'?`/bin/zsh -f -c 'printf "\\ue0a0 \\ue0b0 \\ue0b1 \\ue0b2 \\ue0b3\\n\\u23fa Writing \\u23fa\\ufe0e Text \\u23fa\\ufe0f Emoji\\n"; exec /bin/zsh -f'`:process.env.POKEMUX_CANARY_STYLED==='1'?`/bin/zsh -i -c '/usr/bin/python3 ${new URL('styled-output-fixture.py',import.meta.url).pathname}; exec /bin/zsh -i'`:'/bin/zsh -f',focus:false}).surface_id:undefined;
let groupedSurfaceId;
if(process.env.POKEMUX_CANARY_GROUP==='1'){
 const child=rpc('workspace.create',{window_id:window.id,title:'Pokemux grouped child',initial_command:'/bin/zsh -f',focus:false});groupedWorkspaceId=child.workspace_id;ownership.workspaces.add(groupedWorkspaceId);groupedSurfaceId=child.surface_id;
 const group=rpc('workspace.group.create',{window_id:window.id,name:'Pokemux owned group',child_workspace_ids:[workspaceId,groupedWorkspaceId],external_id:randomUUID()}).group;groupId=group.id;ownership.groups.add(groupId);if(!group.is_empty){assert.ok(!beforeWorkspaceIds.has(group.anchor_workspace_id));ownership.workspaces.add(group.anchor_workspace_id)}
}
bridge=new CmuxBridge();
if(process.env.POKEMUX_CANARY_READER==='1'){
 assert.ok(shellSurfaceId,'Reader needs POKEMUX_CANARY_SHELL=1');
 const session=randomUUID();
 const answer=[
  '## Generation time',
  'Decoding takes more than half the time. Decoding is the bottleneck.',
  '| Stage | Duration |\n| --- | ---: |\n| Encoding | 0.4 s |\n| Diffusion | 8.2 s |\n| Decoding | 12.6 s |',
  '```python\naudio = decode(latents)\n```',
  'Overlap decoding with the next generation.'
 ].join('\n\n');
 const items=[{type:'UserMessage',content:[{type:'text',text:'Where does the time go?'}]},
  {type:'CommandExecution'},{type:'FileChange'},{type:'AgentMessage',content:[{type:'Text',text:answer}]}];
 await mkdir(new URL('../state/',import.meta.url),{recursive:true,mode:0o700});
 await writeFile(readerFile,items.map(item=>JSON.stringify({type:'event_msg',payload:{type:'item_completed',item}})+'\n').join(''),{flag:'wx',mode:0o600});
 bridge.completionContext=async target=>{
  if(target.workspace_id!==workspaceId || ![surfaceId,shellSurfaceId].includes(target.surface_id))return;
  return {agent:target.surface_id===surfaceId?'Claude':'Codex',cwd:new URL('../',import.meta.url).pathname};
 };
 bridge.boundAgent=async target=>{
  if(target.workspace_id!==workspaceId||target.surface_id!==shellSurfaceId)throw new RequestError(409,'No agent in this fixture tab');
  return {session,agent:'Codex',file:readerFile};
 };
}
for(const id of [surfaceId,second,shellSurfaceId])if(id)ownership.surfaces.add(id);
rememberTree(rpc('system.tree',{all_windows:true}));
const rawRPC=bridge.rpc.bind(bridge);
bridge.rpc=async(method,params,beforeSend)=>{
 // A notice is named only by its ID, so its workspace is looked up before marking it read.
 if(method==='notification.mark_read'){assert.deepEqual(Object.keys(params??{}),['id'],'Fixture marks one notice read by ID');const notice=(await rawRPC('notification.list',{})).notifications.find(n=>n.id===params.id);assert.ok(notice&&ownership.workspaces.has(notice.workspace_id),'Fixture can mark only its own notices read');return rawRPC(method,params)}
 validateFixtureRPC(method,params,ownership);const result=await rawRPC(method,params,beforeSend);
 if(method==='workspace.create'){assert.ok(!beforeWorkspaceIds.has(result.workspace_id));ownership.workspaces.add(result.workspace_id)}
 if(method==='workspace.group.create'){const group=result.group;assert.ok(group?.id&&!beforeGroups.some(g=>g.id===group.id));ownership.groups.add(group.id);if(!group.is_empty){assert.ok(!beforeWorkspaceIds.has(group.anchor_workspace_id));ownership.workspaces.add(group.anchor_workspace_id)}}
 if(result.surface_id&&['workspace.create','surface.create'].includes(method))ownership.surfaces.add(result.surface_id);
 if(['workspace.create','workspace.group.create','surface.create'].includes(method)){rememberTree(await rawRPC('system.tree',{all_windows:true}));if(published)await persistInfo()}
 return result};
await bridge.initialize();
const inventory=bridge.tree.bind(bridge);
bridge.manage=CmuxBridge.prototype.manage.bind(Object.create(bridge,{tree:{value:inventory}}));
bridge.tree=async()=>{const t=await inventory();return {...t,notifications:t.notifications.filter(n=>ownership.workspaces.has(n.workspace_id)),windows:t.windows.filter(w=>w.id===window.id).map(w=>({...w,groups:w.groups.filter(g=>ownership.groups.has(g.id)),workspaces:w.workspaces.filter(ws=>ownership.workspaces.has(ws.id))}))};};
const authFile=new URL('../state/browser-fixture-passkeys.json',import.meta.url);
auth=new Passkeys({origin:'http://localhost:4391',ownerLogin:'fixture@example.invalid',file:authFile});await auth.initialize();
const id=randomBytes(32).toString('hex');auth.sessions.set(id,{authenticated:true,expires:Date.now()+3600000});
server=application({bridge,auth,...(process.env.POKEMUX_TEST_STATUS_FILE&&{testStatusFile:process.env.POKEMUX_TEST_STATUS_FILE})});const handler=server.listeners('request')[0];server.removeAllListeners('request');
server.on('request',(req,res)=>{
 if(process.env.POKEMUX_CANARY_TRACE==='1'&&req.url==='/__input-trace'){let body='';req.on('data',chunk=>body+=chunk);req.on('end',()=>{console.log('Input trace: '+body);res.end('{}')});return}
 if(process.env.POKEMUX_CANARY_TRACE==='1'&&req.url==='/'){
  const end=res.end.bind(res);res.end=(body,...args)=>end(String(body).replace('</head>',`<script>for(const type of ['pointerdown','pointerup','click','focusin','focusout'])document.addEventListener(type,e=>{const target=e.target.id||e.target.dataset?.typingKey||e.target.tagName,detail=e.detail;setTimeout(()=>fetch('/__input-trace',{method:'POST',body:JSON.stringify({type,target,detail,hidden:document.querySelector('#softwareKeyboard')?.hidden,focus:document.activeElement.className})}),0)},true)</script></head>`),...args);
 }
 if(req.url==='/fixture'){res.writeHead(302,{'Set-Cookie':auth.cookie(id),Location:`/#${window.id}/${workspaceId}/${surfaceId}`});res.end();}
 else {
  if(req.url==='/?clipboard=denied'){
   const end=res.end.bind(res);res.end=(body,...args)=>end(String(body).replace('</head>',`<script>Object.defineProperty(navigator,'clipboard',{value:{readText:()=>Promise.reject(new DOMException('Fixture clipboard denial','NotAllowedError'))}})</script></head>`),...args);
  }
  handler(req,res);
 }

});
await new Promise((resolve,reject)=>server.once('error',reject).listen(4391,'127.0.0.1',resolve));
metadata={pid:process.pid,origin:auth.origin,windowId:window.id,workspaceId,surfaceId,secondSurfaceId:second,shellSurfaceId,groupId,groupedWorkspaceId,groupedSurfaceId,log};await persistInfo();published=true;
console.log(JSON.stringify({origin:auth.origin,...owned(),second,ready:true}));
}
main().catch(error=>{console.error(error);finish(1);});
