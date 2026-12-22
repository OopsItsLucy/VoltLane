// Exercises the actual lamp meshes, shader inputs and moving assembly.
// Called by coach.test.mjs after it loads all bundled shell resources.
import assert from 'node:assert/strict';
import * as T from 'three';
import {profile,seriesNames} from './coach.js';
import {makeCharging} from './body.js';
import {finishContact,loadParts,loadShell} from './shell.js';
import {isPortLayer} from './portMask.js';
import {rimOutline} from './portFit.js';
import {bedCorners} from './truckLights.js';
const V=(...a)=>new T.Vector3(...a);
function uniforms(material) {
 const sh={
   uniforms:{},
   vertexShader:'#include <begin_vertex>\n#include <project_vertex>',
   fragmentShader:'#include <clipping_planes_fragment>\n#include <opaque_fragment>'
 };
 material.onBeforeCompile(sh);
 assert.ok(sh.fragmentShader.includes('discard'));
 if(material.userData.vlContact)assert.ok(sh.vertexShader.includes('contactShade'));
 return sh.uniforms;
}
export async function checkPorts(model,surface) {
 const scene=new T.Scene(),original=model.clone(true);
 original.traverse(o=>{if(o.isMesh&&o.name.startsWith('rear_lights'))o.material=surface.brake});
 const unit=makeCharging(scene,original);
 // Reproduces a change from the original mesh to a shell with contact shading.
 finishContact(surface.brake);
 const control=uniforms(surface.brake);
 // Only a raised lid can clip the red insert. No tint on the closed side.
 const inserts=[];
 original.traverse(o=>{if(o.isMesh&&o.name.includes('pantulans'))inserts.push(o)});
 assert.ok(inserts.length>0);
 for(const insert of inserts){
   const shader={uniforms:{},vertexShader:'#include <project_vertex>',fragmentShader:'#include <clipping_planes_fragment>\n#include <opaque_fragment>'};
   insert.material.onBeforeCompile(shader);
   assert.ok(shader.fragmentShader.includes('vlLift>.5 && abs(vlLocal.z)'));
   assert.ok(!shader.fragmentShader.includes('outgoingLight*='));
   assert.equal(shader.uniforms.vlLift.value,0);
 }
 let time=0,total=0,clearance=Infinity;
 function tick(reduced=false) {
   const state=unit.update(time+=1000/60,reduced);
   scene.updateMatrixWorld(true);return state;
 }
 const M=new T.Matrix4(),p=V();
 function clear(name){
   assert(!unit.port.visible&&!unit.socket.visible&&!unit.cord.visible,name+' closed');
   assert.equal(control.vlLift.value,0);
   let count=0;unit.port.traverseVisible(o=>{if(o.isMesh)count++});
   assert.equal(count,0,'no pin, collar, socket or second lens on closed glass');
 }
 const fields=new Set();
 for(const name of [...seriesNames,'classic3']){
   await loadShell(name);
   const car=profile(name),frame=car.socketFit,labels=new Map(),parts=[];
   if(car.asset)loadParts(car,surface,(owner,part)=>{
     unit.bindSurface(owner,part,car.asset);
     part.scale.z=car.stretch;part.updateMatrixWorld(true);
     if(owner==='shell'||owner==='trunk'){labels.set(part,owner);parts.push(part)}
   });
   else original.traverse(o=>{if(o.isMesh&&isPortLayer(o.material))parts.push(o)});
   unit.relocate(frame);unit.set({});tick(true);clear(name);
   assert(unit.port.position.distanceTo(frame.center)<1e-8);
   assert(2.38+unit.post.position.z-frame.center.z>.57);
   assert(frame.center.x-(-1.47+unit.post.position.x)>.65);
   assert.equal(unit.post.position.y,0);
   fields.add(frame.key+'-'+frame.stretch);
   const upper=frame.pin,world=unit.axle.getWorldPosition(V());
   assert(upper.z<frame.depth(upper.x,upper.y));
   assert(unit.socket.position.z<-.01);
   for(const c of rimOutline(frame)){
     assert(c.length()>.044,name+' opening too small for connector');
   }
   const spokes=[V()];
   for(let j=0;j<12;j++)spokes.push(V(.034*Math.cos(j*Math.PI/6),.034*Math.sin(j*Math.PI/6),0));
   for(const q of spokes) {
     const hit=unit.port.localToWorld(q.clone());
     const ray=new T.Raycaster(hit.clone().addScaledVector(frame.n,.065),frame.n.clone().negate(),.02,.087);
     const layers=ray.intersectObjects(parts,false);
     assert(layers.length,name+' opening must be on the actual body');
     assert(Math.abs(layers[0].distance-.065)<.016,name+' port depth');
     for(const layer of layers){
       const {object:o}=layer;
       assert(labels.get(o)!=='trunk',name+' charge port must stay on the fixed body');
       assert.ok(isPortLayer(o.material),name+' blocked by '+o.name);
       const {vlPort,vlRim,vlLift}=uniforms(o.material);
       assert.equal(vlLift,control.vlLift);
       p.copy(layer.point).applyMatrix4(vlPort.value);p.z=1;
       assert(vlRim.value.every(plane=>plane.dot(p)<-.0022),name+' cutout too small');
     }
   }
   unit.set({chargePort:true});
   tick(true);
   assert(unit.port.visible&&unit.socket.visible&&!unit.plug.visible);
   const restore=unit.hideSocket();
   assert.equal(control.vlLift.value,0,'restore uncut lamp for widget');
   restore();assert.equal(control.vlLift.value,1);
   unit.set({});tick(true);
   unit.set({charging:true});
   const inverse=new T.Matrix4();
   for(let i=0;i<305;i++){
     if(i===165)unit.set({});
     const s=tick();
     assert(unit.flap.getWorldPosition(p).distanceTo(world)<1e-7,name+' hinge drift');
     assert(unit.sleeve.getWorldPosition(p).distanceTo(world)<1e-7);
     assert.equal(unit.port.visible,control.vlLift.value===1);
     if(i===160){
       assert(s.flow&&s.station);
       assert(unit.plug.position.distanceTo(unit.plugTip)<1e-7);
       assert(unit.plug.quaternion.angleTo(unit.port.quaternion)<1e-6);
       assert(unit.plug.scale.equals(unit.port.scale));
       assert(unit.socket.localToWorld(p.set(0,0,-.0052)).distanceTo(unit.plug.position)<1e-7);
     }
     if(!unit.plug.visible)continue;
     const cable=unit.cord.geometry.attributes.position;
     for(let j=0;j<cable.count;j+=21){
       p.fromBufferAttribute(cable,j);
       assert(Number.isFinite(p.x+p.y+p.z)&&p.y>.03,name+' cable touches floor');
     }
     inverse.copy(unit.plug.matrixWorld).invert();
     for(const leaf of [unit.lid,unit.inner]){
       M.multiplyMatrices(inverse,leaf.matrixWorld);
       const xyz=leaf.geometry.attributes.position;
       for(let j=i%9;j<xyz.count;j+=9){
         p.fromBufferAttribute(xyz,j).applyMatrix4(M);
         if(p.z<-.006||p.z>.173)continue;
         const radius=p.z<.03?.039:p.z<.089?.046:.043;
         const gap=(Math.hypot(p.x,p.y)-radius)*frame.size;
         assert(gap>.001,name+' connector overlaps lid');
         clearance=Math.min(clearance,gap);total++;
       }
     }
   }
   clear(name);
   if(car.asset)for(const part of parts)part.geometry.dispose();
 }
 let corners=0;
 bedCorners(null,null,(_,points)=>{corners++;assert(points.every(point=>point.every(Number.isFinite)))});
 assert.equal(corners,4);
 assert.equal(fields.size,10);
 assert(total>100000&&Number.isFinite(clearance));
 console.log('Charge port · 12 profiles and switch back,',total,'connector samples, minimum clearance', (1000*clearance).toFixed(1),'mm');
}
