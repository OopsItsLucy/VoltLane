// CPU-only regression checks for the exact shipped meshes. No vehicle access.
import assert from 'node:assert/strict';
import * as T from 'three';

// Rasterise the fixed body independently for the left and right sides.
// Store the outside surface in millimetres. Reject samples outside the
// projection instead of accidentally reading the next column or side.
export function mirrorClearance(name){
 const loY=740,loZ=-1240,height=860,depth=1100;
 const columns=[new Float32Array(height*depth),new Float32Array(height*depth)];
 const mm=(m,p,i)=>{
   const v=new T.Vector3().fromBufferAttribute(p,i);
   if(m)v.applyMatrix4(m);
   return v.multiplyScalar(1000);
 };
 function capture(mesh,matrix){
   const geo=mesh.geometry,p=geo.attributes.position;
   const ids=geo.index?.array||Uint32Array.from({length:p.count},(_,i)=>i);
   const v=Array.from({length:p.count},(_,i)=>mm(matrix,p,i));
   for(let i=0;i<ids.length;i+=3){
     const a=v[ids[i]],b=v[ids[i+1]],c=v[ids[i+2]];
     if(Math.max(Math.abs(a.x),Math.abs(b.x),Math.abs(c.x))<600)continue;
     const minY=Math.max(loY,Math.ceil(Math.min(a.y,b.y,c.y)));
     const maxY=Math.min(loY+height-1,Math.floor(Math.max(a.y,b.y,c.y)));
     const minZ=Math.max(loZ,Math.ceil(Math.min(a.z,b.z,c.z)));
     const maxZ=Math.min(loZ+depth-1,Math.floor(Math.max(a.z,b.z,c.z)));
     const det=(b.y-a.y)*(c.z-a.z)-(b.z-a.z)*(c.y-a.y);
     if(minY>maxY||minZ>maxZ||Math.abs(det)<1e-10)continue;
     for(let z=minZ;z<=maxZ;z++)for(let y=minY;y<=maxY;y++){
       const u=((y-a.y)*(c.z-a.z)-(z-a.z)*(c.y-a.y))/det;
       const t=((b.y-a.y)*(z-a.z)-(b.z-a.z)*(y-a.y))/det;
       if(u<0||t<0||u+t>1)continue;
       const x=a.x+u*(b.x-a.x)+t*(c.x-a.x);
       const samples=columns[+(x>0)],j=y-loY+height*(z-loZ);
       samples[j]=Math.max(samples[j],Math.abs(x));
     }
   }
 }
 function verify(base,side,pose){
   const label=name+' '+side;
   const moving=base.getObjectByName('VoltLaneMirror'+side);
   const flange=moving.getObjectByName('MirrorFlange');
   const arm=base.getObjectByName('MirrorArmEnd');
   assert(arm&&flange&&base.getObjectByName('MirrorBearing')&&base.getObjectByName('MirrorGasket'),label+' joint');
   pose(0);base.updateMatrixWorld(true);
   const axis=moving.position;
   const ray=new T.Raycaster(axis.clone().add(new T.Vector3(0,.1,0)),new T.Vector3(0,-1,0));
   const fixed=ray.intersectObject(arm)[0];
   assert(fixed&&fixed.distance>.099&&fixed.distance<.113,label+' arm supports bearing');
   for(const x of [-.014,0,.014])for(const z of [-.014,0,.014]){
     ray.set(axis.clone().add(new T.Vector3(x,-.07,z)),new T.Vector3(0,1,0));
     const under=ray.intersectObject(moving,true).find(hit=>hit.object!==flange);
     assert(under&&under.distance>.068&&under.distance<.081,label+' flange seated on casing');
   }
   const trim=base.getObjectByName('MirrorDoorTrim');
   if(['originalY','classicS','refreshS'].includes(name)){
     assert(trim&&trim.parent===base,label+' complete fixed foot attached to door');
     const box=new T.Box3().setFromObject(trim,true);
     assert(box.max.x*box.min.x>0&&box.min.y>.92&&box.max.y<1.08,label+' only own door trim moves');
     capture(trim);
   }
   const samples=columns[+(side==='R')];
   let min=Infinity,checked=0;
   for(let step=0;step<=20;step++){
     pose(step/20);base.updateMatrixWorld(true);
     moving.traverse(mesh=>{
       if(!mesh.isMesh)return;
       const p=mesh.geometry.attributes.position;
       for(let i=0;i<p.count;i++){
         const v=mm(mesh.matrixWorld,p,i);
         const y=Math.round(v.y)-loY,z=Math.round(v.z)-loZ;
         if(!(y>=0&&y<height&&z>=0&&z<depth))assert.fail(label+' outside clearance map');
         const panel=samples[y+height*z];
         if(panel<550)continue;
         min=Math.min(min,Math.abs(v.x)-panel);checked++;
       }
     });
   }
   pose(0);base.updateMatrixWorld(true);
   assert(checked>100&&min>3,label+' door clearance '+min+' mm');
   return moving;
 }
 return {capture,verify};
}
