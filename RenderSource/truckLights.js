import * as T from 'three';

// On the CT, the moving light bar stops short of the two fixed corner
// modules. Split the shell, bezel and diffuser at the *same* seam. The
// original mesh was exported as a single tailgate, including both lamps.
const bedEdge=.793;
function clip(poly,sign,edge,outer){
 const out=[];
 for(let i=0;i<poly.length;i++){
   const a=poly[i],b=poly[(i+1)%poly.length];
   const start=sign*a[0]-edge,end=sign*b[0]-edge;
   if(outer?start>=0:start<=0)out.push(a);
   if(start*end<0){
     const t=start/(start-end);
     out.push(a.map((v,k)=>v+(b[k]-v)*t));
   }
 }
 return out;
}
function append(to,poly){
 for(let j=2;j<poly.length;j++)to.push(poly[0],poly[j-1],poly[j]);
}
function build(rows){
 const g=new T.BufferGeometry();
 for(const [name,start,count] of [['position',0,3],['normal',3,3],['contactShade',6,1]]){
   g.setAttribute(name,new T.Float32BufferAttribute(rows.flatMap(r=>r.slice(start,start+count)),count));
 }
 g.setIndex(rows.map((_,k)=>k));
 g.normalizeNormals();
 return g;
}
export function splitGate(g,gateEdge=.790,bodyEdge=bedEdge){
 const {position,normal,contactShade}=g.attributes;
 const points=Array.from({length:position.count},(_,i)=>[
   position.getX(i),position.getY(i),position.getZ(i),
   normal.getX(i),normal.getY(i),normal.getZ(i),contactShade?.getX(i)??0
 ]);
 const index=g.index.array,gate=[],fixed=[];
 for(let i=0;i<index.length;i+=3){
   const f=[points[index[i]],points[index[i+1]],points[index[i+2]]];
   append(gate,clip(clip(f,1,gateEdge,false),-1,gateEdge,false));
   for(const side of [-1,1])append(fixed,clip(f,side,bodyEdge,true));
 }
 g.dispose();
 return [build(gate),build(fixed)];
}
export function bedCorners(body,trim,panel){
 for(const side of [-1,1]){
   const x=bedEdge*side;
   // Inner return on the exposed edge of the bed with the gate down.
   panel(body,[[x,.783,2.717],[x,1.42,2.833],[x,1.443,2.64],[x,.783,2.64]],trim);
   panel(body,[[x,1.383,2.835],[.907*side,1.383,2.835],[.907*side,1.391,2.837],[x,1.391,2.837]],trim);
 }
}
