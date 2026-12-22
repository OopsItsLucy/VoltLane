import {isolateSeats} from './seatSurfaces.js';
import {splitGate} from './truckLights.js';
import * as T from 'three';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
// Material and part codes are from our offline mesh preparation. Only
// these bundled resources are loaded. No address is derived from a VIN.
const family = new Map([
 ['highland','HL'],['originalY','Y'],['juniper','J'],['standardY','J'],['longY','J'],
 ['noseS','SA'],['classicS','SP'],['refreshS','SP'],['classicX','XF'],['refreshX','X2'],['truck','CT']
]);
export const assetId=name=>family.get(name);
const bodies=new Map(),pending=new Map();
export function loadShell(series){
 const id=assetId(series);
 if(!id||bodies.has(id))return;
 if(pending.has(id))return pending.get(id);
 const job=new Promise((resolve,reject)=>{
  const el=document.createElement('script');
  el.src='Body-'+id+'.js';
  const cleanup=()=>{el.remove();pending.delete(id)};
  el.onload=()=>{
   const value=globalThis['VLModel'+id];
   delete globalThis['VLModel'+id];cleanup();
   if(!value?.[0]||!value?.[1]){reject(Error('body'));return}
   if(bodies.size>1)bodies.delete(bodies.keys().next().value);
   bodies.set(id,value);resolve();
  };
  el.onerror=()=>{cleanup();reject(Error('body'))};
  document.head.appendChild(el);
 });
 pending.set(id,job);
 return job;
}
export function readyShell(series){
 const id=assetId(series);return !id||bodies.has(id);
}
function decode(s){
 if(typeof Uint8Array.fromBase64==='function')return Uint8Array.fromBase64(s);
 const str=atob(s),arr=new Uint8Array(str.length);
 for(let i=0;i<str.length;i++)arr[i]=str.charCodeAt(i);
 return arr;
}
export function unpack([n,t,vs,fs,ambient]){
 const indices=new Uint32Array(t),buf=new Uint16Array(n*6);
 MeshoptDecoder.decodeVertexBuffer(new Uint8Array(buf.buffer),n,12,decode(vs));
 MeshoptDecoder.decodeIndexBuffer(new Uint8Array(indices.buffer),t,4,decode(fs));
 const p=new Float32Array(3*n),a=new Float32Array(3*n);
 for(let i=0;i<n;i++)for(let k=0;k<3;k++){
   p[3*i+k]=(buf[6*i+k]-32768)*.0001;
   a[3*i+k]=(buf[6*i+k+3]-32768)/8191;
 }
 const g=new T.BufferGeometry();
 g.setIndex(new T.BufferAttribute(indices,1));
 if(ambient){
   const buffer=decode(ambient);
   if(buffer.byteLength!==n)throw Error('shade');
   g.setAttribute('contactShade',new T.BufferAttribute(buffer,1,true));
 }
 g.setAttribute('position',new T.BufferAttribute(p,3));
 g.setAttribute('normal',new T.BufferAttribute(a,3));
 return g;
}
// Short-range ambient occlusion was ray-traced on each shell offline.
// Zero means full light, also for the original model and the built-in trim.
export function finishContact(m) {
 if(m.userData.vlContact)return m;
 m.userData.vlContact=true;
 m.defaultAttributeValues={...(m.defaultAttributeValues||{}),contactShade:[0]};
 // Shared lamps may already carry the charge-port cutout when a later
 // body is the first to supply baked shading. Preserve both shader hooks.
 const prior=m.onBeforeCompile,key=m.customProgramCacheKey();
 m.customProgramCacheKey=()=>key+'-vl-ao';
 m.onBeforeCompile=function(shader,renderer){
   prior.call(this,shader,renderer);
   shader.vertexShader='attribute float contactShade; varying float vlAO;\n'+shader.vertexShader
      .replace('#include <begin_vertex>', '#include <begin_vertex>\n vlAO = contactShade;');
   shader.fragmentShader='varying float vlAO;\n'+shader.fragmentShader
      .replace('#include <opaque_fragment>', 'outgoingLight *= 1.0 - vlAO;\n#include <opaque_fragment>');
 };
 m.needsUpdate=true;
 return m;
}
export function loadParts(shape,surface,attach){
 const [wheels,batches,legacyKit]=bodies.get(assetId(shape.id));
 const mat=(color,metalness=.1,roughness=.38,other)=>new T.MeshStandardMaterial({color,metalness,roughness,side:T.DoubleSide,...other});
 const materials={
   p:surface.paint,G:surface.roof,g:surface.glass,L:surface.leather,
   K:mat(0x161920,.21,.38),k:mat(0x0b1018,.11,.44),b:mat(0x0b1019,.3,.2),
   d:mat(0x394252,.68,.26),c:mat(0xb9c4cf,.91,.19),l:mat(0x9aa2ab,.72,.24),
   t:mat(0x293848,.43,.14,{transparent:true,opacity:.38,depthWrite:false}),
   j:mat(0x0e1019,.28,.112,{transparent:true,opacity:.38,depthWrite:false}),
   R:mat(0x53121a,.21,.18,{transparent:true,opacity:.56,depthWrite:false}),
   r:surface.brake,w:surface.led,o:shape.id==='noseS'?mat(0x0b121d,.25,.19):surface.paint
 };
 for(const [key,record] of Object.entries(batches)){
   const [owner,m]=key.split(':');
   let geometry=unpack(record);
   let finish=materials[m]||materials.k;
   // Upholstery can share a batch with a steering wheel, instrument panel,
   // centre console or metallic trim. Recolour the actual seat faces only.
   const seats=owner==='shell'?isolateSeats(shape,key,geometry):null;
   if(seats){
     const fabric=surface.upholstery||surface.leather;
     if(seats.attributes.contactShade && fabric!==surface.leather)finishContact(fabric);
     const cushions=new T.Mesh(seats,fabric);
     cushions.name='VoltLaneSeats-'+shape.asset;
     attach(owner,cushions);
   }
   if(m==='L'&&owner==='shell'&&shape.nativeCabin)finish=materials.K;
   if(shape.X&&m==='c')finish=surface.chrome;
   if(shape.S&&m==='c'&&owner!=='trunk')finish=surface.chrome;
   if(shape.fresh&&shape.id==='standardY'&&owner==='shell'&&['t','w'].includes(m)){
     // Standard has split headlights and no central running light.
     const a=geometry.attributes.position;
     for(let i=0;i<a.count;i++){
        const x=Math.abs(a.getX(i)), y=a.getY(i),z=a.getZ(i);
        if(z< -2.175&&x<.49&&y>.69)a.setZ(i,z+.155);
     }
   }
   if(shape.asset==='X2'&&owner.startsWith('doorF')&&m==='b'){
     const a=geometry.attributes.position;
     for(let i=0;i<a.count;i++){
       const x=Math.abs(a.getX(i)),y=a.getY(i),z=a.getZ(i);
       if(x>.91&&y>1.054&&y<1.11&&z<-.89&&z> -1.02){
          const t=T.MathUtils.smoothstep(x,.910,.953);
          a.setZ(i,T.MathUtils.lerp(z,-.89+(z+.89)*.2,t));
       }
     }
   }
   if(shape.id==='highland'&&m==='c'&&owner==='shell')finish=materials.d;
   if(shape.truck&&(m==='g'||m==='G'))finish=materials.b;
   if(shape.asset==='SA'&&['l','p','c'].includes(m)&&owner.startsWith('doorF')){
     // Remove the duplicate metal casting. Retain the original stem
     // as the anchor for the curved early-S housing fitted in mirrors.js.
     if(m==='l'){geometry.dispose();continue}
     const points=geometry.attributes.position;
     for(let i=0;i<points.count;i++){
       const x=points.getX(i),z=points.getZ(i);
       if(Math.abs(x)>.84 && z<-.405 && points.getY(i)>.977){
         const weight=T.MathUtils.smoothstep(Math.abs(x),.84,.969);
         points.setX(i,Math.sign(x)*(.84+(Math.abs(x)-.84)*.696));
         points.setZ(i,T.MathUtils.lerp(z,-.584+(z+.584)*.706,weight));
       }
     }
   }
   // The Highland lamp backing was welded to the boot in the source
   // asset. The port and the matching outer lamp stay on the quarter panels.
   const fixedSides=shape.asset==='HL'&&key==='trunk:k';
   if((shape.truck&&owner==='trunk')||fixedSides){
     const [gate,corners]=fixedSides?splitGate(geometry,.700,.700):splitGate(geometry);
     geometry=gate;
     const rim=new T.Mesh(corners,finish);
     rim.name='VLModel-corners:'+m;attach('shell',rim);
   }
   if(shape.truck&&key==='shell:r'){
     // In this batch the front indicators share a material with the
     // rear reflectors. They must not glow red with the tail lights.
     const front=[],rear=[],z=geometry.attributes.position;
     const index=geometry.index.array;
     for(let i=0;i<index.length;i+=3){
       (z.getZ(index[i])<0?front:rear).push(index[i],index[i+1],index[i+2]);
     }
     const amber=geometry.clone();amber.setIndex(front);
     geometry.setIndex(rear);
     const bezel=new T.Mesh(amber,materials.b);
     bezel.name='VLModel-front-bezel';attach('shell',bezel);
   }
   if(geometry.attributes.contactShade && finish!==surface.leather)finishContact(finish);
   const item=new T.Mesh(geometry,finish);
   item.name='VLModel-'+key;
   if(legacyKit&&owner.startsWith('doorF')&&m==='p')item.userData.mirrorKit=legacyKit;
   if(item.material.transparent)item.renderOrder=3;
   attach(owner,item);
 }
 return wheels;
}
