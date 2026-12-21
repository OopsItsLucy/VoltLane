import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import * as T from 'three';
import {model} from './lens-fixture.mjs';
import {makeDrive} from './driving.js';

const scene=new T.Scene();scene.add(model);scene.updateMatrixWorld(true);
const original=[],fixed=[],brakes=[];
model.traverse(o=>{
 if(!o.isMesh)return;
 if(/^wheels(?:001)?_/.test(o.name))original.push([o,o.visible,o.material,o.scale.x]);
 if(/^hub_/.test(o.name)){fixed.push([o,o.matrixWorld.clone()]);brakes.push([o,o.material]);}
});
const drive=makeDrive(scene,model),kit=drive.kit;
for(const entry of original)entry[3]=entry[0].scale.x; // Axles now use world units.
const band={n:5,finish:0,z:0,lean:3,rows:Array.from({length:18},(_,i)=>[210+45*i,3*i,78])};
const spec={size:19,depth:55,covered:false,shell:false,studs:false,bands:[band]};
const style={wheel:JSON.stringify(spec),rims:'#ACB5C0'};
const faces=()=>kit.mounts.map(o=>o.seat.getObjectByName('VoltLaneRim'));
const exposure=()=>kit.mounts.map(o=>o.seat.getObjectByName('VoltLaneExposure'));
function stock(){
 for(const [part,source] of brakes)assert.equal(part.material,source);
 for(const [m,visible,material,scale] of original){
  assert.equal(m.visible,visible,m.name);assert.equal(m.material,material);assert.equal(m.scale.x,scale);
 }
 assert(faces().every(x=>!x));
}
function checkGeometry(){
 assert.equal(kit.mounts.length,4);
 assert(faces().every(x=>x.isMesh&&x.geometry===faces()[0].geometry&&x.material===faces()[0].material));
 assert.equal(new Set(kit.mounts.map(o=>o.seat.position.x+' '+o.seat.parent.position.z)).size,4);
 for(const {seat,radius,fixed} of kit.mounts){
  assert(Math.abs(seat.position.x)>.95&&Math.abs(seat.position.x)<.97);
  assert(Math.abs(seat.getWorldPosition(new T.Vector3()).distanceTo(fixed.position))<.0001);
  assert.equal(seat.children.length,3);
  assert(seat.getObjectByName('VoltLaneShoulder')?.isMesh);
  for(const item of seat.children){
   const g=item.geometry;
   assert(g.boundingSphere.radius<radius+.01&&g.boundingSphere.radius>.18);
   assert(g.attributes.position.count<65536);
   for(const a of Object.values(g.attributes))assert(a.array.every(Number.isFinite));
  }
 }
 for(const [mesh] of original){
  assert.equal(mesh.visible,/_wheels[34]_|_movsteer_/.test(mesh.name),mesh.name);
 }
}
assert.equal(fixed.length,6);
stock();kit.style(style);checkGeometry();
const first=faces()[0];let freed=0;
first.geometry.addEventListener('dispose',()=>freed++);
first.material.addEventListener('dispose',()=>freed++);
kit.style({...style});assert.equal(first,faces()[0]);assert.equal(freed,0);
for(const [kmh,reduce,moving] of [[150,false,true],[-150,false,true],[150,true,false],[0,false,false]]){
 drive.step({metres:kmh/3.6,until:101000},100000,1/30,reduce);scene.updateMatrixWorld(true);
 assert(exposure().every(m=>m.visible===moving));
 for(const [part,pose] of fixed)assert.deepEqual(part.matrixWorld.elements,pose.elements);
 assert(kit.mounts.every(o=>o.seat.getWorldPosition(new T.Vector3()).distanceTo(o.fixed.position)<.0001));
}
kit.style({...style,rims:'#FF00FF'});assert.equal(freed,2);checkGeometry();
kit.style({wheel:JSON.stringify({...spec,straight:true,silverBrake:true}),rims:'#838995'});
checkGeometry();
for(const [part,source] of brakes)assert.notEqual(part.material,source);
kit.style(style);checkGeometry();
for(const [part,source] of brakes)assert.equal(part.material,source);
// A colour change updates the brake material, never the rotating rim.
for(const series of ['classic3','highland','originalY','juniper','classicS','refreshS','classicX','refreshX','truck']){
 const a={...style,series,edition:'base'};
 kit.style(a);
 const brake=brakes[0][0],stock=brakes[0][1],face=faces()[0];
 assert.notEqual(brake.material,stock);
 for(const calipers of ['#AF31C2','#E7BF24','#000000']){
   kit.style({...a,calipers});
   const shader={uniforms:{},fragmentShader:'#include <map_fragment>'};
   brake.material.onBeforeCompile(shader);
   assert.equal(shader.uniforms.vlCaliper.value.getHexString(),calipers.slice(1).toLowerCase());
   assert.equal(faces()[0],face);
 }
 const edition=series==='truck'?'beast':series.endsWith('X')||series.endsWith('S')?'plaid':'performance';
 kit.style({...a,edition,calipers:''});
 assert.equal(brake.material===stock,series!=='truck');
 kit.style({...a,edition,calipers:'#43D057'});
 assert.notEqual(brake.material,stock);
 kit.style({...a,edition,calipers:'anything else'});
 assert.equal(brake.material===stock,series!=='truck');
}
for(const broken of [null,undefined,'','{',Array(9700).join('0'),{},JSON.stringify({...spec,size:23}),
 JSON.stringify({...spec,straight:1}),JSON.stringify({...spec,silverBrake:'yes'}),
 JSON.stringify({...spec,straight:true,bands:[band,band]}),
 JSON.stringify({...spec,bands:[{...band,n:99}]}),JSON.stringify({...spec,bands:[{...band,rows:[]}]}),
 JSON.stringify({...spec,bands:[band,band,{...band,n:24},{...band,n:24}]}),
 JSON.stringify({...spec,bands:[{...band,rows:band.rows.map(()=>[10,20,1])}]})]){
 kit.style({wheel:broken,rims:'#000000'});stock();
}
let live=0;
if(process.argv[2])for(const entry of Object.values(JSON.parse(readFileSync(process.argv[2])))){
 if(!entry.wheel)continue;
 kit.style({wheel:entry.wheel,rims:'#'+entry.hex});
 checkGeometry();live++;
}
kit.dispose();stock();
assert(kit.mounts.every(m=>!m.seat.children.length));
console.log('Wheel studio · four mounts, fixed brakes, shared geometry, exposure, invalid input, disposal and stock restoration passed.'+(live?' Checked '+live+' app designs.':''));
