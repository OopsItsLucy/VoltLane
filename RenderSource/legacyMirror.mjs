import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
import {unpack} from './shell.js';
import {mirrors} from './mirrors.js';

// Derive one reusable curved shell from the credited SP asset at build
// time. The early S has a different arm and bearing. Keep its original
// attachment and fit the shell relative to that pivot. No second car is
// fetched or decoded when viewing the early S.
export async function legacyMirror([,batches]){
 await MeshoptDecoder.ready;
 const rig=mirrors({asset:'SP'});
 for(const key of ['shell:b','doorFR:p','doorFR:c']){
   const geometry=unpack(batches[key]);
   rig.split({name:'VLModel-'+key,geometry});
 }
 const kit=[];
 rig.attachTo((door,base)=>{
   if(door!=='doorFR')return;
   const pivot=base.getObjectByName('VoltLaneMirrorR'),axis=pivot.position;
   pivot.traverse(part=>{
     if(!part.isMesh||part.name==='MirrorFlange')return;
     const {index,attributes:{position:p,normal:n}}=part.geometry;
     const vertices=[];
     for(let i=0;i<p.count;i++){
       const point=[p.getX(i)-axis.x,p.getY(i)-axis.y,p.getZ(i)-axis.z];
       vertices.push(...point.map(v=>Math.round(v*10000)||0),
          ...[n.getX(i),n.getY(i),n.getZ(i)].map(v=>Math.round(v*8191)||0));
     }
     const kind=part.name.endsWith(':p')?'paint':part.name.endsWith(':c')?'glass':'trim';
     kit.push([kind,vertices,Array.from(index.array)]);
   });
 });
 if(new Set(kit.map(p=>p[0])).size!==3)throw Error('Missing Model S shell material');
 return kit;
}
