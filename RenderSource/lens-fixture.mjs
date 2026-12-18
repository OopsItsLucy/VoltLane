// CPU-only metrology on the exact shipped asset. No canvas or network needed.
// node lens-fixture.mjs --sample regenerates the signed-distance table in mm.
import fs from 'node:fs';
import * as T from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
const source=fs.readFileSync(new URL('tesla-model-3-2018.glb',import.meta.url));
const oldLength=source.readUInt32LE(12);
const json=JSON.parse(source.subarray(20,20+oldLength).toString());
delete json.images; delete json.textures;delete json.samplers;
json.materials=json.materials.map(({name})=>({name,doubleSided:true}));
let header=JSON.stringify(json);
while(Buffer.byteLength(header)%4)header+=' ';
const bin=Buffer.concat([source.subarray(0,20),Buffer.from(header),source.subarray(20+oldLength)]);
bin.writeUInt32LE(bin.length,8);bin.writeUInt32LE(Buffer.byteLength(header),12);
export const {scene:model}=await new GLTFLoader().setMeshoptDecoder(MeshoptDecoder).parseAsync(bin.buffer.slice(bin.byteOffset,bin.byteOffset+bin.length),'');
const bounds=new T.Box3().setFromObject(model,true),scale=4.694/(bounds.max.z-bounds.min.z);
model.scale.multiplyScalar(scale);
const center=bounds.getCenter(new T.Vector3());center.y=bounds.min.y;
model.position.copy(center).multiplyScalar(-scale);model.updateMatrixWorld(true);
const V=(...a)=>new T.Vector3(...a);
const n=V(-.8976,.3937,.1982).normalize(),u=V(n.z,0,-n.x).normalize(),v=V().crossVectors(n,u).normalize(),origin=V(-.8117,.8733,1.93);
const target=[model.getObjectByName('tembus_belakang_tembus_red0_0'),model.getObjectByName('body_primary_0')].filter(Boolean);
export function distanceAt(x,y){
 const start=origin.clone().addScaledVector(u,x).addScaledVector(v,y).addScaledVector(n,.10);
 const tester=new T.Raycaster(start,n.clone().negate(),.05,.15);
 const hit=tester.intersectObjects(target,false)[0]??tester.intersectObject(model,true)[0];
 if(!hit)throw Error('Missing lamp surface '+x+' '+y);
 return .1-hit.distance;
}
if(process.argv.includes('--sample')){
 const grid=Array.from({length:24},(_,j)=>Array.from({length:38},(_,i)=>Math.round(distanceAt((i-22)*.006,(j-12)*.006)*10000)));
 fs.writeFileSync(new URL('lens-data.js',import.meta.url),'// Surface normal offset in tenths of a millimetre. Rebuild with lens-fixture.mjs --sample.\nexport const lensDepth = [\n'+grid.map(l=>'  '+JSON.stringify(l)).join(',\n')+'\n];\n');
}
