// Interior materials in the supplied, indexed body meshes. Each range is a
// half-open interval of welded components measured in the original buffer.
// A changed vertex count must be inspected before applying a paint mask.
// The Model 3 and early S use the separate leather mesh in the base GLB.
import * as T from 'three';
import {anchors as A} from './cabinLayout.js';

const panels={
 Y:['k',14841,false,[9421,9548,9717,10044,10279,10830,11247,11551,11682,12576,12713,13257,13538,14627]],
 SP:['K',16141,false,[5890,6634,7277,7748,9772,10111,12448,12714]],
 HL:['L',8607,true,[0,1260,7052,7240,8494,8509]],
 J:['L',11466,true,[527,1081]],
 XF:['d',19625,false,[0,12899,17887,18091,18721,18845]],
 X2:['K',12589,false,[1614,2228,2836,3189,3330,4201,5072,6581,7277,8085,8382,9761,10560,10562,10735,10771,11407,11409,11420,11434,12304,12328,12369,12371,12583,12589]],
 CT:['L',9508,true,[0,637,4259,4537,5972,6456,8912,9010]],
};
export function isolateSeats(body,key,geometry) {
 const panel=panels[body.asset];
 if(!panel||key!=='shell:'+panel[0])return null;
 const [,count,invert,bounds]=panel;
 if(geometry.attributes.position.count!==count)return null;
 const mask=new Uint8Array(count);
 for(let i=0;i<bounds.length;i+=2)mask.fill(1,bounds[i],bounds[i+1]);
 const fabric=[],other=[],indices=geometry.index.array;
 for(let j=0;j<indices.length;j+=3){
   const a=indices[j],b=indices[j+1],c=indices[j+2];
   if(mask[a]!==mask[b]||mask[a]!==mask[c])return null;
   const dest=!!mask[a]!==invert?fabric:other;
   dest.push(a,b,c);
 }
 if(!fabric.length||!other.length)return null;
 const seat=geometry.clone();
 seat.setIndex(fabric);geometry.setIndex(other);
 return seat;
}

// Project the same upholstery triangles the user sees through the windows
// into the roof opening. The centre of each control remains in the native
// touch coordinate system. Never stretch the rear bench in three pieces.
const rowBreak={HL:.46,Y:.42,J:.42,SP:.45,XF:.51,X2:.005,CT:-.12};
export function seatCutaway(model,body,plan) {
 const name=body.nativeCabin?'VoltLaneSeats-'+body.asset:'Seat_Leather_white_Seat_Leather_white0_0';
 const source=model?.getObjectByName(name);
 if(!source?.geometry?.index)return null;
 source.updateWorldMatrix(true,false);
 const {index,attributes}=source.geometry;
 const {position,normal,contactShade}=attributes;
 const split=(rowBreak[body.asset]??.30)*body.stretch;
 const normalMatrix=new T.Matrix3().getNormalMatrix(source.matrixWorld);
 const pts=new Float32Array(position.count*3),v=new T.Vector3(),n=new T.Vector3();
 const boxes=[new T.Box3(),new T.Box3(),new T.Box3()];
 const lists=[[],[],[],[],[]];
 const ix=index.array;
 const frontHalf=Math.min(body.sport?45:44,plan.waist-A.frontX-4);
 const rearHalf=plan.back-3;
 const center=body.truck?.30:.255;
 for(let i=0;i<position.count;i++)v.fromBufferAttribute(position,i).applyMatrix4(source.matrixWorld).toArray(pts,3*i);
 for(let j=0;j<ix.length;j+=3){
   const a=ix[j],b=ix[j+1],c=ix[j+2];
   const x=(pts[a*3]+pts[b*3]+pts[c*3])/3;
   const rear=pts[a*3+2]+pts[b*3+2]+pts[c*3+2]>3*split;
   const slot=rear?(x< -center?2:x>center?4:3):x<0?0:1;
   lists[slot].push(a,b,c);
   const bounds=boxes[Math.min(2,slot)];
   for(let k=j;k<j+3;k++)bounds.expandByPoint(v.fromArray(pts,ix[k]*3));
 }
 if(lists.some(f=>!f.length)||boxes.some(b=>b.isEmpty()))return null;
 return lists.map((faces,slot)=>{
   const rear=slot>=2;
   const bounds=boxes[Math.min(2,slot)],size=bounds.getSize(new T.Vector3());
   const mid=bounds.getCenter(new T.Vector3());
   const pos=[],norm=[],colors=[],heat=[],indices=[];
   const remap=new Map();
   const half=rear?rearHalf:frontHalf;
   const height=rear?114:130;
   for(const i of faces){
     let target=remap.get(i);
     if(target===undefined){
       target=pos.length/3;remap.set(i,target);
       v.fromArray(pts,i*3);
       n.fromBufferAttribute(normal,i).applyNormalMatrix(normalMatrix);
       const u=(v.x-mid.x)*2/size.x,t=(v.z-mid.z)*2/size.z;
       const top=(v.y-bounds.min.y)/size.y;
       const x=half*u-(rear?(slot-3)*A.rearX:0);
       const z=.5*height*t;
       pos.push(x,2+top*53,z);
       norm.push(n.x,n.y,n.z);
       const tone=1-(contactShade?.getX(i)??0)*.62;
       const light=(.44+.36*Math.abs(n.y)+.08*top)*tone;
       colors.push(light,light,light);
       const fade=rear?1:1-.44*T.MathUtils.smoothstep(Math.abs(u),.57,1);
       heat.push(fade*(1-T.MathUtils.smoothstep(top,.56,.88))*(.32+.68*Math.abs(n.y)));
     }
     indices.push(target);
   }
   const geometry=new T.BufferGeometry();
   geometry.setIndex(indices);
   for(const [key,values] of Object.entries({position:pos,normal:norm,color:colors,heat})){
     geometry.setAttribute(key,new T.Float32BufferAttribute(values,key==='heat'?1:3));
   }
   geometry.userData.source=name;
   return geometry;
 });
}
