import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import vm from 'node:vm';
import {JSDOM} from 'jsdom';
import {CmuxBridge,RequestError} from '../bridge.mjs';
const html=readFileSync(new URL('../index.html',import.meta.url),'utf8');
test('workspace close sends confirmation only after the red button; Cancel does not close',async()=>{
 const f=fixture();try{vm.runInContext(html.slice(html.indexOf('function workspaceMenu('),html.indexOf('function newWorkspaceMenu(')),f.ctx);const workspace={id:'busy-workspace',window:'window',name:'Busy',group:null};
  f.ctx.workspaceMenu(workspace);f.$('closeWorkspace').click();assert.equal(f.calls.length,0);f.$('cancel').click();assert.equal(f.$('dialog').open,false);assert.equal(f.calls.length,0);
  f.ctx.workspaceMenu(workspace);f.$('closeWorkspace').click();f.ctx.current={id:'other-workspace'};await f.$('closeConfirmed').onclick();assert.deepEqual(f.calls,[{path:'manage',body:{action:'close-workspace',window_id:'window',workspace_id:workspace.id,confirmed:true}}]);assert.equal(f.$('dialog').open,false);
 }finally{f.dom.window.close()}
});
test('only explicit confirmation permits closing a busy native workspace',async()=>{
 const bridge=new CmuxBridge(),closed=[];bridge.tree=async()=>({windows:[{id:'window',groups:[],workspaces:[{id:'busy'}]}]});bridge.rpc=async(method,params)=>{if(method==='system.tree')return {windows:[]};assert.equal(method,'workspace.close');if(params.force!==true)throw new Error('confirmation_required');closed.push(params.workspace_id);return{workspace_id:params.workspace_id}};
 try{const request={action:'close-workspace',window_id:'window',workspace_id:'busy'};for(const extra of [{},{force:true},{confirmed:'true'}]){await assert.rejects(bridge.manage({...request,...extra}),/confirmation_required/);assert.equal(closed.length,0)}await bridge.manage({...request,confirmed:true});assert.deepEqual(closed,['busy'])}finally{bridge.close()}
});
function fixture(){
 const dom=new JSDOM(html),document=dom.window.document,$=id=>document.getElementById(id),calls=[];
 const current={id:'workspace',window:'window',group:'group',panes:[{id:'pane',tabs:[{id:'created-tab'}]}]};
 const ctx=vm.createContext({document,$,current,selectedWindow:'window',esc:String,api:async(path,body)=>{calls.push({path,body:JSON.parse(JSON.stringify(body))});return{workspace_id:'created-workspace',surface_id:'created-tab'}},loadTree:async()=>{},manageWithFit:body=>ctx.api('manage',body),selectWorkspace:id=>{calls.push({workspace:id});ctx.current=current},selectSurface:(pane,id)=>calls.push({pane,surface:id}),say:message=>calls.push({error:message}),openDialog(title,body){$('dialogTitle').textContent=title;$('dialogBody').innerHTML=body;$('dialog').open=true}});
 $('dialog').close=()=>{$('dialog').open=false};
 for(const name of ['newTab','editName','createWorkspace'])vm.runInContext(html.match(new RegExp('(?:async )?function '+name+'\\([^\\n]+'))[0],ctx);
 return{dom,$,ctx,calls};
}
for(const [action,title,value]of[['createWorkspace','New workspace','New workspace'],['newTab','New terminal tab','Terminal']]){
 test(action+' asks before creating, selects the default, and Cancel creates nothing',async()=>{const f=fixture();try{await f.ctx[action]();assert.equal(f.calls.length,0);assert.equal(f.$('dialogTitle').textContent,title);const input=f.$('newName');assert.equal(input.value,value);assert.equal(f.dom.window.document.activeElement,input);assert.equal(input.selectionStart,0);assert.equal(input.selectionEnd,value.length);f.$('cancel').click();assert.equal(f.$('dialog').open,false);assert.equal(f.calls.length,0)}finally{f.dom.window.close()}});
 test(action+' validates then creates once with the entered name and captured target',async()=>{const f=fixture();try{await f.ctx[action]();f.$('newName').value=' ';await f.$('saveName').onclick();assert.equal(f.calls.length,0);assert.equal(f.$('newName').getAttribute('aria-invalid'),'true');f.ctx.selectedWindow='different';f.ctx.current={id:'different',window:'different',panes:[]};f.$('newName').value='  My name  ';await f.$('saveName').onclick();assert.deepEqual(f.calls[0],{path:'manage',body:action==='newTab'?{action:'new-tab',window_id:'window',workspace_id:'workspace',name:'My name'}:{action:'new-workspace',window_id:'window',group_id:'group',name:'My name'}});assert.equal(f.$('dialog').open,false);if(action==='newTab')assert.deepEqual(f.calls.slice(1),[{workspace:'workspace'},{pane:'pane',surface:'created-tab'}]);else assert.deepEqual(f.calls.slice(1),[{workspace:'created-workspace'}])}finally{f.dom.window.close()}});
}
test('bridge preserves workspace group and names both created native objects',async()=>{const bridge=new CmuxBridge(),calls=[];bridge.tree=async()=>({windows:[{id:'window',groups:[{id:'group'}],workspaces:[{id:'workspace'}]}]});bridge.rpc=async(method,params)=>{calls.push({method,params});return{surface_id:'created-tab'}};try{await bridge.manage({action:'new-workspace',window_id:'window',group_id:'group',name:'My workspace'});assert.deepEqual(calls.shift(),{method:'workspace.create',params:{window_id:'window',group_id:'group',title:'My workspace',focus:false}});await bridge.manage({action:'new-tab',window_id:'window',workspace_id:'workspace',name:'My tab'});assert.deepEqual(calls,[{method:'surface.create',params:{workspace_id:'workspace',type:'terminal',focus:false}},{method:'surface.action',params:{workspace_id:'workspace',surface_id:'created-tab',action:'rename',title:'My tab'}}]);for(const action of ['new-workspace','new-tab'])await assert.rejects(bridge.manage({action,window_id:'window',workspace_id:'workspace',name:' '}),/name/i)}finally{bridge.close()}});
for(const action of ['createWorkspace','newTab'])test(action+' accepts the default and selects the created object',async()=>{const f=fixture();try{f.ctx[action]();await f.$('saveName').onclick();assert.deepEqual(f.calls[1],action==='newTab'?{pane:'pane',surface:'created-tab'}:{workspace:'created-workspace'})}finally{f.dom.window.close()}});
test('confirmation ignores repeated submissions while creation is pending and keeps errors visible for retry',async()=>{const f=fixture();try{let resolve,count=0;f.ctx.api=()=>{count++;return new Promise(r=>resolve=r)};f.ctx.createWorkspace();const pending=f.$('saveName').onclick();await f.$('saveName').onclick();assert.equal(count,1);assert.equal(f.$('saveName').disabled,true);resolve({workspace_id:'created-workspace'});await pending;f.ctx.api=async()=>{throw new Error('Native creation rejected')};f.ctx.newTab();await f.$('saveName').onclick();assert.equal(f.$('dialog').open,true);assert.equal(f.$('saveName').disabled,false);assert.deepEqual(f.calls.at(-1),{error:'Native creation rejected'});f.ctx.api=async()=>({surface_id:'created-tab'});await f.$('saveName').onclick();assert.equal(f.$('dialog').open,false);assert.deepEqual(f.calls.at(-1),{pane:'pane',surface:'created-tab'})}finally{f.dom.window.close()}});

const newTabFit={columns:52,rows:28,client_id:'33333333-3333-4333-8333-333333333333',generation:7};
function newTabBridge(){
 const bridge=new CmuxBridge(),calls=[];
 bridge.tree=async()=>({windows:[{id:'window',groups:[],workspaces:[{id:'workspace'}]}]});
 bridge.rpc=async(method,params)=>{calls.push([method,params]);return method==='surface.create'?{surface_id:'created-tab'}:{}};
 return {bridge,calls};
}
test('a new tab claims its phone size before cmux answers, so the first resize overlaps the page selecting it',async()=>{
 const {bridge,calls}=newTabBridge(),leases=[];
 bridge.leasePhoneViewport=async(target,body)=>{leases.push([target,body]);return {columns:52,rows:28,viewport_generation:12}};
 const result=await bridge.manage({action:'new-tab',window_id:'window',workspace_id:'workspace',name:'T',fit:newTabFit});
 assert.deepEqual(result,{surface_id:'created-tab',viewport_generation:12});
 assert.deepEqual(leases,[[{workspace_id:'workspace',surface_id:'created-tab'},{client_id:newTabFit.client_id,viewport_generation:7,viewport_columns:52,viewport_rows:28,claim:true}]]);
 assert.deepEqual(calls.map(([method])=>method),['surface.create','surface.action'],'The claim follows the rename');
});
test('a phone size cmux rejects for a new tab is reported and the tab is still created',async t=>{
 t.mock.method(console,'error',()=>{});
 const {bridge}=newTabBridge();
 bridge.leasePhoneViewport=async()=>{throw new RequestError(409,'Choose Last Active or Fit Everyone in the cmux terminal size menu first')};
 const result=await bridge.manage({action:'new-tab',window_id:'window',workspace_id:'workspace',name:'T',fit:newTabFit});
 assert.deepEqual(result,{surface_id:'created-tab'});
 assert.match(console.error.mock.calls[0].arguments.join(' '),/Choose Last Active/);
});
test('a new tab without a phone size creates exactly as before',async()=>{
 const {bridge}=newTabBridge();
 bridge.leasePhoneViewport=async()=>{throw new Error('must not claim')};
 assert.deepEqual(await bridge.manage({action:'new-tab',window_id:'window',workspace_id:'workspace',name:'T'}),{surface_id:'created-tab'});
});
