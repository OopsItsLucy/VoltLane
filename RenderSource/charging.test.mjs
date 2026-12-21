// Run from RenderSource with "npm test". No vehicle or account involved.
import assert from 'node:assert/strict';
import * as T from 'three';
import {model,distanceAt} from './lens-fixture.mjs';
import {makeCharging} from './body.js';
import {surfaceZ} from './portFit.js';
const scene=new T.Scene();scene.add(model);
const c=makeCharging(scene,model);
let t=0;
function tick(reduced=false) {
 const result=c.update(t+=1000/60,reduced);
 scene.updateMatrixWorld(true);
 return result;
}
const p=new T.Vector3(),q=new T.Vector3(),r=new T.Vector3();
const pos=c.lid.geometry.attributes.position;
let worst=-Infinity,best=Infinity,count=0;
const fixedAxis=c.axle.getWorldPosition(new T.Vector3());
for(let i=0;i<pos.count/2-104;i+=11) {
  p.fromBufferAttribute(pos,i);
  const x=p.x+.012,y=p.y+.008,measured=distanceAt(x,y);
  const height=p.z-measured;
  worst=Math.max(worst,height);best=Math.min(best,height);
  assert(Math.abs(surfaceZ(x,y)-measured)<.0010);
  count++;
}
console.log('Moving lens at rest ·',count,'points, min / max (mm)',(best*1000).toFixed(2),(worst*1000).toFixed(2));
// The leaf is now flush within a millimetre of the sampled glass.
assert(best>.0003&&worst<.0016);
function hinge() {
 const axis=new T.Vector3(1,0,0).applyQuaternion(c.port.quaternion);
 assert(c.flap.getWorldPosition(p).distanceTo(fixedAxis)<1e-7);
 assert(c.sleeve.getWorldPosition(p).distanceTo(fixedAxis)<1e-7);
 for(const part of [c.axle,c.sleeve]){
   p.set(0,1,0).transformDirection(part.matrixWorld);
   assert(Math.abs(p.dot(axis))>.99999);
 }
}
c.set({});tick();
assert(!c.plug.visible && !c.post.visible && !c.cord.visible);
c.set({chargePort:true});
for(let i=0;i<100;i++){const a=tick();assert(!a.flow&&!a.station);hinge()}
assert(c.flap.rotation.x<-1.92);
c.set({});tick(true);assert(c.flap.rotation.x===0);
let minGap=1,counter=0,light=0,last=new T.Vector3(),largest=0;
const inv=new T.Matrix4(),local=new T.Matrix4();
function testFrame(frame) {
 hinge();
 if(!c.plug.visible)return;
 inv.copy(c.plug.matrixWorld).invert();local.multiplyMatrices(inv,c.lid.matrixWorld);
 // Distance of the cover to a conservative, swept connector envelope.
 for(let i=0;i<pos.count;i+=3) {
  q.fromBufferAttribute(pos,i).applyMatrix4(local);
  if(q.z<-.006||q.z>.173)continue;
  const radius=q.z<.03?.039:q.z<.089?.046:.043;
  minGap=Math.min(minGap,Math.hypot(q.x,q.y)-radius);counter++;
 }
 c.plug.getWorldPosition(p);
 if(frame)largest=Math.max(largest,p.distanceTo(last));
 last.copy(p);
 const path=c.cord.geometry.attributes.position;
 for(let i=0;i<path.count;i+=14) {
    r.fromBufferAttribute(path,i);
    assert(Number.isFinite(r.x+r.y+r.z)&&r.y>.03);
 }
}
c.set({chargePort:true,plugged:true,charging:true});
for(let i=0;i<=200;i++){
 const a=tick();testFrame(i);
 if(a.flow){light++;assert(c.plug.position.distanceTo(c.plugTip)<.0016);}
 if(i<45)assert(c.plug.position.distanceTo(c.plugTip)>.30);
}
console.log('Sweep ·',counter,'checks, minimum clearance (mm)',(minGap*1000).toFixed(2),'peak step (mm)',(largest*1000).toFixed(1));
assert(minGap>.001&&largest<.08&&light>45);
assert(c.plug.position.distanceTo(c.plugTip)<1e-7);
assert(c.plug.quaternion.angleTo(c.port.quaternion)<1e-6);
assert(c.socket.localToWorld(p.set(0,0,-.0052)).distanceTo(c.plug.position)<1e-6);
c.set({charging:false,plugged:true});assert(!tick().flow&&c.plug.visible);
assert(c.replay());tick();assert(c.flap.rotation.x>-.02);
c.set({charging:true,plugged:true});const pinned=tick(true);assert(!pinned.flow&&!pinned.moving&&c.plug.visible);
c.set({});
for(let i=0;i<180;i++){const a=tick();hinge();assert(!a.flow)}
assert(!c.plug.visible&&!c.cord.visible&&c.flap.rotation.x===0&&!c.replay());
console.log('Coupler, hinge, power state, replay, disconnect and reduced motion OK');
