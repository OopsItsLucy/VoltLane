// Run the actual seat geometry and camera math without a WebGL context.
// Only the dashboard's Canvas2D paint calls are stubbed here.
import assert from 'node:assert/strict';
import * as T from 'three';
import {profile,seriesNames} from './coach.js';
import {makeCockpit,cabinFinish} from './cockpit.js';
import {model} from './lens-fixture.mjs';
import {readFileSync as read} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {loadShell,loadParts} from './shell.js';
import {cabinPlan} from './cabinLayout.js';

const noop=()=>{};
const gradient=()=>({addColorStop:noop});
const context=new Proxy({createLinearGradient:gradient,createRadialGradient:gradient},{
 get:(o,k)=>o[k]??noop
});
globalThis.document={head:{appendChild(el){
 const k=/^Body-([A-Z0-9]+)\.js$/.exec(el.src)[1];
 const env={};
 runInNewContext(read(new URL('../VoltLane/Renderer/'+el.src,import.meta.url),'utf8'),env);
 globalThis['VLModel'+k]=env['VLModel'+k];
 queueMicrotask(el.onload);
}},createElement(type){
 if(type==='script')return {remove(){}};
 assert.equal(type,'canvas');
 return {getContext:type=>{assert.equal(type,'2d');return context}};
}};

const root=new T.Group();
root.add(model);
const scene=new T.Scene(), cabin=makeCockpit(scene,root);
const surface=Object.fromEntries(['paint','chrome','leather','led','brake','roof','glass','upholstery'].map(m=>[m,new T.MeshStandardMaterial()]));
const ice={seats:'#F1F1E9'}, charcoal={seats:'#222428'};
assert.equal(cabinFinish(profile('classic3'),ice).early,true);
assert.equal(cabinFinish(profile('classic3'),{...ice,earlyConsole:false}).early,false);
assert.equal(cabinFinish(profile('highland'),{...ice,earlyConsole:true}).early,false);
assert.notEqual(cabinFinish(profile('classic3'),ice).fascia,cabinFinish(profile('classic3'),charcoal).fascia);
assert.equal(cabinFinish(profile('refreshS','plaid'),ice).wheel,'yoke');
assert.equal(cabinFinish(profile('classicX'),ice).heritage,true);
assert.equal(cabinFinish(profile('refreshX'),ice).heritage,false);
assert.equal(cabinFinish(profile('juniper','performance'),ice).carbon,true);
assert.equal(cabinFinish(profile('standardY'),ice).carbon,false);
const screens=[[393,266],[370,211],[880,472],[310,140],[274,536]];
const close=(a,b)=>assert.ok(Math.abs(a-b)<.00001,a+' vs '+b);
let checks=0, models=0;
for(const name of seriesNames){
 const variants=['base'];
 if(!['standardY','longY'].includes(name)){
   variants.push(name==='truck'?'beast':['refreshS','refreshX'].includes(name)?'plaid':'performance');
 }
 for(const edition of variants){
  models++;
  const body=profile(name,edition), plan=cabinPlan(name);
  if(body.asset)await loadShell(name);
  const accessories=new T.Group();accessories.scale.z=body.stretch;root.add(accessories);
  if(body.asset)loadParts(body,surface,(owner,mesh)=>accessories.add(mesh));
  const sourceName=body.nativeCabin?'VoltLaneSeats-'+body.asset:'Seat_Leather_white_Seat_Leather_white0_0';
  const original=root.getObjectByName(sourceName);
  assert.ok(original,name+' has no upholstery');
  if(body.nativeCabin)assert.equal(original.material,surface.upholstery);
  const before=original.geometry.index.count;
  for(const rightHand of [false,true]){
   const data={rightHand,seats:'#dad6d3',heatLevels:[3,2,1,0,2]};
   const camera=cabin.prepare(body,data,390,300);
   assert.ok(camera.isOrthographicCamera);
   assert.equal(scene.children.length,1);
   const inner=scene.children[0], seats=inner.children.slice(1);
   assert.equal(seats.length,5);
   assert.equal(seats.reduce((n,seat)=>n+seat.geometry.index.count,0),before,name+' must reuse all seat faces');
   assert.ok(seats.every(s=>s.geometry.userData.source===sourceName));
   assert.ok(seats.every(s=>s.material.color.getHexString()==='dad6d3'));
   const firstMap=inner.children[0].material.map;
   for(const seat of seats){
    const geometry=seat.geometry;
    geometry.computeBoundingBox();
    assert.ok(geometry.boundingBox.min.y>0);
    const outer=seat.position.x+geometry.boundingBox.max.x;
    const half=seat.position.z>0?plan.back:plan.waist;
    assert.ok(outer<half,name+' extends beyond roof');
    for(const field of ['position','normal','heat','color']){
     assert.ok(geometry.attributes[field].array.every(Number.isFinite));
    }
   }
   for(const [w,h] of screens)for(const zoom of [true,false]){
    const next=cabin.prepare(body,{...data,cabinZoom:zoom},w,h);
    assert.equal(next,camera);
    assert.equal(inner,scene.children[0]);
    scene.updateMatrixWorld(true);
    const unit=zoom?Math.min(h*1.82,w*1.62):Math.min(h,w*1.24);
    const depth=name==='truck'?.82:1;
    const offset=zoom?-.012*depth:name==='truck'?-.062:0;
    for(const [i,s] of seats.entries()){
      const p=s.getWorldPosition(new T.Vector3()).project(next);
      assert.ok(Math.max(Math.abs(p.x),Math.abs(p.y),Math.abs(p.z))<1);
      // Independent constants from the Swift and Compose controls.
      close((1+p.x)*w/2,w/2+unit*[-.067,.067,-.061,0,.061][i]);
      close((1-p.y)*h/2,h/2+unit*(offset+depth*(i<2?-.005:.143)));
      const shader={uniforms:{},vertexShader:'',fragmentShader:''};
      s.material.onBeforeCompile(shader);
      close(shader.uniforms.cabinHeat.value,data.heatLevels[i]*.6);
      checks++;
    }
   }
   assert.equal(inner.children[0].material.map,firstMap,'climate changes reuse trim');
   const first=seats[0].material.color.clone();
   cabin.prepare(body,{...data,seats:'#161412',effects:false},390,300);
   assert.equal(inner,scene.children[0]);
   assert.ok(first.r>seats[0].material.color.r);
   assert.notEqual(inner.children[0].material.map,firstMap,'recolour the door cards and dashboard');
   assert.equal(seats[0].material.color.getHexString(),'161412');
   assert.equal(original.geometry.index.count,before);
   const shader={uniforms:{},vertexShader:'',fragmentShader:''};
   seats[0].material.onBeforeCompile(shader);
   close(shader.uniforms.cabinHeat.value,0);
   cabin.hide();assert.equal(inner.visible,false);
  }
  accessories.removeFromParent();
 }
}
assert.equal(models,22);
cabin.dispose();
assert.equal(scene.children.length,0);
console.log('Climate ·',models,'configurations,',checks,'seat position and heat checks, full size and zoom');
