import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {JSDOM} from 'jsdom';
import {CmuxBridge} from '../bridge.mjs';
import {RenderGrid} from '../grid.mjs';
import {KanaComposer} from '../kana.mjs';
import {installPopover} from './popover-fixture.mjs';

function client(bridge,tree,notices,fetch){
 const dom=new JSDOM(readFileSync(new URL('../index.html',import.meta.url),'utf8'),{url:'https://pokemux-test.invalid',runScripts:'outside-only',pretendToBeVisual:true}),w=dom.window;
 bridge.rpc=async(method,params)=>{if(method==='system.tree')return structuredClone(tree);if(method==='workspace.group.list')return {groups:[{id:'group',name:'Owned group',anchor_workspace_id:'owned',member_workspace_ids:['owned'],is_empty:false}]};if(method==='notification.list')return {notifications:structuredClone(notices())};throw new Error(method)};
 w.ResizeObserver=class{observe(){}disconnect(){}};w.matchMedia=()=>({matches:true});w.visualViewport={width:428,height:926,scale:1,offsetTop:0,offsetLeft:0,addEventListener(){}};
 w.EventSource=class{addEventListener(){}close(){}};w.HTMLDialogElement.prototype.showModal=function(){this.open=true};w.HTMLDialogElement.prototype.close=function(){this.open=false};installPopover(w);
 w.__RenderGrid=RenderGrid;w.__KanaComposer=KanaComposer;w.fetch=fetch;
 const script=w.document.querySelector('script[type="module"]').textContent;
 w.eval(script.slice(0,script.lastIndexOf('(async()=>{'))+'RenderGrid=window.__RenderGrid;KanaComposer=window.__KanaComposer;kana=new KanaComposer();connected=true;window.loadInventory=loadTree;window.openInbox=inboxDialog;');
 return w;
}
const tree=()=>({windows:[{id:'window',workspaces:[{id:'owned',title:'Owned',panes:[{id:'pane',selected_surface_id:'one',surfaces:[{id:'one',title:'One',type:'terminal'},{id:'two',title:'Two',type:'terminal'}]}]},{id:'other',title:'Other',panes:[{id:'other-pane',surfaces:[{id:'other-tab',title:'Other tab',type:'terminal'}]}]}]}]});

test('live notification read state drives only its tab/workspace indicators and inbox, including workspace-only notices',async()=>{
 const bridge=new CmuxBridge();let notices=[];
 const w=client(bridge,tree(),()=>notices,async path=>({ok:true,status:200,json:async()=>{assert.equal(path,'/api/tree');return bridge.tree()}})),d=w.document;
 const dot=s=>d.querySelector(s+' .dot.amber'),tab=id=>`.surfacetab[data-surface="${id}"]`,workspace=id=>`[data-workspace="${id}"]`;
 try{
  await w.loadInventory();assert.equal(dot(tab('one')),null);
  notices=[{id:'read',workspace_id:'owned',surface_id:'one',title:'Already read',is_read:true},{id:'unread',workspace_id:'owned',surface_id:'two',title:'Agent needs review',is_read:false}];
  await w.loadInventory();assert.ok(dot(tab('two')),'Actual unread notification must produce an orange tab dot');assert.equal(dot(tab('one')),null);assert.ok(dot(workspace('owned')));assert.equal(dot(workspace('other')),null);assert.equal(d.querySelector('#inboxCount').textContent,'1');
  w.openInbox();assert.match(d.querySelector('#dialogBody').textContent,/Agent needs review/);
  notices[1].is_read=true;await w.loadInventory();assert.equal(dot(tab('two')),null);assert.equal(dot(workspace('owned')),null);assert.equal(d.querySelector('#inboxCount').textContent,'0');
  notices.push({id:'workspace-only',workspace_id:'other',surface_id:null,title:'Workspace notice',is_read:false});await w.loadInventory();assert.ok(dot(workspace('other')));assert.equal(dot(workspace('owned')),null);w.openInbox();assert.match(d.querySelector('#dialogBody').textContent,/Workspace notice/);
  notices=[];await w.loadInventory();assert.equal(dot(workspace('other')),null);
 }finally{bridge.close();w.close()}
});

test('reading a tab marks its unread notices and its workspace notices read in cmux, and no others',async()=>{
 const bridge=new CmuxBridge(),marked=[];
 const shape=tree();
 const notices=[{id:'tab',workspace_id:'owned',surface_id:'one',is_read:false},{id:'workspace',workspace_id:'owned',surface_id:null,is_read:false},{id:'sibling',workspace_id:'owned',surface_id:'two',is_read:false},
  {id:'done',workspace_id:'owned',surface_id:'one',is_read:true},{id:'elsewhere',workspace_id:'other',surface_id:null,is_read:false}];
 bridge.rpc=async(method,params)=>{if(method==='system.tree')return structuredClone(shape);if(method==='workspace.group.list')return {groups:[]};if(method==='notification.list')return {notifications:structuredClone(notices)};if(method==='notification.mark_read'){marked.push(params.id);return {marked_read:1}}throw new Error(method)};
 try{
  await bridge.manage({action:'read-tab',window_id:'window',workspace_id:'owned',surface_id:'one'});
  assert.deepEqual(marked.sort(),['tab','workspace']);
  await assert.rejects(bridge.manage({action:'read-tab',window_id:'window',workspace_id:'owned',surface_id:'other-tab'}),/no longer exists/);
 }finally{bridge.close()}
});

test('the client reads the tab it shows while visible, and only that tab',async()=>{
 const bridge=new CmuxBridge(),posts=[];let notices=[{id:'shown',workspace_id:'owned',surface_id:'one',is_read:false}],hidden=true;
 const w=client(bridge,tree(),()=>notices,async(path,init)=>({ok:true,status:200,json:async()=>{if(path==='/api/tree')return bridge.tree();posts.push([path,JSON.parse(init.body)]);return {marked_read:1}}}));
 Object.defineProperty(w.document,'hidden',{get:()=>hidden});
 try{
  await w.loadInventory();assert.deepEqual(posts,[],'a hidden page reads nothing');
  hidden=false;await w.loadInventory();await new Promise(r=>setTimeout(r,0));
  assert.deepEqual(posts,[['/api/manage',{action:'read-tab',window_id:'window',workspace_id:'owned',surface_id:'one'}]]);
  posts.length=0;notices=[{id:'sibling',workspace_id:'owned',surface_id:'two',is_read:false}];await w.loadInventory();await new Promise(r=>setTimeout(r,0));
  assert.deepEqual(posts,[],'a notice on a tab not on screen stays unread');
 }finally{bridge.close();w.close()}
});
