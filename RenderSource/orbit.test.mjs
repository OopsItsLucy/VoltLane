// Run the actual pointer and trackpad callbacks without a WebGL context.
import {tiltDelta,returnEase,idleOrbit} from './orbit.js';
import assert from 'node:assert/strict';
import {loadShell} from './shell.js';
import {readFileSync as read} from 'node:fs';
import {runInNewContext} from 'node:vm';
const source=read(new URL('scene.js',import.meta.url),'utf8');
const start=source.indexOf('function gap()'), end=source.indexOf('\n return {\n view,',start);
assert(start>0&&end>start,'camera input callbacks missing');
const handlers=source.slice(start,end);
function camera(width=402){
 const canvas={setPointerCapture(){}};
 let time=0,serial=0;
 const tasks=new Map(),resets=[];
 const clock={
   setTimeout(f,wait){tasks.set(++serial,[time+wait,f]);return serial},
   clearTimeout(key){tasks.delete(key)},
   performance:{now:()=>time}
 };
 const idle=idleOrbit(id=>resets.push(id),clock);
 function advance(ms){time+=ms;for(const [id,[when,f]] of [...tasks])if(when<=time&&tasks.delete(id))f()}
 const state={advance,resets,idle,tiltDelta,interrupt(){},returning:null,wheelUntil:-1,wheelTurn:false,canvas,host:{clientWidth:width,clientHeight:212},clamp:(a,b,c)=>Math.min(c,Math.max(a,b)),pan:new Map(),angle:-.78,elevation:.26,target:-.78,el:.26,userScale:1,goalScale:1,velocity:0,portReplay:true,detail:false,inspectPlate:false,inspectRim:false,cabinShot:false,still:false,drag:null,startPinch:null,request(){},data:{shot:8},view(){idle.cancel()},window:{}};
 runInNewContext(handlers,state);
 const e=(x,y,timeStamp,pointerId=1)=>({clientX:x,clientY:y,timeStamp,pointerId,button:0});
 return Object.assign(state,{event:e});
}
const near=(x,y)=>assert(Math.abs(x-y)<1e-10,x+' != '+y);
let checks=0;
for(const width of [320,375,402,630,1024,1412]){
 for(const sign of [-1,1]){
  const h=camera(width),c=h.canvas,x=width*.5,initial=h.angle;
  c.onpointerdown(h.event(x,100,0));
  c.onpointermove(h.event(x+sign*width*.15,100,48));
  near(h.angle-initial,sign*.15*5.35);
  near(h.el,.26);near(h.target,h.angle);
  assert(!h.portReplay);
  c.onpointerup(h.event(x+sign*width*.15,100,60));
  assert.equal(Math.sign(h.velocity),sign);
  const old=h.angle;
  c.onwheel({deltaX:sign*70,deltaY:0,preventDefault(){}});
  near(h.target-old,sign*.28);near(h.velocity,0);
  c.onwheel({deltaX:0,deltaY:-20,preventDefault(){}});
  assert(h.goalScale>1);
  c.onpointerdown(h.event(x,100,201));
  c.onpointermove(h.event(x,120,255));
  near(h.angle,old);
  near(h.el,.26+20*1.18/212);
  c.onpointerup(h.event(x,120,370));
  near(h.velocity,0);
  checks++;
 }
}
const sheet=camera();
sheet.data.inDrawer=true;
const yaw=sheet.angle, pitch=sheet.el;
sheet.canvas.onpointerdown(sheet.event(150,75,120));
sheet.canvas.onpointermove(sheet.event(40,138,195));
assert(sheet.el>pitch);assert(sheet.angle<yaw);
sheet.canvas.onpointercancel(sheet.event(40,138,245));
assert.equal(sheet.pan.size,0);

const p=camera();
p.canvas.onpointerdown(p.event(50,100,0));
p.canvas.onpointerdown(p.event(100,100,10,2));
p.canvas.onpointermove(p.event(120,100,25,2));
near(p.goalScale,1.4);near(p.angle,-.78);
const driver=read(new URL('driver.js',import.meta.url),'utf8');
const steps=[];
for(const angle of ['left','right']){
 const start=driver.indexOf('function apply('),end=driver.indexOf('window.snowUpdate',start);
 assert(start>=0&&end>start,'driver entry points');
 runInNewContext(driver.slice(start,end)+';apply()',{loadShell,configuration:{angle,shot:3},lastShot:1,scene:{update(){},style(){},points(){},prime(){},step(s){steps.push(s)}}});
}
assert.deepEqual(steps,[-1,1]);
// Execute the actual update path without rendering a GPU frame. A stale
// delivery cannot undo a new colour, including after a paused update.
{
 const start=driver.indexOf('function apply('),end=driver.indexOf('window.snowRedraw',start);
 assert(start>=0&&end>start);
 const received=[],draws=[],window={};
 const scene={update(d){received.push(d.drawID)},style(){},points(){},prime(){},
   redraw(){draws.push(received.at(-1))},view(){}};
 const doc={hidden:false};
 runInNewContext(driver.slice(start,end),{loadShell,window,scene,configuration:null,lastShot:-1,document:doc});
 const send=(drawID,paint,paused=false)=>window.snowUpdate({drawID,paint,paused,shot:1});
 send(1,'#FFFFFF');send(3,'#990D27');send(2,'#FFFFFF');send(3,'#FFFFFF');
 send(4,'#123368',true);send(5,'#123368');
 doc.hidden=true;send(6,'#E5A7BE');
 assert.deepEqual(received,[1,3,4,5,6]);
 assert.deepEqual(draws,[3,5]);
}

// A horizontal thumb sweep contains small arcs and hand tremor. It cannot
// bob the camera, including on successive gestures in opposite directions.
for(const sign of [-1,1]){
 const h=camera(),c=h.canvas;
 c.onpointerdown(h.event(180,120,0));
 for(let d=2;d<=172;d+=2){
  c.onpointermove(h.event(180+sign*d,120+Math.sin(d/38)*16+d*.045,d+15));
  near(h.el,.26);
 }
 h.advance(9000);assert.deepEqual(h.resets,[]);
 c.onpointerup(h.event(199,120,200));h.advance(4999);assert.deepEqual(h.resets,[]);
 c.onpointerdown(h.event(180,120,8200));h.advance(6000);assert.deepEqual(h.resets,[]);
 c.onpointerup(h.event(180,120,14400));h.advance(4999);assert.deepEqual(h.resets,[]);
 h.advance(1);assert.deepEqual(h.resets,[8]);h.advance(9000);assert.equal(h.resets.length,1);
}
p.canvas.onpointerup(p.event(120,100,26,2));p.advance(8000);
assert.deepEqual(p.resets,[]);
p.canvas.onlostpointercapture(p.event(50,100,28));p.advance(5000);
assert.deepEqual(p.resets,[8]);
const w=camera();
function wheel(x,y,t){w.canvas.onwheel({deltaX:x,deltaY:y,timeStamp:t,preventDefault(){}})}
wheel(49,2,200);wheel(2,3,202);
near(w.goalScale,1);w.advance(4990);wheel(0,-25,5190);
w.advance(4990);assert.deepEqual(w.resets,[]);
w.idle.hide(true);w.advance(10000);assert.deepEqual(w.resets,[]);
w.idle.hide(false);w.advance(0);assert.deepEqual(w.resets,[8]);
wheel(20,0,6000);w.canvas.ondblclick();w.advance(6000);
assert.deepEqual(w.resets,[8]);
const r=camera();r.idle.moved(19);r.idle.cancel();r.advance(9500);
assert.deepEqual(r.resets,[]);
r.idle.hold();r.idle.release();r.advance(8000);assert.deepEqual(r.resets,[]);
for(let i=0;i<1000;i++)assert(returnEase(i/1000)<returnEase((i+1)/1000));
near(returnEase(-1),0);near(returnEase(.5),.5);near(returnEase(2),1);
assert(returnEase(.01)<.00002);
assert(tiltDelta(140,12)===0&&tiltDelta(0,-17)===-17);
console.log('Orbit · '+checks+' directional gestures, level thumb arcs, 5 s idle, hold, pinch, cancellation, trackpad, background, smooth return and camera buttons passed.');

// Cover a tab change and a WebKit detachment with a missing pointerup.
const swapped=camera(), sc=swapped.canvas;
sc.onpointerdown(swapped.event(80,90,0));
sc.onpointermove(swapped.event(202,90,50));
swapped.releaseInput();
swapped.idle.cancel();swapped.data.shot=10;
sc.onpointermove(swapped.event(310,90,60));
swapped.advance(6500);
assert.deepEqual(swapped.resets,[]);
sc.onpointerdown(swapped.event(20,70,80,3));
sc.onpointerdown(swapped.event(40,70,100,4));
sc.onpointermove(swapped.event(135,70,133,4));
swapped.idle.hide(true);swapped.releaseInput();swapped.advance(7600);
assert.deepEqual(swapped.resets,[]);
swapped.idle.hide(false);swapped.advance(1);
assert.deepEqual(swapped.resets,[10]);assert.equal(swapped.pan.size,0);
sc.onpointerdown(swapped.event(32,102,8000,7));
sc.onpointermove(swapped.event(185,102,8100,7));
sc.onpointerdown({...swapped.event(51,105,8200,8),isPrimary:true});
sc.onpointermove(swapped.event(194,105,8400,8));
sc.onpointerup(swapped.event(200,106,8420,8));
swapped.advance(5001);assert.deepEqual(swapped.resets,[10,10]);
sc.setPointerCapture=()=>{throw new Error('detached')};
sc.onpointerdown(swapped.event(125,170,8500,9));assert.equal(swapped.pan.size,0);
swapped.idle.moved(11);swapped.advance(5001);
assert.deepEqual(swapped.resets,[10,10,11]);
console.log("Tab switches, missing pointerup, fresh primary touch and interrupted pinch recovery passed.");
