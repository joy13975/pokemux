import assert from 'node:assert/strict';
import { test } from 'node:test';
import { JSDOM } from 'jsdom';
import { DesktopPointer, DesktopView, bindDesktopInput } from '../desktop.mjs';
const sensitivity=()=>({pan:1,pinch:1});

test('desktop trackpad moves a visible pointer; a tap clicks there without focusing the keyboard',()=>{
 const sent=[],views=[],pointer=new DesktopPointer({sensitivity,send:e=>sent.push(e),view:v=>views.push(v)});
 pointer.resize(1000,600,500,300);pointer.down(1,100,100,0);pointer.move(1,150,120,100);pointer.move(1,155,125,650);pointer.up(1,155,125,700);
 assert.equal(sent.filter(e=>e.type==='buttonDown').length,0);assert.ok(sent.some(e=>e.type==='pointerMove'));
 const position=views.at(-1).pointer;assert.ok(position.x>.5&&position.y>.5);
 pointer.down(2,150,120,300);pointer.up(2,150,120,340);
 assert.deepEqual(sent.slice(-2).map(e=>e.type),['buttonDown','buttonUp']);assert.equal(sent.at(-1).x,position.x);assert.equal(sent.at(-1).y,position.y);
});

test('two fingers scroll or pinch locally; cancelled dragging releases the Mac mouse',async()=>{
 const sent=[],views=[],p=new DesktopPointer({sensitivity,send:e=>sent.push(e),view:v=>views.push(v)});p.resize(1000,600,500,300);
 p.down(1,100,100,0);p.down(2,200,100,5);p.move(1,100,140,100);p.move(2,200,140,105);p.up(1,100,140,150);p.up(2,200,140,155);
 assert.ok(sent.some(e=>e.type==='wheel'));assert.equal(sent.filter(e=>e.type==='buttonDown').length,0);
 sent.length=0;p.down(3,100,100,300);p.down(4,200,100,305);p.move(4,280,100,400);p.up(3,100,100,450);p.up(4,280,100,455);
 assert.ok(views.at(-1).zoom>1);assert.equal(sent.filter(e=>e.type==='wheel').length,0);
 p.down(5,100,100,600);p.move(5,120,100,1200);assert.ok(sent.some(e=>e.type==='buttonDown'));p.cancel();assert.equal(sent.at(-1).type,'releaseAll');
 p.down(6,100,100,1500);await new Promise(r=>setTimeout(r,700));assert.equal(views.at(-1).holding,true);p.down(7,200,100,2300);p.up(6,100,100,2400);p.up(7,200,100,2405);assert.equal(views.at(-1).holding,false);
});

test('native desktop input sends composed Unicode, deletion and paste once without treating touches as keyboard activation',()=>{
 const dom=new JSDOM('<textarea></textarea>'),w=dom.window,input=w.document.querySelector('textarea'),texts=[],keys=[];
 bindDesktopInput(input,{text:t=>texts.push(t),key:k=>keys.push(k)});
 assert.ok(input.value.length>0&&input.selectionStart>0,'iOS needs a preceding character to generate native Backspace');
 input.dispatchEvent(new w.InputEvent('beforeinput',{bubbles:true,cancelable:true,inputType:'insertText',data:'é'}));
 input.dispatchEvent(new w.CompositionEvent('compositionstart',{data:''}));input.dispatchEvent(new w.InputEvent('beforeinput',{bubbles:true,cancelable:true,inputType:'insertCompositionText',data:'に'}));input.dispatchEvent(new w.CompositionEvent('compositionend',{data:'日本'}));
 input.dispatchEvent(new w.InputEvent('beforeinput',{bubbles:true,cancelable:true,inputType:'deleteContentBackward'}));
 const paste=new w.Event('paste',{bubbles:true,cancelable:true});paste.clipboardData={getData:()=> 'phone paste'};input.dispatchEvent(paste);
 assert.deepEqual(texts,['é','日本','phone paste']);assert.deepEqual(keys,['Backspace']);assert.notEqual(w.document.activeElement,input);dom.window.close();
});

test('lifting one finger after a pinch immediately returns to pointer panning',()=>{
 const sent=[],p=new DesktopPointer({sensitivity,send:event=>sent.push(event),view:()=>{}});p.resize(1000,600,500,300);
 p.down(1,100,100,0);p.down(2,200,100,5);p.move(2,280,100,100);p.up(2,280,100,120);
 const before=p.x;sent.length=0;p.move(1,150,100,800);p.up(1,150,100,850);
 assert.ok(p.x>before);assert.ok(sent.some(event=>event.type==='pointerMove'));assert.equal(sent.some(event=>event.type==='buttonDown'),false);
});

test('desktop stage preserves remaining pointer contacts and native input focus',()=>{
 const dom=new JSDOM('<div></div><canvas></canvas><textarea></textarea><svg></svg><p></p>'),document=globalThis.document,observer=globalThis.ResizeObserver;globalThis.document=dom.window.document;globalThis.ResizeObserver=class{observe(){}disconnect(){}};
 let viewer;
 try{const d=dom.window.document,stage=d.querySelector('div');stage.setPointerCapture=()=>{};viewer=new DesktopView({sensitivity,stage,canvas:d.querySelector('canvas'),input:d.querySelector('textarea'),cursor:d.querySelector('svg'),status:d.querySelector('p'),text:()=>{},key:()=>{},state:()=>{}});viewer.pointer.resize(1000,600,500,300);
  const event=(pointerId,x,timeStamp)=>({pointerId,clientX:x,clientY:100,timeStamp,pointerType:'touch',preventDefault(){}});stage.onpointerdown(event(1,100,0));stage.onpointerdown(event(2,200,5));stage.onpointermove(event(2,280,100));stage.onpointerup(event(2,280,120));stage.onlostpointercapture(event(2,280,120));const before=viewer.pointer.x;stage.onpointermove(event(1,150,150));assert.ok(viewer.pointer.x>before);
  viewer.input.focus();const click=new dom.window.MouseEvent('mousedown',{bubbles:true,cancelable:true});stage.dispatchEvent(click);assert.equal(click.defaultPrevented,true);assert.equal(d.activeElement,viewer.input);
 }finally{viewer?.destroy();globalThis.document=document;globalThis.ResizeObserver=observer;dom.window.close()}
});

test('zoomed desktop follows a centered pointer until a desktop edge constrains panning',()=>{
 let view;const p=new DesktopPointer({sensitivity,send:()=>{},view:value=>{view=value}});p.resize(1000,600,500,300);p.zoom=2;p.paint();
 p.down(1,100,100,0);p.move(1,150,120,100);p.up(1,150,120,120);
 assert.ok(Math.abs(view.left+p.x*view.width-250)<1e-10);assert.ok(Math.abs(view.top+p.y*view.height-150)<1e-10);
 p.down(2,150,120,200);p.move(2,900,120,300);p.up(2,900,120,320);
 assert.equal(p.x,1);assert.equal(view.left+view.width,500);assert.equal(view.left+p.x*view.width,500);
});

test('pan and pinch sensitivities change gesture response independently',()=>{
 let pan=1,pinch=1;const p=new DesktopPointer({sensitivity:()=>({pan,pinch}),send:()=>{},view:()=>{}});p.resize(1000,600,500,300);
 const move=()=>{p.x=.5;p.down(1,100,100,0);p.move(1,150,100,100);p.up(1,150,100,120);return p.x-.5};const base=move();pan=2;assert.ok(Math.abs(move()/base-2)<1e-10);
 const zoom=()=>{p.zoom=1;p.paint();p.down(1,100,100,0);p.down(2,200,100,0);p.move(2,250,100,100);p.up(1,100,100,120);p.up(2,250,100,120);return p.zoom};const normal=zoom();pinch=2;assert.ok(zoom()>normal);pan=.5;assert.equal(zoom(),normal**2);
});

test('desktop emits input using the stream protocol rather than a control-session sequence',async()=>{
 const {DesktopView}=await import('../desktop.mjs'),{parseHeader,MESSAGE_TYPES}=await import('screen-relay/protocol');let wire;
 const viewer={ready:true,generation:7,socket:{readyState:WebSocket.OPEN,send:value=>{wire=value}}};
 assert.equal(DesktopView.prototype.emit.call(viewer,{type:'keyDown',key:40}),true);
 const header=parseHeader(wire);assert.equal(header.type,MESSAGE_TYPES.input);assert.equal(header.generation,viewer.generation);assert.equal(header.sequence,0);
});

test('existing Ctrl-K shortcut notation does not introduce an unintended Shift press',async()=>{
 const {DesktopView}=await import('../desktop.mjs'),{HID_KEYS}=await import('screen-relay/protocol'),events=[],socket={};
 const viewer={ready:true,socket,queue:Promise.resolve(),emit:e=>events.push(e),message:message=>{throw Error(message)}};
 assert.equal(await DesktopView.prototype.send.call(viewer,'key','Ctrl+K'),true);
 assert.deepEqual(events.filter(e=>e.type==='keyDown').map(e=>e.key),[HID_KEYS.ControlLeft,HID_KEYS.KeyK]);
});

test('two quick one-finger taps send both primary clicks immediately; a stationary hold still right-clicks',()=>{
 const sent=[],p=new DesktopPointer({sensitivity,send:event=>sent.push([event.type,event.button]),view:()=>{}});
 p.resize(1000,600,500,300);
 p.down(1,100,100,0);p.up(1,100,100,40);
 assert.deepEqual(sent.splice(0),[['buttonDown',1],['buttonUp',1]]);
 p.down(2,103,102,160);p.up(2,103,102,200);
 assert.deepEqual(sent.splice(0),[['buttonDown',1],['buttonUp',1]]);
 p.down(3,103,102,250);p.up(3,103,102,900);
 assert.deepEqual(sent,[['buttonDown',3],['buttonUp',3]]);
});

test('closely spaced parallel fingers scroll despite staggered pointer events instead of being mistaken for a pinch',()=>{
 const sent=[],p=new DesktopPointer({sensitivity,send:e=>sent.push(e),view:()=>{}});p.resize(1000,600,500,300);
 p.down(1,100,100,0);p.down(2,140,100,5);p.move(1,100,140,100);p.move(2,140,140,105);p.up(1,100,140,150);p.up(2,140,140,155);
 assert.ok(sent.some(e=>e.type==='wheel'));assert.equal(p.zoom,1);assert.equal(sent.filter(e=>e.type==='buttonDown').length,0);
});

function reconnectHarness(mock,{decoder=true}={}){
 mock.timers.enable({apis:['setTimeout']});
 const saved={};for(const key of ['document','location','ResizeObserver','WebSocket','VideoDecoder','EncodedVideoChunk'])saved[key]=Object.getOwnPropertyDescriptor(globalThis,key);
 const sockets=[],listeners={},starts=[];
 class FakeSocket{static OPEN=1;static CLOSING=2;static CLOSED=3;constructor(url,protocol){this.url=String(url);this.protocol=protocol;this.readyState=1;sockets.push(this)}close(){this.readyState=3}send(){}}
 const define=(key,value)=>Object.defineProperty(globalThis,key,{value,configurable:true,writable:true});
 define('document',{hidden:false,addEventListener:(type,fn)=>{listeners[type]=fn},removeEventListener(){}});
 define('location',{href:'https://pokemux.test/',protocol:'https:'});
 define('ResizeObserver',class{observe(){}disconnect(){}});
 define('WebSocket',FakeSocket);
 if(decoder){define('VideoDecoder',class{});define('EncodedVideoChunk',class{})}else{delete globalThis.VideoDecoder}
 const page=new JSDOM('<div id=stage></div><canvas id=canvas width=1280 height=720></canvas><textarea id=input></textarea><svg id=cursor></svg><p id=status hidden></p>').window.document,element=id=>page.getElementById(id);
 let failStart=false;
 const view=new DesktopView({stage:element('stage'),canvas:element('canvas'),input:element('input'),cursor:element('cursor'),status:element('status'),start:async()=>{starts.push(1);if(failStart)throw new Error('Desktop host is unavailable')},paste(){},state(){},focus(){},text(){},key(){},sensitivity});
 return {view,sockets,starts,listeners,failStart:value=>{failStart=value},status:()=>view.status.textContent,
  restore(){view.destroy();for(const [key,descriptor] of Object.entries(saved)){if(descriptor)Object.defineProperty(globalThis,key,descriptor);else delete globalThis[key]}mock.timers.reset()}};
}
const settle=async()=>{for(let n=0;n<6;n++)await new Promise(setImmediate)};
test('an unexpected disconnect reconnects by itself with a growing, capped delay and never takes control',async({mock})=>{
 const h=reconnectHarness(mock);
 try{
  await h.view.connect();await settle();assert.equal(h.sockets.length,1);
  const delays=[500,1000,2000,4000,5000,5000];
  for(const [attempt,delay] of delays.entries()){
   h.sockets.at(-1).onclose({code:1006});
   assert.match(h.status(),/Desktop disconnected\. Reconnecting/);assert.equal(h.view.status.hidden,false);
   const before=h.sockets.length;
   mock.timers.tick(delay-1);await settle();assert.equal(h.sockets.length,before,`attempt ${attempt+1} waits ${delay} ms`);
   mock.timers.tick(1);await settle();assert.equal(h.sockets.length,before+1);
   assert.equal(new URL(h.sockets.at(-1).url).search,'','An automatic reconnect never takes control from another viewer');
  }
  assert.equal(h.starts.length,delays.length+1,'Each attempt asks the Mac bridge to start the desktop session again');
 }finally{h.restore()}
});
test('a failed start retries too',async({mock})=>{
 const h=reconnectHarness(mock);
 try{
  h.failStart(true);await h.view.connect();await settle();
  assert.match(h.status(),/Desktop host is unavailable\. Reconnecting/);assert.equal(h.sockets.length,0);
  h.failStart(false);mock.timers.tick(500);await settle();assert.equal(h.sockets.length,1);
 }finally{h.restore()}
});
test('control moving to another viewer and an undecodable browser do not retry',async({mock})=>{
 const h=reconnectHarness(mock);
 try{
  await h.view.connect();await settle();h.sockets[0].onclose({code:4001});
  assert.match(h.status(),/another viewer\. Tap Reconnect/);mock.timers.tick(120000);await settle();assert.equal(h.sockets.length,1,'The displaced viewer waits for the user');
 }finally{h.restore()}
 const none=reconnectHarness(mock,{decoder:false});
 try{
  await none.view.connect();assert.match(none.status(),/cannot decode/);mock.timers.tick(120000);await settle();assert.equal(none.starts.length,0);assert.equal(none.sockets.length,0);
 }finally{none.restore()}
});
test('Reconnect, leaving the screen and hiding the page cancel a pending automatic retry',async({mock})=>{
 const h=reconnectHarness(mock);
 try{
  await h.view.connect();await settle();h.sockets[0].onclose({code:1006});
  await h.view.connect(true);await settle();assert.equal(h.sockets.length,2);assert.equal(new URL(h.sockets[1].url).search,'?take=1');
  mock.timers.tick(60000);await settle();assert.equal(h.sockets.length,2,'The manual Reconnect replaced the pending retry');
  h.sockets[1].onclose({code:1006});document.hidden=true;h.listeners.visibilitychange();
  mock.timers.tick(60000);await settle();assert.equal(h.sockets.length,2,'A hidden page does not reconnect in the background');
  document.hidden=false;h.listeners.visibilitychange();await settle();assert.equal(h.sockets.length,3,'Coming back reconnects at once');
  h.sockets[2].onclose({code:1006});h.view.destroy();mock.timers.tick(60000);await settle();assert.equal(h.sockets.length,3,'Leaving the Desktop screen stops retrying');
 }finally{h.restore()}
});
