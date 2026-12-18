import assert from 'node:assert/strict';
import * as T from 'three';
import {model} from './lens-fixture.mjs';
import {makeDrive,studioSpeed} from './driving.js';
const scene=new T.Scene();scene.add(model);scene.updateMatrixWorld(true);
const before=new Map();
model.traverse(m=>{if(m.isMesh&&/^wheels/.test(m.name))before.set(m,m.matrixWorld.clone())});
const drive=makeDrive(scene,model);
scene.updateMatrixWorld(true);
assert.equal(drive.axles.length,2);
assert.equal(before.size,14);
for(const [part,pose] of before) {
 assert(part.matrixWorld.elements.every((v,i)=>Math.abs(v-pose.elements[i])<1e-5),part.name);
 assert.equal(part.parent.name==='VoltLaneAxle',!/_wheels0_/.test(part.name));
}
assert.equal(studioSpeed(4,110000,100000,true),0);
for(const speed of [0,null,undefined,NaN,Infinity,-128,108])assert.equal(studioSpeed(speed,115000,110000),0);
assert.equal(studioSpeed(6,140000,100000),0);
assert.equal(studioSpeed(6,120000,120000),0);
assert(drive.step({metres:4,until:120000},101000,.04,false));
assert(drive.lane.visible);
assert(drive.lane.material.uniforms.phase.value>0);
for(const {pivot,radius} of drive.axles){
 assert(pivot.rotation.x<0);
 assert(Math.abs(drive.lane.material.uniforms.phase.value+pivot.rotation.x*radius)<1e-6);
}
assert(drive.step({metres:-4,until:120000},101040,.04,false));
assert(drive.step({metres:-4,until:120000},101080,.04,false));
assert(drive.lane.material.uniforms.phase.value<0);
assert(drive.axles.every(a=>a.pivot.rotation.x>0));
for(let i=0;i<800;i++)drive.step({metres:(i%72)-36,until:120000},101080+i*15,.015,false);
scene.updateMatrixWorld(true);
for(const [part,pose] of before) {
 if(/_wheels0_/.test(part.name))assert.deepEqual(part.matrixWorld.elements,pose.elements);
 if(/_wheels3_/.test(part.name)){
  const center=new T.Box3().setFromObject(part,true).getCenter(new T.Vector3());
  assert(center.distanceTo(part.parent.position)<.001);
 }
}
assert(!drive.step({metres:-4,until:120000},120000,.04,false));assert(!drive.lane.visible);
for(const hz of [15,30,60,120]){
 for(const kmh of [20,150,-20,0]){
  const m=kmh/3.6;
  let before=drive.lane.material.uniforms.phase.value, travel=0;
  for(let i=0;i<hz;i++){
   const stamp=101000+i*(1000/hz);
   assert.equal(studioSpeed(m,stamp+100,stamp),m);
   drive.step({metres:m,until:stamp+100},stamp,1/hz,false);
   const v=drive.lane.material.uniforms.phase.value;
   travel+=v-before+7.6*Math.round((before-v)/7.6);before=v;
  }
  assert(Math.abs(travel-m)<1e-6);
 }
}
const base=drive.axles[0].pivot.rotation.x;
drive.step({metres:41.67,until:102000},101000,12,false);
assert.equal(base,drive.axles[0].pivot.rotation.x,'no catch-up after sleep');
assert(!drive.step({metres:41.67,until:102000},101000,.016,true));
assert.equal(studioSpeed(150/3.6,102000,101000)/studioSpeed(20/3.6,102000,101000),7.5);
console.log('Driving · 2 measured axles, 12 rotating meshes, 2 stationary calipers, forward/reverse, time limits and reduced motion passed.');
