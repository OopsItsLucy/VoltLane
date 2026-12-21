import * as T from 'three';
import {metal} from './signature.js';

// Build once, in body coordinates. The two halves of the cut never share a
// deforming vertex. A stationary shoe sits under a rigid, swivelling casing.
export function bearing(mount, axis, radius) {
 const {base,body}=mount;
 const seal=metal(0x070b0e,.48,.06),anodized=metal(0x22262c,.35,.47);
 const part=(parent,label,profile,finish)=>{
   const section=profile.map(([dr,dy])=>new T.Vector2(radius*dr,dy*.001));
   const geometry=new T.LatheGeometry(section,40);
   const item=new T.Mesh(geometry,finish);
   item.name=label;item.position.copy(axis);parent.add(item);
 };
 part(base,'MirrorBearing',[[0,-14],[.74,-14],[.94,-10],[1,-6],[1,-3],[.97,-2],[0,-2]],anodized);
 part(base,'MirrorGasket',[[0,-8],[.935,-8],[.955,-3],[.955,1],[.93,6],[0,6]],seal);
 part(body,'MirrorFlange',[[0,0],[.94,0],[1,1],[1.04,3],[1.08,6],[.94,11],[0,12]],anodized);
}

// Clip each boundary triangle at its true intersection with a plane. Store
// the directed cut segments for a continuous, rounded return at the joint.
export function section(mount,moving,plane,material){
 const {side,pivot}=mount,axis=pivot.position;
 const vertices=[],faces=[],normals=[],edges=[];
 const target=moving?mount.body:mount.base;
 const inside=p=>moving?p.x*side>=plane:p.x*side<=plane;
 function clip(points){
   const keep=[],cut=[];
   let last=points[2];
   for(const p of points){
     if(inside(last.pos)!==inside(p.pos)){
       const t=(side*plane-last.pos.x)/(p.pos.x-last.pos.x);
       const pos=last.pos.clone().lerp(p.pos,t);pos.x=side*plane;
       const n=last.n.clone().lerp(p.n,t).normalize();
       const entry={pos,n};
       keep.push(entry);cut.push(entry);
     }
     if(inside(p.pos))keep.push(p);
     last=p;
   }
   if(cut.length===2&&cut[0].pos.distanceToSquared(cut[1].pos)>1e-16){
     // Reverse the retained edge to close it with the first return strip.
     if(inside(points[2].pos))cut.reverse();
     edges.push(cut);
   }
   const first=vertices.length/3;
   for(const {pos,n} of keep){vertices.push(...pos.toArray());normals.push(...n.toArray())}
   for(let j=2;j<keep.length;j++)faces.push(first,first+j-1,first+j);
 }
 function finish(){
   if(!edges.length)return;
   const box=new T.Box3().setFromPoints(edges.flat().map(p=>p.pos));
   const mid=box.getCenter(new T.Vector3()),half=box.getSize(new T.Vector3()).multiplyScalar(.5);
   if(half.z<.001||half.y<.001)return;
   const g=new T.BufferGeometry();
   const ids=new Map(),layers=moving?6:11;
   const blend=[];
   function sample({pos:p,n},i){
     const key=i+':'+(i===layers?'tip':Math.round(p.y*1e6)+':'+Math.round(p.z*1e6));
     if(ids.has(key))return ids.get(key);
     const t=i/layers,h=t*Math.PI*.5,s=Math.sin(h),c=Math.cos(h);
     const y=(p.y-mid.y)/half.y,z=(p.z-mid.z)/half.z;
     let v;
     if(moving){
       v=new T.Vector3(side*(plane-.010*s),mid.y+.002*s+(p.y-mid.y)*c,mid.z+(p.z-mid.z)*c);
     }else{
       // Blend the factory stalk section into an oval shoe. Close its end
       // beyond the pivot so the gasket has a full seat even at full lock.
       const end=Math.abs(axis.x)+.023;
       const x=T.MathUtils.lerp(plane,end,s);
       const shoulder=T.MathUtils.smoothstep(x,plane,Math.abs(axis.x)-.001);
       const width=T.MathUtils.lerp(half.z,.028,shoulder);
       const height=T.MathUtils.lerp(half.y,.008,shoulder);
       const neck=Math.min(1,c*1.35);
       v=new T.Vector3(side*x,T.MathUtils.lerp(mid.y,axis.y-.012,shoulder)+height*y*neck,
         T.MathUtils.lerp(mid.z,axis.z,shoulder)+width*z*neck);
     }
     const id=vertices.length/3;
     if(i<3)blend.push([id,n,[1,.51,.12][i]]);
     vertices.push(...v.toArray());ids.set(key,id);return id;
   }
   for(const [a,b] of edges){
     for(let i=0;i<layers;i++){
       const j=sample(a,i),k=sample(b,i),u=sample(a,i+1),v=sample(b,i+1);
       if(j!==k)faces.push(j,k,u);
       if(u!==v)faces.push(k,v,u);
     }
   }
   g.setAttribute('position',new T.Float32BufferAttribute(vertices,3));
   g.setIndex(faces);g.computeVertexNormals();
   g.attributes.normal.array.set(normals);
   const v=new T.Vector3(),attr=g.attributes.normal;
   for(const [id,n,w] of blend){
     v.fromBufferAttribute(attr,id).lerp(n,w).normalize();attr.setXYZ(id,v.x,v.y,v.z);
   }
   const mesh=new T.Mesh(g,material);
   mesh.name=moving?'MirrorHousingEnd':'MirrorArmEnd';
   target.add(mesh);
 }
 return {clip,finish};
}
