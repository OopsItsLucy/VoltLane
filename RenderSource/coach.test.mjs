// Load the exact local resources bundled for both operating systems. These
// tests have neither a vehicle nor a renderer nor any network connection.
import assert from 'node:assert/strict';
import {readFileSync as read} from 'node:fs';
import {runInNewContext} from 'node:vm';
import * as T from 'three';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
import {loadShell,readyShell,loadParts} from './shell.js';
import {profile,seriesNames} from './coach.js';
import {model} from './lens-fixture.mjs';
import {checkPorts} from './portCheck.mjs';
import {legacyMirror} from './legacyMirror.mjs';
import {mirrorClearance} from './mirrorClearance.mjs';
import {mirrors,mirrorTarget,neutralMirrors} from './mirrors.js';
import {signalMaterials,attachSignals,illuminate,shieldSignals} from './signals.js';
import {fitFascia} from './fascia.js';
import {sleigh} from './winter.js';
await MeshoptDecoder.ready;
const earlyMirror=await legacyMirror(JSON.parse(read(new URL('Shapes/SP.vlm',import.meta.url),'utf8')));
const keys=new Set();
let total=0;
globalThis.document={
 createElement:name=>{assert.equal(name,'script');return {remove(){}}},
 head:{appendChild(el){
    const matched=/^Body-([A-Z0-9]+)\.js$/.exec(el.src);
    assert.ok(matched,'local resources only');
    const data=read(new URL('../VoltLane/Renderer/'+el.src,import.meta.url),'utf8');
    const js={};
    runInNewContext(data,js);
    const key='VLModel'+matched[1];
    const asset=JSON.parse(read(new URL('Shapes/'+matched[1]+'.vlm',import.meta.url),'utf8'));
    if(matched[1]==='SA')asset.push(earlyMirror);
    assert.deepEqual(JSON.parse(JSON.stringify(js[key])),asset);
    globalThis[key]=js[key];
    queueMicrotask(el.onload);
 }}
};
assert.equal(seriesNames.length,12);
assert.equal(profile('../../').id,'classic3');
assert.equal(loadShell('file:///etc/none'),undefined);
const surface=Object.fromEntries(['paint','chrome','leather','led','brake','roof','glass','upholstery'].map(m=>[m,new T.MeshStandardMaterial()]));
for(const name of seriesNames) {
 const shape=profile(name);
 assert.ok(shape.registration.z>2 && shape.registration.z<3 && shape.port.x<-.6 && shape.field>=1,name);
 if(!shape.asset)continue;
 if(keys.has(shape.asset))continue;
 keys.add(shape.asset);
 const request=loadShell(name);
 assert.equal(loadShell(name),request,'one load per shape');
 await request;
 assert.ok(readyShell(name),name);
 const panels=new Set();
 const wheels=loadParts(shape,surface,(owner,mesh)=>{
    panels.add(owner);
    const geo=mesh.geometry;
    if(shape.truck&&(owner==='trunk'||mesh.name.startsWith('VLModel-corners:'))){
       const a=geo.attributes.position;
       for(let i=0;i<a.count;i++){
          const x=Math.abs(a.getX(i));
          assert(owner==='trunk'?x<.791:x>.792,'fixed corner must remain on the body');
       }
    }
    const pos=geo.attributes.position;
    assert.equal(pos.count,geo.attributes.normal.count);
    // Transparent materials use the shared zero-shade attribute.
    if(geo.attributes.contactShade)assert.equal(pos.count,geo.attributes.contactShade.count);
    assert.equal(geo.index.count%3,0);
    for(const n of geo.index.array)if(n>=pos.count)assert.fail('mesh index out of bounds');
    geo.computeBoundingBox();
    assert.ok(geo.boundingBox.min.y>=-.2 && geo.boundingBox.max.y<2.6,name+' body envelope');
    assert.ok(geo.boundingBox.min.z>-3 && geo.boundingBox.max.z<3,name+' body length');
    assert.ok(geo.boundingBox.min.x>-1.6 && geo.boundingBox.max.x<1.6,name+' width');
    total+=geo.index.count/3;
    geo.dispose();
 });
 for(const key of ['shell','trunk','frunk','doorFL','doorFR','doorRL','doorRR'])assert.ok(panels.has(key),name+' missing '+key);
 if(shape.X)assert.ok(panels.has('wingL')&&panels.has('wingR'));
 assert.equal(wheels.length,2);
 for(const [,centre,,outer,radius] of wheels) {
   assert.ok(outer>.79 && outer<1.2 && radius>.265 && radius<.53,name+' wheel dimensions');
   assert.ok(Math.abs(centre-radius)<.042,name+' wheel height');
 }
}
assert.equal(keys.size,8);
await checkPorts(model,surface);
signalMaterials(surface);
assert.equal(mirrorTarget({locked:true},0),1);
assert.equal(mirrorTarget({locked:false},1),0);
assert.equal(mirrorTarget({locked:null},1),1);
assert.equal(mirrorTarget({locked:true,inGear:true},1),0);
assert.equal(mirrorTarget({locked:true,metres:-1},1),0);
for(const name of seriesNames){
 await loadShell(name);
 const c=profile(name),rig=mirrors(c),group=new T.Group();
 const test=mirrorClearance(name);
 function split(part,matrix){rig.split(part,matrix);test.capture(part,matrix)}
 if(c.asset)loadParts(c,surface,(_,part)=>split(part));
 else model.traverse(o=>{if(o.isMesh)split(o,o.matrixWorld)});
 const bounds=(n)=>new T.Box3().setFromObject(n,true);
 rig.attachTo((owner,part)=>{
   const sign=owner==='doorFR'?1:-1;
   assert.equal(owner,sign>0?'doorFR':'doorFL');
   group.add(part);rig.pose(0);
   const moving=test.verify(part,owner.at(-1),rig.pose);
   if(name==='noseS')assert(moving.getObjectByName('Mirror-S-glass')&&moving.getObjectByName('Mirror-S-paint'));
   const open=bounds(moving),span=open.getSize(new T.Vector3());
   assert(span.x>.11&&span.x<.42&&span.y>.065&&span.y<.29&&span.z<.49,name+' mirror bounds '+span.toArray());
   assert(open.getCenter(new T.Vector3()).x*sign>.76);
   for(const step of [.1,.45,.78,1]){
     rig.pose(step);
     const box=bounds(moving);
     assert(box.min.y>.72&&box.max.y<(c.truck?1.54:1.46)&&box.max.z<-.15,name+' swivel range');
   }
   const shut=bounds(moving);
   const extent=b=>sign>0?b.max.x:-b.min.x;
   assert(extent(shut)<extent(open)-.019,name+' folds inward '+extent(shut)+' '+extent(open));
   const widget=moving.clone(true);
   neutralMirrors(widget);assert(bounds(widget).equals(open),name+' neutral widget');
   rig.pose(0);assert(bounds(moving).equals(open),name+' reversible mirror');
 });
 const lamps=[],buckets=[];
 attachSignals(c,surface,(owner,part)=>
   (part.name==='VoltLaneFrontHousing'?buckets:lamps).push({owner,part}));
 assert.equal(buckets.length,c.X?2:0);
 assert(buckets.every(b=>b.owner==='shell'));
 assert.equal(lamps.length,c.fresh||name==='highland'?3:2);
 for(const opened of [false,true]){
   illuminate(surface,true,opened);
   const lit=lamps.filter(l=>l.part.children[0].material.visible);
   assert.equal(lit.length,2,name+' front and rear');
   for(const [i,lamp] of lit.entries()){
     const ends=lamp.part.children.filter(o=>o.material.visible && !o.material.transparent);
     assert.equal(ends.length,2);
     const [left,right]=ends.map(bounds);
     // The early S shell's separate headlamp covers differ by 2 mm.
     const edgeTolerance=name==='noseS'&&i===0?.0025:.001;
     const inset=name==='highland'&&opened&&i===1?.32:.39;
     assert(left.max.x < -inset&&right.min.x>inset&&Math.abs(left.min.x+right.max.x)<edgeTolerance,name+' indicator edges');
     if(i===0){
        assert(right.max.z<-1.65);
        assert.equal(lamp.owner,'shell');
        if(c.X)assert(right.max.y<.53,'X turn belongs in bumper');
        if(c.truck)assert(right.max.y<.7,'truck turn belongs below the light bar');
     }
     else{
        assert(right.min.z>1.8);
        if(c.truck){
          assert.equal(lamp.owner,'shell');
          assert(right.min.x>.793&&right.max.x<.909&&right.max.y<1.388);
        }
        if(c.id==='classic3'||c.asset==='Y'){
          assert(right.max.x<(c.id==='classic3'?.75:.68),'clear of the charge flap');
          assert(right.getSize(new T.Vector3()).y<.014,'within the narrow indicator insert');
        }
        if(c.id==='highland'){
          assert.equal(lamp.owner,opened?'shell':'trunk');
          assert(opened?right.min.y>.36&&right.max.y<.42:right.min.y>.83&&right.max.y<.86);
        }
        if(c.fresh){
          assert.equal(lamp.owner,opened?'shell':'trunk');
          assert(right.max.x<(opened?.62:.7)&&right.min.x>(opened?.39:.46));
          assert(right.max.y<(opened?.60:1.02));
          assert(right.min.y>(opened?.535:1.005));
          assert(right.getSize(new T.Vector3()).x>.215,name+' rear signal strip');
        }
     }
   }
   for(const [x,z] of [[0,1],[0,-1],[1,0],[-1,0],[.18,1],[-.18,-1]]){
     shieldSignals(surface,{position:new T.Vector3(x,.3,z)},new T.Vector3());
     const active=surface.emitters.filter(e=>e.core.visible&&e.core.material.visible);
     assert.equal(active.length,2,'two visible lenses for cardinal view');
     assert(active.every(e=>e.glow.visible&&e.glow.material.visible));
     if(z)assert(active.every(e=>!!e.end===(z>0)),'no light through back window');
     else assert(active.every(e=>e.side===x),'no far lamp through side windows');
   }
   illuminate(surface,false,opened);
   assert(lamps.every(l=>l.part.children.every(o=>!o.material.visible)));
 }
 for(const edition of ['base','performance','plaid','beast']){
   const fitted=[];
   fitFascia(profile(name,edition),(owner,part)=>fitted.push(part));
   assert.equal(fitted.length,edition==='performance'&&['highland','juniper'].includes(name)?1:0);
   if(fitted.length){
     const box=bounds(fitted[0]);
     assert(box.max.x>.8&&box.min.x<-.8&&box.max.y<.55&&box.max.z<-1.88);
   }
 }
}
delete globalThis.document;
console.log('Studio · 24 mirror joints, 21 positions per side, private widget pose, paired turn lamps and trim-specific intakes passed.');
for(const series of ['classic3','originalY','juniper','highland','refreshS','classicX','truck']){
 const tour=sleigh({series,edition:'base',paint:'#322261',seats:'#efcd99',spoiler:true});
 const group=new T.Group();group.add(tour.root);
 tour.step(.016,true,0);tour.celebrate();tour.step(.03,false,9);tour.step(.03,false,-2);
 const box=new T.Box3().setFromObject(tour.root);
 assert.ok(box.min.x<0 && box.max.z>1.8 && Number.isFinite(box.max.y),'winter geometry');
 tour.dispose();assert.equal(group.children.length,0);
}
console.log('Studio ·',seriesNames.length,'profiles,',total,'triangles in',keys.size,'additional vehicle bodies and winter scene passed.');
