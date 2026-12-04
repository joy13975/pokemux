import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { JSDOM, VirtualConsole } from 'jsdom';
import { RenderGrid } from '../grid.mjs';
import { KanaComposer } from '../kana.mjs';
const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
function terminal(standalone=false,width=390,tabCount=1) {
  const virtualConsole=new VirtualConsole();virtualConsole.on('jsdomError',error=>{if(error.type==='unhandled-exception')throw error});
  const dom = new JSDOM(html, { virtualConsole, url: 'https://pokemux-test.invalid', runScripts: 'outside-only', pretendToBeVisual: true }), w = dom.window;
  w.localStorage.setItem("cmux-pocket-customizations",JSON.stringify({shortcuts:[],snippets:[],keyboardMode:"custom",}));
  w.resizeObservers=[];w.ResizeObserver = class { constructor(callback){this.callback=callback;this.targets=new Set();w.resizeObservers.push(this)} observe(target){this.targets.add(target)} disconnect(){this.targets.clear()} };
  w.HTMLElement.prototype.setPointerCapture=()=>{};
  w.document.elementFromPoint=(x,y)=>[...w.document.querySelectorAll('body *')].reverse().find(element=>{const r=element.getBoundingClientRect();return !element.closest('[hidden]')&&r.width>0&&r.height>0&&x>=r.left&&x<r.right&&y>=r.top&&y<r.bottom})||null;
  w.matchMedia = query => ({ matches:query.includes('max-width')&&width<1000||query.includes('max-height')||standalone&&query.includes('display-mode') });
  w.visualViewport = { width, height: 844, scale: 1, offsetTop: 0, offsetLeft:0, addEventListener() {} };
  for(const [key,value] of Object.entries({width,height:844}))Object.defineProperty(w.screen,key,{value,configurable:true});
  w.document.querySelector('#edgeLayer').getBoundingClientRect=()=>({top:w.visualViewport.offsetTop,bottom:w.visualViewport.offsetTop+w.visualViewport.height});
  w.EventSource = class { constructor() { w.fixtureStream=this; } addEventListener() {} close() { this.closed=true; } };
  w.HTMLDialogElement.prototype.showModal=function(){this.open=true;this.dataset.modal='true';};
  w.HTMLDialogElement.prototype.show=function(){this.open=true;delete this.dataset.modal;};
  w.HTMLDialogElement.prototype.close=function(){this.open=false;this.dispatchEvent(new w.Event('close'));};
  w.__RenderGrid = RenderGrid;w.__KanaComposer=KanaComposer;
  w.actions=[];w.fetch=async(path,options)=>{if(path==='/api/action')w.actions.push(JSON.parse(options.body));return {ok:true,status:200,json:async()=>({})};};
  const script = html.split('<script type="module">\n')[1].split('</script>')[0];
  w.eval(script.slice(0, script.lastIndexOf('(async()=>{')) + `
    RenderGrid=window.__RenderGrid;KanaComposer=window.__KanaComposer;kana=new KanaComposer();
    const fixture=workspace('owned-workspace','Owned workspace',null,'','',[pane('owned-pane',[surface('owned-surface','Owned terminal')])],'owned-window');
    if (${tabCount}>1)fixture.panes[0].tabs.push(surface('owned-next','Next terminal'));
    workspaces.push(fixture);current=fixture;selectedWindow=fixture.window;connected=true;
    const initialFrame={format:'cmux.render-grid.v1',render_epoch:'owned-epoch',render_revision:1,full:true,rows:3,columns:30,row_spans:[{row:0,column:0,text:'hello 日本語',cell_width:12}],cursor:{row:0,column:12,visible:true,style:'bar'}};const model=new RenderGrid();model.apply(initialFrame);grids.set('owned-surface',model);
    render();window.fixtureUI={openDialog,keyboardDialog,openSidebar};
  `);
  return dom;
}
function pointer(w,target,type,x,y){const e=new w.Event(type,{bubbles:true,cancelable:true});Object.assign(e,{pointerId:9,button:0,isPrimary:true,clientX:x,clientY:y});target.dispatchEvent(e);return e}
function box(target,width){target.getBoundingClientRect=()=>({x:0,y:0,left:0,top:0,right:width,bottom:844,width,height:844})}
test('left edge drawer follows partial drag and reversal cancels without blocking content',()=>{
 const dom=terminal(true),w=dom.window,d=w.document;
 try{const edge=d.querySelector('[data-edge="left"]');assert.ok(edge);box(d.querySelector('#sidebar'),300);pointer(w,edge,'pointerdown',4,200);pointer(w,edge,'pointermove',94,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),true);assert.equal(Number(d.querySelector('#shell').style.getPropertyValue('--sidebar-progress')),.3);const alpha=Number(d.querySelector('#shell').style.getPropertyValue('--sidebar-opacity'));assert.ok(alpha>0&&alpha<.3,'Initial scrim fades more gently than linear drawer movement');assert.notEqual(d.querySelector('#content').inert,true);pointer(w,edge,'pointermove',14,200);pointer(w,edge,'pointerup',14,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);assert.equal(d.querySelector('#sidebar').inert,true);assert.equal(w.actions.length,0)}finally{w.close()}
});
test('left drawer commits on release and reverse drag dismisses it while vertical scrolling does not',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{const edge=d.querySelector('[data-edge="left"]');assert.ok(edge);const sidebar=d.querySelector('#sidebar');box(sidebar,300);pointer(w,edge,'pointerdown',4,200);pointer(w,edge,'pointermove',204,200);pointer(w,edge,'pointerup',204,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);assert.equal(d.querySelector('#content').inert,true);assert.equal(d.querySelector('#viewportDock').inert,true);assert.equal(d.querySelector('#floatingLayer').inert,true);pointer(w,sidebar,'pointerdown',120,200);pointer(w,sidebar,'pointermove',120,350);pointer(w,sidebar,'pointerup',120,350);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);pointer(w,sidebar,'pointerdown',220,200);pointer(w,sidebar,'pointermove',20,200);pointer(w,sidebar,'pointerup',20,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);assert.equal(d.querySelector('#content').inert,false);assert.equal(d.querySelector('#viewportDock').inert,false);assert.equal(d.querySelector('#floatingLayer').inert,false)}finally{w.close()}
});
test('right drawer previews nonmodally, reverses, and settles modal only after release',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{const edge=d.querySelector('[data-edge="right"]');assert.ok(edge);const dialog=d.querySelector('#dialog');box(dialog,300);pointer(w,edge,'pointerdown',386,200);pointer(w,edge,'pointermove',296,200);assert.equal(dialog.open,true);assert.equal(dialog.classList.contains('app-drawer'),true);assert.equal(dialog.dataset.modal,undefined);assert.equal(Number(dialog.style.getPropertyValue('--drawer-progress')),.3);pointer(w,edge,'pointermove',376,200);pointer(w,edge,'pointerup',376,200);assert.equal(dialog.open,false);pointer(w,edge,'pointerdown',386,200);pointer(w,edge,'pointermove',186,200);pointer(w,edge,'pointerup',186,200);assert.equal(dialog.dataset.modal,'true');assert.equal(dialog.open,true);pointer(w,dialog,'pointerdown',180,200);pointer(w,dialog,'pointermove',380,200);pointer(w,dialog,'pointerup',380,200);assert.equal(dialog.open,false)}finally{w.close()}
});
test('cancel restores original drawer state and scrim dismissal leaves UI usable',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{const edge=d.querySelector('[data-edge="left"]');assert.ok(edge);box(d.querySelector('#sidebar'),300);pointer(w,edge,'pointerdown',4,200);pointer(w,edge,'pointermove',204,200);pointer(w,edge,'pointercancel',204,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);d.querySelector('#sidebarToggle').click();d.querySelector('#scrim').click();assert.equal(d.querySelector('#content').inert,false);d.querySelector('#appActions').click();assert.equal(d.querySelector('#dialog').classList.contains('app-drawer'),true);d.querySelector('#dialogClose').click();assert.equal(d.querySelector('#dialog').open,false);assert.equal(w.actions.length,0)}finally{w.close()}
});
test('standalone removes header launch buttons while browser access retains keyboard-accessible launchers',()=>{
 for(const standalone of [false,true]){const dom=terminal(standalone),d=dom.window.document;try{assert.equal(d.querySelector('#sidebarToggle').hidden,standalone);assert.equal(d.querySelector('#appActions').hidden,standalone);assert.equal(d.querySelector('[data-edge="left"]').getAttribute('aria-hidden'),'true')}finally{dom.window.close()}}
});
test('queued close notifications from modal settlement do not restyle the newly open right drawer',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{d.querySelector('#appActions').click();const dialog=d.querySelector('#dialog');dialog.dispatchEvent(new w.Event('close'));assert.equal(dialog.open,true);assert.equal(dialog.classList.contains('app-drawer'),true);assert.equal(dialog.dataset.modal,'true')}finally{w.close()}
});
test('native touch cancellation is restricted to a single edge contact',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{for(const [target,count,prevented] of [[d.querySelector('[data-edge="left"]'),1,true],[d.querySelector('.terminalwrap'),1,false],[d.querySelector('[data-edge="right"]'),2,false]]){const event=new w.Event('touchstart',{bubbles:true,cancelable:true});event.touches=Array.from({length:count},()=>({clientX:2,clientY:200}));event.changedTouches=event.touches;target.dispatchEvent(event);assert.equal(event.defaultPrevented,prevented)}}finally{w.close()}
});
test('drawer drag release cannot activate its starting button and never swallows the next fresh tap',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{d.querySelector('#appActions').click();const dialog=d.querySelector('#dialog'),button=d.querySelector('#menuNewTab');box(dialog,300);let calls=0;button.onclick=()=>calls++;pointer(w,button,'pointerdown',180,200);pointer(w,button,'pointermove',380,200);pointer(w,button,'pointerup',380,200);button.dispatchEvent(new w.MouseEvent('click',{bubbles:true,cancelable:true,detail:1}));assert.equal(calls,0);d.querySelector('#appActions').click();const next=d.querySelector('#menuNewTab');next.onclick=()=>calls++;pointer(w,next,'pointerdown',180,200);pointer(w,next,'pointerup',180,200);next.dispatchEvent(new w.MouseEvent('click',{bubbles:true,cancelable:true,detail:1}));assert.equal(calls,1)}finally{w.close()}
});

test('reversed edge previews preserve the prior shortcut section and scroll position',()=>{
 for(const side of ['left','right']){const dom=terminal(),w=dom.window,d=w.document;try{w.fixtureUI.keyboardDialog('snippets',false);const dialog=d.querySelector('#dialog'),body=d.querySelector('#dialogBody');body.scrollTop=17;box(dialog,300);box(d.querySelector('#sidebar'),300);const edge=d.querySelector('[data-edge="'+side+'"]'),x=side==='left'?4:386,sign=side==='left'?1:-1;pointer(w,edge,'pointerdown',x,200);pointer(w,edge,'pointermove',x+sign*90,200);pointer(w,edge,'pointermove',x+sign*10,200);pointer(w,edge,'pointerup',x+sign*10,200);assert.equal(dialog.open,true,side+' reversal retains prior overlay');assert.equal(d.querySelector('[data-panel].active')?.dataset.panel,'snippets');assert.equal(body.scrollTop,17)}finally{w.close()}}
});
test('pulling either sidebar folds temporary and latched arrow wings immediately',async()=>{
 for(const side of ['left','right'])for(const latched of [false,true]){
  const dom=terminal(),w=dom.window,d=w.document,h=d.querySelector('#cursorJoystick');
  try{
   if(latched){pointer(w,h,'pointerdown',40,300);await new Promise(r=>w.setTimeout(r,400));pointer(w,h,'pointerup',40,300)}else h.click();
   assert.equal(h.getAttribute('aria-expanded'),'true');
   box(d.querySelector('#sidebar'),300);box(d.querySelector('#dialog'),300);
   const edge=d.querySelector('[data-edge="'+side+'"]'),x=side==='left'?4:386,sign=side==='left'?1:-1;
   pointer(w,edge,'pointerdown',x,200);pointer(w,edge,'pointermove',x+sign*90,200);
   assert.equal(h.getAttribute('aria-expanded'),'false',side+' preview must fold the wings');assert.equal(d.querySelector('#cursorWings').hidden,true);assert.equal(h.getAttribute('aria-pressed'),'false');
   pointer(w,edge,'pointercancel',x+sign*90,200);
   assert.equal(h.getAttribute('aria-expanded'),'false','Cancelling the drawer must not restore the latch');assert.equal(w.actions.length,0);
  }finally{w.close()}
 }
});
test('committing the opposite edge transfers overlay ownership but reversing preserves it',()=>{
 const dom=terminal(),w=dom.window,d=w.document;try{w.fixtureUI.openSidebar();box(d.querySelector('#dialog'),300);const edge=d.querySelector('[data-edge="right"]');pointer(w,edge,'pointerdown',386,200);pointer(w,edge,'pointermove',296,200);pointer(w,edge,'pointerup',296,200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);pointer(w,edge,'pointerdown',386,200);pointer(w,edge,'pointermove',186,200);pointer(w,edge,'pointerup',186,200);assert.equal(d.querySelector('#dialog').dataset.modal,'true');assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);assert.equal(d.querySelector('#viewportDock').inert,false)}finally{w.close()}
});
test('wide standalone layout retains launch controls when edge gestures are unavailable',()=>{
 const dom=terminal(true,1200),d=dom.window.document;try{assert.equal(d.querySelector('#appActions').hidden,false);assert.equal(d.querySelector('#sidebarToggle').hidden,false)}finally{dom.window.close()}
});
test('updating an open modal preserves its native top-layer ownership without reopening it',()=>{
 const dom=terminal(),w=dom.window,d=w.document;try{const dialog=d.querySelector('#dialog');let moved=0,opened=0;const append=d.body.append.bind(d.body),showModal=dialog.showModal.bind(dialog);d.body.append=(...nodes)=>{if(dialog.open&&nodes.includes(dialog)){moved++;delete dialog.dataset.modal}append(...nodes)};dialog.showModal=()=>{opened++;if(dialog.open&&dialog.dataset.modal!=='true')throw new w.DOMException('Already nonmodal','InvalidStateError');showModal()};w.fixtureUI.openDialog('Tab','<button>Move left</button>');w.fixtureUI.openDialog('Tab','<button>Move right</button>');assert.equal(dialog.open,true);assert.equal(dialog.dataset.modal,'true');assert.equal(moved,0);assert.equal(opened,1);assert.equal(dialog.textContent.includes('Move right'),true)}finally{w.close()}
});


test('closing a drawer from its child control survives implicit capture transfer',()=>{
 for(const side of ['left','right']){const dom=terminal(),w=dom.window,d=w.document;try{const drawer=d.querySelector(side==='left'?'#sidebar':'#dialog');if(side==='left')w.fixtureUI.openSidebar();else d.querySelector('#appActions').click();box(drawer,300);const child=d.querySelector(side==='left'?'#search':'#menuNewTab'),start=side==='left'?220:80,end=side==='left'?20:280;let captureOwner;w.HTMLElement.prototype.setPointerCapture=function(){captureOwner=this};pointer(w,child,'pointerdown',start,200);pointer(w,child,'pointermove',end,200);pointer(w,child,'lostpointercapture',end,200);pointer(w,captureOwner,'pointerup',end,200);assert.equal(side==='left'?d.querySelector('#shell').classList.contains('sidebar-open'):drawer.open,false,side+' must settle closed after the child loses implicit capture');assert.equal(d.querySelector('#content').inert,false);assert.equal(d.querySelector('#viewportDock').inert,false);assert.equal(d.querySelector('#floatingLayer').inert,false)}finally{w.close()}}
});

test('sidebar search clear restores results and keeps the search field ready',()=>{
 const dom=terminal(),w=dom.window,d=w.document;
 try{w.fixtureUI.openSidebar();const input=d.querySelector('#search'),clear=d.querySelector('#searchClear');assert.ok(clear,'Search needs a clear button');assert.equal(clear.hidden,true);input.value='no matching workspace';input.dispatchEvent(new w.Event('input',{bubbles:true}));assert.equal(clear.hidden,false);assert.equal(d.querySelectorAll('[data-workspace]').length,0);clear.click();assert.equal(input.value,'');assert.equal(clear.hidden,true);assert.ok(d.querySelector('[data-workspace]'));assert.equal(d.activeElement,input);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);assert.equal(w.actions.length,0)}finally{w.close()}
});

function touch(w,target,type,points,at){const event=new w.Event(type,{bubbles:true,cancelable:true});const contacts=points.map(([clientX,clientY],identifier)=>({identifier,target,clientX,clientY}));event.touches=type==='touchend'||type==='touchcancel'?[]:contacts;event.changedTouches=contacts;if(at!==undefined)Object.defineProperty(event,'timeStamp',{value:at});target.dispatchEvent(event);return event}
function scroller(w,left=0,max=200){const wrap=w.document.querySelector('.terminalwrap');Object.defineProperty(wrap,'clientWidth',{value:390});Object.defineProperty(wrap,'scrollWidth',{value:390+max});wrap.scrollLeft=left;box(w.document.querySelector('#sidebar'),300);box(w.document.querySelector('#dialog'),300);return wrap}

function pan(w,target,type,points,at){if(points.length>1)return touch(w,target,type,points,at);const event=new w.Event(type.replace('touchstart','pointerdown').replace('touchmove','pointermove').replace('touchend','pointerup').replace('touchcancel','pointercancel'),{bubbles:true,cancelable:true});Object.assign(event,{pointerId:9,button:0,isPrimary:true,clientX:points[0][0],clientY:points[0][1]});if(at!==undefined)Object.defineProperty(event,'timeStamp',{value:at});target.dispatchEvent(event);return event}
test('content pan consumes scroll travel then pulls a drawer continuously from an interior touch',()=>{
 for(const side of ['left','right']){const dom=terminal(true),w=dom.window,d=w.document;try{const wrap=scroller(w,side==='left'?70:130),x=side==='left'?100:300,sign=side==='left'?1:-1;pan(w,wrap,'touchstart',[[x,250]]);const scroll=pan(w,wrap,'touchmove',[[x+sign*50,250]]);assert.equal(wrap.scrollLeft,side==='left'?20:180);assert.equal(scroll.defaultPrevented,true);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),false);assert.equal(d.querySelector('#dialog').open,false);pan(w,wrap,'touchmove',[[x+sign*160,250]]);assert.equal(wrap.scrollLeft,side==='left'?0:200);const progress=Number((side==='left'?d.querySelector('#shell'):d.querySelector('#dialog')).style.getPropertyValue(side==='left'?'--sidebar-progress':'--drawer-progress'));assert.equal(progress,.3,'Only the90px beyond the boundary pulls the300px drawer');pan(w,wrap,'touchmove',[[x+sign*230,250]]);pan(w,wrap,'touchend',[[x+sign*230,250]]);assert.equal(side==='left'?d.querySelector('#shell').classList.contains('sidebar-open'):d.querySelector('#dialog').dataset.modal==='true',true);assert.equal(w.actions.length,0)}finally{w.close()}}
});
test('boundary pull reverses back into scrolling and cancellation never opens a drawer',()=>{
 for(const side of ['left','right'])for(const end of ['reverse','touchcancel','multitouch']){const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w,side==='left'?0:200),x=side==='left'?100:300,sign=side==='left'?1:-1;pan(w,wrap,'touchstart',[[x,250]]);pan(w,wrap,'touchmove',[[x+sign*160,250]]);assert.equal(Number((side==='left'?d.querySelector('#shell'):d.querySelector('#dialog')).style.getPropertyValue(side==='left'?'--sidebar-progress':'--drawer-progress')),160/300);if(end==='reverse'){pan(w,wrap,'touchmove',[[x-sign*40,250]]);assert.equal(wrap.scrollLeft,side==='left'?40:160);pan(w,wrap,'touchend',[[x-sign*40,250]])}else if(end==='multitouch'){pan(w,wrap,'touchstart',[[x+sign*160,250],[x,300]]);pan(w,wrap,'touchcancel',[[x+sign*160,250],[x,300]])}else pan(w,wrap,'touchcancel',[[x+sign*160,250]]);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),false);assert.equal(d.querySelector('#dialog').open,false);assert.notEqual(d.querySelector('#content').inert,true);assert.equal(w.actions.length,0)}finally{w.close()}}
});
test('terminal vertical movement and selected text keep drawer ownership untouched',()=>{
 for(const selected of [false,true]){const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w);if(selected){const range=d.createRange();range.selectNodeContents(d.querySelector('.terminal'));w.getSelection().addRange(range)}pan(w,wrap,'touchstart',[[120,250]]);const move=pan(w,wrap,'touchmove',[selected?[300,250]:[120,450]]);pan(w,wrap,'touchend',[selected?[300,250]:[120,450]]);assert.equal(move.defaultPrevented,false);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),false);assert.equal(d.querySelector('#dialog').open,false);assert.equal(w.actions.length,0)}finally{w.close()}}
});


test('horizontal scroll momentum stops at either content edge without pulling a drawer',async()=>{
 for(const side of ['left','right']){const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w,side==='left'?40:160),sign=side==='left'?1:-1,frames=new Map();let clock=21,next=0;w.performance.now=()=>clock;w.requestAnimationFrame=fn=>{frames.set(++next,fn);return next};w.cancelAnimationFrame=id=>frames.delete(id);pan(w,wrap,'touchstart',[[200,250]],0);pan(w,wrap,'touchmove',[[200+sign*20,250]],20);pan(w,wrap,'touchend',[[200+sign*20,250]],21);assert.equal(wrap.scrollLeft,side==='left'?20:180);for(let i=0;i<8;i++){clock+=16;const batch=[...frames.values()];frames.clear();for(const frame of batch)frame(clock);await new Promise(r=>w.setTimeout(r,0))}assert.equal(wrap.scrollLeft,side==='left'?0:200);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),false);assert.equal(d.querySelector('#dialog').open,false);pan(w,wrap,'touchstart',[[200,250]],200);pan(w,wrap,'touchmove',[[200+sign*90,250]],220);assert.equal(Number((side==='left'?d.querySelector('#shell'):d.querySelector('#dialog')).style.getPropertyValue(side==='left'?'--sidebar-progress':'--drawer-progress')),.3,'A fresh intentional overscroll pulls the drawer after momentum stopped');pan(w,wrap,'touchcancel',[[200+sign*90,250]],221);assert.equal(w.actions.length,0)}finally{w.close()}}
});
test('native selection established during a long press is not taken over by a drawer pull',()=>{
 const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w);pan(w,wrap,'touchstart',[[120,250]]);const range=d.createRange();range.selectNodeContents(d.querySelector('.terminal'));w.getSelection().addRange(range);const move=pan(w,wrap,'touchmove',[[300,250]]);pan(w,wrap,'touchend',[[300,250]]);assert.equal(move.defaultPrevented,false);assert.equal(d.querySelector('#shell').classList.contains('sidebar-preview'),false);assert.ok(w.getSelection().toString());assert.equal(w.actions.length,0)}finally{w.close()}
});

test('a brief second contact on the joystick cancels a stationary terminal drawer pull',()=>{
 for(const side of ['left','right']){const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w,side==='left'?0:200),sign=side==='left'?1:-1;pan(w,wrap,'touchstart',[[200,250]]);pan(w,wrap,'touchmove',[[200+sign*170,250]]);const joystick=d.querySelector('#cursorJoystick'),first={identifier:9,target:wrap,clientX:200+sign*170,clientY:250},second={identifier:10,target:joystick,clientX:20,clientY:800},event=new w.Event('touchstart',{bubbles:true,cancelable:true});event.touches=[first,second];event.changedTouches=[second];joystick.dispatchEvent(event);const end=new w.Event('touchend',{bubbles:true,cancelable:true});end.touches=[first];end.changedTouches=[second];joystick.dispatchEvent(end);pan(w,wrap,'touchend',[[200+sign*170,250]]);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),false);assert.equal(d.querySelector('#dialog').open,false);assert.equal(w.actions.length,0)}finally{w.close()}}
});

test('final pointer position can complete an interior pull without intermediate moves',()=>{
 const dom=terminal(),w=dom.window,d=w.document;try{const wrap=scroller(w);pan(w,wrap,'touchstart',[[100,250]]);pan(w,wrap,'touchend',[[300,250]]);assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);assert.equal(w.actions.length,0)}finally{w.close()}
});


const fades=d=>({sidebar:d.querySelector('#shell').style.getPropertyValue('--sidebar-fade'),drawer:d.querySelector('#dialog').style.getPropertyValue('--drawer-fade')});
function zones(run,{tabCount=2,screen}={}){
 const dom=terminal(true,390,tabCount),w=dom.window,d=w.document;
 try{
  if(screen)for(const [key,value] of Object.entries(screen))Object.defineProperty(w.screen,key,{value,configurable:true});
  const fresh=()=>{const wrap=scroller(w,0,0);wrap.getBoundingClientRect=()=>({top:50,bottom:790});return wrap};
  run({w,d,wrap:fresh(),fresh,active:()=>d.querySelector('.surfacetab.active').dataset.surface,guide:d.querySelector('#swipeGuide'),sidebar:()=>d.querySelector('#shell').classList,dialog:d.querySelector('#dialog')});
 }finally{w.close()}
}
const sidebarProgress=d=>Number(d.querySelector('#shell').style.getPropertyValue('--sidebar-progress')),guideProgress=guide=>Number(guide.style.getPropertyValue('--swipe-progress')),guideTitle=guide=>guide.querySelector('.swipe-title')?.textContent;
test('a short swipe shows a chip for the tab it will switch to, on the edge that tab lies toward',()=>{
 for(const y of [120,700])zones(({w,wrap,fresh,active,guide,sidebar})=>{
  pointer(w,wrap,'pointerdown',300,y);pointer(w,wrap,'pointermove',270,y);
  assert.equal(guide.hidden,false);assert.equal(guide.dataset.side,'right','Swiping left brings in the tab on the right');
  assert.equal(guideTitle(guide),'Next terminal','The chip names the tab that will replace this one');
  assert.ok(guideProgress(guide)<1&&!guide.hasAttribute('data-armed'),'30 px does not arm a tab change yet');
  pointer(w,wrap,'pointermove',230,y);
  assert.equal(guide.hasAttribute('data-armed'),true,'70 px arms the next tab');assert.equal(sidebar().contains('sidebar-preview'),false);
  pointer(w,wrap,'pointerup',230,y);
  assert.equal(active(),'owned-next');assert.equal(guide.hidden,true);assert.equal(w.actions.length,0);
  const back=fresh();pointer(w,back,'pointerdown',100,y);pointer(w,back,'pointermove',170,y);
  assert.equal(guide.dataset.side,'left','Swiping right brings in the tab on the left');assert.equal(guideTitle(guide),'Owned terminal');
  pointer(w,back,'pointerup',170,y);assert.equal(active(),'owned-surface');
 });
});
const outcomeAfter=(distance,tabCount)=>{
 let result;
 zones(({w,wrap,active,dialog})=>{
  pointer(w,wrap,'pointerdown',380,400);pointer(w,wrap,'pointermove',380-distance,400);pointer(w,wrap,'pointerup',380-distance,400);
  result=dialog.dataset.modal==='true'?'drawer':active()!=='owned-surface'?'tab':'none';
 },{tabCount});
 return result;
};
const rank={none:0,tab:1,drawer:2};
const sweep=(tabCount,from,to,step)=>{const outcomes=[];for(let distance=from;distance<=to;distance+=step)outcomes.push([distance,outcomeAfter(distance,tabCount)]);return outcomes};
test('releasing a swipe does nothing, then switches tab over a wide zone, then opens the drawer, with no gap or going back between them',()=>{
 const short=390,outcomes=sweep(2,10,320,10);
 for(const [index,[distance,outcome]] of outcomes.entries())if(index)assert.ok(rank[outcome]>=rank[outcomes[index-1][1]],`${distance} px gives ${outcome} after ${outcomes[index-1][1]}`);
 const tab=outcomes.filter(([,outcome])=>outcome==='tab').map(([distance])=>distance),drawer=outcomes.filter(([,outcome])=>outcome==='drawer').map(([distance])=>distance);
 assert.ok(tab[0]<=.12*short,`A short swipe already switches tab (from ${tab[0]} px)`);
 assert.ok(drawer[0]-tab[0]>=.14*short,`The tab zone stays wide, over a seventh of the short side (${tab[0]} to ${drawer[0]} px; the zone that felt too short was ${.12*short} px)`);
 assert.ok(drawer[0]>=.22*short&&drawer[0]<=.3*short,`The drawer breaks away after about a quarter of the short side, not the 45% it needed before (from ${drawer[0]} px)`);
 assert.ok(drawer.length&&drawer.at(-1)===320,'A long pull ends in the drawer');
});
test('the chip fills ahead of the finger and then stays put while the finger keeps going',()=>{
 zones(({w,wrap,guide,active})=>{
  pointer(w,wrap,'pointerdown',300,400);pointer(w,wrap,'pointermove',290,400);
  const early=guideProgress(guide);assert.ok(early>.3&&!guide.hasAttribute('data-armed'),`10 px already fills the chip a good way (${early})`);
  pointer(w,wrap,'pointermove',262,400);pointer(w,wrap,'pointermove',230,400);
  assert.equal(guide.hasAttribute('data-armed'),true,'The chip stays armed across the tab zone');assert.equal(guideProgress(guide),1);
  pointer(w,wrap,'pointerup',230,400);assert.equal(active(),'owned-next');
 });
});
test('once armed, the chip outline fills in step with the pull toward the drawer and the drawer takes over when it is full',()=>{
 zones(({w,d,wrap,guide,dialog})=>{
  const chip=guide.querySelector('.swipe-chip');Object.defineProperties(chip,{offsetWidth:{value:200,configurable:true},offsetHeight:{value:56,configurable:true}});
  const fill=()=>Number(guide.querySelector('.swipe-break-fill').getAttribute('stroke-dasharray').split(' ')[0]);
  pointer(w,wrap,'pointerdown',380,400);
  const readings=[];
  for(const distance of [20,34,50,70,85,95]){pointer(w,wrap,'pointermove',380-distance,400);readings.push([distance,fill()])}
  assert.deepEqual(readings.slice(0,2).map(([,value])=>value),[0,0],'Nothing fills before the tab change is armed');
  for(let index=2;index<readings.length;index++)assert.ok(readings[index][1]>readings[index-1][1],`The outline keeps filling (${readings[index-1]} then ${readings[index]})`);
  assert.ok(Math.abs(readings[3][1]-(70-35.1)/(97.5-35.1))<.01,`Halfway through the plateau the outline is half full (${readings[3][1]})`);
  assert.ok(readings.at(-1)[1]>.9&&readings.at(-1)[1]<1,'Just before the break-away it is nearly full');
  assert.match(guide.querySelector('.swipe-break-track').getAttribute('d'),/^M0 1\.5H172A26\.5 26\.5 0 0 1 172 54\.5H0$/,'The outline follows the chip from its screen edge around the rounded end');
  pointer(w,wrap,'pointermove',380-112,400);
  assert.equal(guide.hidden,true);assert.equal(dialog.open,true,'A full outline hands over to the drawer');
  pointer(w,wrap,'pointercancel',268,400);
 });
});
test('past the break the drawer follows the finger and fades in while releasing already opens it',()=>{
 zones(({w,d,wrap,active,guide,dialog})=>{
  pointer(w,wrap,'pointerdown',380,400);pointer(w,wrap,'pointermove',250,400);
  assert.equal(dialog.open,true);assert.equal(guide.hidden,true);
  assert.equal(Number(dialog.style.getPropertyValue('--drawer-progress')),130/300,'The drawer edge sits at the finger');
  const partial=Number(fades(d).drawer);assert.ok(Math.abs(partial-(.1+.9*(130-97.5)/58.5))<.01,`Just past the break the drawer is part-way through its fade (${partial})`);
  pointer(w,wrap,'pointerup',250,400);
  assert.equal(dialog.dataset.modal,'true','Releasing part-way through the fade still opens the drawer');assert.equal(fades(d).drawer,'','An open drawer keeps no swipe fade');assert.equal(active(),'owned-surface');
 });
});
test('with no tab in the swipe direction the drawer comes out at once and fades in over the same distance',()=>{
 {const outcomes=sweep(1,10,200,10);assert.deepEqual(outcomes.map(([,outcome])=>outcome).filter((outcome,index,all)=>!index||outcome!==all[index-1]),['none','drawer'],'With no tab to switch to a swipe either does nothing or opens the drawer');assert.ok(outcomes.find(([,outcome])=>outcome==='drawer')[0]<=70,'The drawer opens after a short deliberate swipe')}
 for(const tabCount of [1,2])zones(({w,d,wrap,fresh,active,guide,sidebar,dialog})=>{
  // With two tabs the first tab has nothing to its left and, once selected, the second has nothing to its right.
  pointer(w,wrap,'pointerdown',100,400);pointer(w,wrap,'pointermove',120,400);
  assert.equal(sidebar().contains('sidebar-preview'),true,'20 px is already a drawer pull');assert.equal(guide.hidden,true);
  assert.equal(sidebarProgress(d),20/300);
  assert.ok(Number(fades(d).sidebar)>.1&&Number(fades(d).sidebar)<1,'The fade starts with the pull');
  pointer(w,wrap,'pointermove',115,400);
  pointer(w,wrap,'pointerup',115,400);
  assert.equal(sidebar().contains('sidebar-open'),false,'A pull shorter than the tab-switch distance cancels');
  pointer(w,wrap,'pointerdown',100,400);pointer(w,wrap,'pointermove',170,400);
  assert.equal(Number(fades(d).sidebar),1,'A tenth and a half of the short side makes it opaque');
  pointer(w,wrap,'pointerup',170,400);
  assert.equal(sidebar().contains('sidebar-open'),true);assert.equal(active(),'owned-surface');
  d.querySelector('#scrim').click();
  const right=fresh();
  if(tabCount===2){pointer(w,right,'pointerdown',300,400);pointer(w,right,'pointermove',230,400);pointer(w,right,'pointerup',230,400);assert.equal(active(),'owned-next')}
  const edge=fresh();
  pointer(w,edge,'pointerdown',300,400);pointer(w,edge,'pointermove',280,400);
  assert.equal(dialog.open,true,'No tab to the right, so the app drawer comes out at once');
  pointer(w,edge,'pointercancel',280,400);
 },{tabCount});
});
test('reversing below the drawer zone withdraws the drawer and re-arms the tab change',()=>{
 zones(({w,wrap,active,guide,dialog})=>{
  pointer(w,wrap,'pointerdown',300,400);pointer(w,wrap,'pointermove',70,400);
  assert.equal(dialog.open,true);
  pointer(w,wrap,'pointermove',230,400);
  assert.equal(dialog.open,false);assert.equal(guide.hidden,false);assert.equal(guide.dataset.side,'right');
  pointer(w,wrap,'pointerup',230,400);
  assert.equal(active(),'owned-next');assert.equal(dialog.open,false);
 });
});
test('the zones scale with the short screen side, so landscape uses the same distances',()=>{
 zones(({w,d,wrap})=>{
  pointer(w,wrap,'pointerdown',300,300);pointer(w,wrap,'pointermove',210,300);
  assert.equal(d.querySelector('#dialog').open,false,'90 px is still the tab zone on a 390 px short side');
  pointer(w,wrap,'pointermove',180,300);
  assert.equal(d.querySelector('#dialog').open,true,'120 px passes the break whatever the screen width, though it is only 14% of the 844 px width');
  pointer(w,wrap,'pointercancel',180,300);
 },{screen:{width:844,height:390}});
});
test('a second contact interrupts a tab swipe and clears the indicator',()=>{
 zones(({w,wrap,active,guide})=>{
  pointer(w,wrap,'pointerdown',280,180);pointer(w,wrap,'pointermove',200,180);
  touch(w,wrap,'touchstart',[[200,180],[215,240]]);
  pointer(w,wrap,'pointerup',200,180);
  assert.equal(active(),'owned-surface');assert.equal(guide.hidden,true);
 });
});
test('a keyboard-zoomed viewport measures the swipe in displayed pixels',()=>{
 const dom=terminal(true,390,2),w=dom.window,d=w.document;
 try{
  Object.assign(w.visualViewport,{height:325,scale:1.334,offsetTop:456});
  const wrap=scroller(w,0,0),layer=d.querySelector('#edgeLayer');
  layer.getBoundingClientRect=()=>({top:0,bottom:325});
  wrap.getBoundingClientRect=()=>({top:35,bottom:222});
  pointer(w,wrap,'pointerdown',65,175);
  pointer(w,wrap,'pointermove',185,175);
  assert.equal(Number(fades(d).sidebar),1,'120 page px is 160 displayed px, past the fade');
  pointer(w,wrap,'pointerup',185,175);
  assert.equal(d.querySelector('#shell').classList.contains('sidebar-open'),true);
  assert.equal(d.querySelector('.surfacetab.active').dataset.surface,'owned-surface');
 }finally{w.close()}
});
