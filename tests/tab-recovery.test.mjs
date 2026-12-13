import assert from 'node:assert/strict';
import {test} from 'node:test';
import {CmuxBridge,RequestError} from '../bridge.mjs';

test('recovery works after the workspace closed and waits for the newly restored native target',async()=>{
 const bridge=new CmuxBridge(),calls=[],restored={window_id:'window',workspace_id:'recovered-workspace',pane_id:'recovered-pane',surface_id:'recovered-tab'};let pending=true;
 bridge.tree=async()=>({windows:[{id:'window',groups:[],workspaces:[]}]});
 bridge.reopenNativeTab=async()=>calls.push('native-reopen');
 bridge.rpc=async(method,params)=>{calls.push({method,params});if(method==='window.focus')return {};if(method==='system.tree'){if(pending){pending=false;return {active:{},windows:[]}}return {active:restored,windows:[]}}throw Error(method)};
 try{assert.deepEqual(await bridge.manage({action:'recover-tab',window_id:'window'}),restored);assert.deepEqual(calls.slice(0,2),[{method:'window.focus',params:{window_id:'window'}},'native-reopen']);assert.equal(calls.filter(c=>c.method==='system.tree').length,2)}finally{bridge.close()}
});

test('recovery validates the requested window before invoking the native command',async()=>{
 const bridge=new CmuxBridge();bridge.tree=async()=>({windows:[]});bridge.reopenNativeTab=async()=>assert.fail('A stale window cannot invoke native recovery');bridge.rpc=async()=>assert.fail('A stale window cannot change Mac focus');
 try{await assert.rejects(bridge.manage({action:'recover-tab',window_id:'gone'}),e=>e.status===404)}finally{bridge.close()}
});

test('native recovery failures are surfaced without selecting an existing terminal',async()=>{
 const bridge=new CmuxBridge();bridge.tree=async()=>({windows:[{id:'window',groups:[],workspaces:[]}]});bridge.rpc=async method=>{assert.equal(method,'window.focus');return {}};bridge.reopenNativeTab=async()=>{throw new RequestError(409,'No closed tabs to recover')};
 try{await assert.rejects(bridge.manage({action:'recover-tab',window_id:'window'}),e=>e.status===409&&e.message==='No closed tabs to recover')}finally{bridge.close()}
});

for(const wholeWorkspace of [false,true])test(`close waits for native ${wholeWorkspace?'workspace':'tab'} removal before reporting success`,async()=>{
 const bridge=new CmuxBridge(),target={workspace_id:'workspace',surface_id:'tab'};let reads=0,closed=false;
 const surface={id:target.surface_id,type:'terminal',title:'t',tty:null},workspace={id:target.workspace_id,panes:[{surfaces:[surface]}]},window={id:'window',groups:[],workspaces:[workspace]};
 bridge.tree=async()=>({windows:[window]});bridge.target=async()=>({surfaces:[surface,{id:'sibling',type:'terminal'}]});
 bridge.rpc=async method=>{
  if(method===(wholeWorkspace?'workspace.close':'surface.close')){closed=true;return target}
  assert.equal(method,'system.tree');if(!closed)return {windows:[window]};reads++;
  return {windows:[{...window,workspaces:reads===1?[workspace]:wholeWorkspace?[]:[{...workspace,panes:[{surfaces:[{id:'sibling'}]}]}]}]};
 };
 try{if(wholeWorkspace)await bridge.manage({action:'close-workspace',window_id:'window',workspace_id:target.workspace_id,confirmed:true});else await bridge.action({action:'close',...target});assert.ok(reads>=2,'A close acknowledgement precedes the actual native removal')}finally{bridge.close()}
});

// A closed tab is remembered per workspace and recovered as a new tab with its name and working folder (NAV-93a).
function closedTabBridge(){
 const bridge=new CmuxBridge(),calls=[];
 const tab=(id,title,tty)=>({id,type:'terminal',title,tty}),inWorkspace=(id,...surfaces)=>({id,panes:[{surfaces}]});
 const window={id:'window',groups:[],workspaces:[inWorkspace('a',tab('a1','build','ttys001'),tab('a2','logs','ttys002')),inWorkspace('b',tab('b1','other','ttys003'),tab('b2','spare','ttys004'))]};
 let closed=0;
 bridge.tree=async()=>({windows:[window]});
 bridge.target=async params=>({surfaces:[{id:'x',type:'terminal'},{id:params.surface_id,type:'terminal'}]});
 bridge.ttyProcesses=async tty=>bridge.processes?.[tty]??[{pid:tty,command:'-zsh'}];
 bridge.workingDirectory=async processes=>({ttys001:'/work/build',ttys002:'/work/logs',ttys003:'/work/other'})[processes[0].pid];
 bridge.rpc=async(method,params)=>{
  calls.push({method,params});
  if(method==='surface.resume.get')return {restore_record:bridge.agents?.[params.surface_id]??null};
  if(method==='system.tree'){closed++;return {windows:[{...window,workspaces:window.workspaces.map(w=>({...w,panes:[{surfaces:[...w.panes[0].surfaces.filter(s=>!bridge.gone?.has(s.id)),...(bridge.made??[]).filter(s=>s.workspace===w.id&&!bridge.gone?.has(s.id))]}]}))}]}}
  if(method==='surface.close'){(bridge.gone??=new Set()).add(params.surface_id);return params}
  if(method==='surface.create'){const id='new-'+params.workspace_id;(bridge.made??=[]).push({id,type:'terminal',workspace:params.workspace_id,title:undefined});return {pane_id:'pane',surface_id:id}}
  if(method==='surface.action'){bridge.made.find(s=>s.id===params.surface_id).title=params.title;return {}}
  throw Error(method);
 };
 return {bridge,calls};
}

test('recovering in a workspace reopens the tab closed last there, with its name and folder, and then the one before it',async()=>{
 const {bridge,calls}=closedTabBridge();
 try{
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a1'});
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a2'});
  const first=await bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'});
  assert.deepEqual(first,{window_id:'window',workspace_id:'a',pane_id:'pane',surface_id:'new-a'});
  assert.deepEqual(calls.find(c=>c.method==='surface.create').params,{workspace_id:'a',type:'terminal',focus:false,working_directory:'/work/logs'});
  assert.deepEqual(calls.findLast(c=>c.method==='surface.action').params,{workspace_id:'a',surface_id:'new-a',action:'rename',title:'logs'});
  await bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'});
  assert.equal(calls.filter(c=>c.method==='surface.create').at(-1).params.working_directory,'/work/build');
  await assert.rejects(bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'}),e=>e.status===409&&e.message==='No closed tabs to recover in this workspace');
 }finally{bridge.close()}
});

test('a tab closed with its agent running reopens with cmux resuming that agent; one whose agent had quit reopens as a shell',async()=>{
 const {bridge,calls}=closedTabBridge(),agent={launch_command:{executable_path:'/bin/codex'},legacy_command:"cd -- '/work/build' && codex resume s1\n"};
 bridge.agents={a1:agent,a2:{...agent,legacy_command:'codex resume s2\n'}};
 bridge.processes={ttys001:[{pid:'ttys001',command:'-zsh'},{pid:'9',command:'/bin/codex'}]};
 const created=()=>calls.filter(c=>c.method==='surface.create').at(-1).params;
 try{
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a1'});
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a2'});
  await bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'});
  assert.equal(created().initial_input,undefined,'a quit agent stays quit');
  await bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'});
  assert.equal(created().initial_input,"cd -- '/work/build' && codex resume s1\r");
 }finally{bridge.close()}
});

test('a tab closed in one workspace is not recovered in another',async()=>{
 const {bridge}=closedTabBridge();
 try{
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a1'});
  await assert.rejects(bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'b'}),e=>e.status===409);
 }finally{bridge.close()}
});

test('recovering in a workspace that is gone is a 404 and creates nothing',async()=>{
 const {bridge,calls}=closedTabBridge();
 try{
  await assert.rejects(bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'gone'}),e=>e.status===404);
  assert.equal(calls.some(c=>c.method==='surface.create'),false);
 }finally{bridge.close()}
});

test('recovery answers only after cmux lists the new tab, since the client reloads the tree as soon as it does',async()=>{
 const {bridge}=closedTabBridge(),inner=bridge.rpc;let created=false,hiddenReads=0;
 bridge.rpc=async(method,params)=>{
  if(method==='surface.create')created=true;
  const result=await inner(method,params);
  if(method==='system.tree'&&created&&hiddenReads++<2)return {windows:result.windows.map(w=>({...w,workspaces:w.workspaces.map(x=>({...x,panes:[{surfaces:x.panes[0].surfaces.filter(s=>!s.id.startsWith('new-'))}]}))}))};
  return result;
 };
 try{
  await bridge.action({action:'close',workspace_id:'a',surface_id:'a1'});
  await bridge.manage({action:'recover-tab',window_id:'window',workspace_id:'a'});
  assert.ok(hiddenReads>=3,'the tab was not listed yet when recovery answered');
 }finally{bridge.close()}
});
