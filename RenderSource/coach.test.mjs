// Load the exact local resources bundled for both operating systems. These
// tests have neither a vehicle nor a renderer nor any network connection.
import assert from 'node:assert/strict';
import {readFileSync as read} from 'node:fs';
import {runInNewContext} from 'node:vm';
import * as T from 'three';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
import {loadShell,readyShell,loadParts} from './shell.js';
import {profile,seriesNames} from './coach.js';
import {sleigh} from './winter.js';
await MeshoptDecoder.ready;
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
    assert.deepEqual(JSON.parse(JSON.stringify(js[key])),JSON.parse(read(new URL('Shapes/'+matched[1]+'.vlm',import.meta.url),'utf8')));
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
delete globalThis.document;
for(const series of ['classic3','originalY','juniper','highland','refreshS','classicX','truck']){
 const tour=sleigh({series,edition:'base',paint:'#322261',seats:'#efcd99',spoiler:true});
 const group=new T.Group();group.add(tour.root);
 tour.step(.016,true,0);tour.celebrate();tour.step(.03,false,9);tour.step(.03,false,-2);
 const box=new T.Box3().setFromObject(tour.root);
 assert.ok(box.min.x<0 && box.max.z>1.8 && Number.isFinite(box.max.y),'winter geometry');
 tour.dispose();assert.equal(group.children.length,0);
}
console.log('Studio ·',seriesNames.length,'profiles,',total,'triangles in',keys.size,'additional vehicle bodies and winter scene passed.');
