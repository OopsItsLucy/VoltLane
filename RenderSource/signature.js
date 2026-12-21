import {bedCorners} from './truckLights.js';
import * as T from 'three';
import {RoundedBoxGeometry} from 'three/addons/geometries/RoundedBoxGeometry.js';
const v=(...p)=>new T.Vector3(...p);
export function makeBox(parent,w,h,d,m,x,y,z,r=0){
 const o=new T.Mesh(r?new RoundedBoxGeometry(w,h,d,2,Math.min(w/2,h/2,d/2,r)):new T.BoxGeometry(w,h,d),m);
 o.position.set(x,y,z);parent.add(o);return o;
}
export function line(parent,points,r,m,n=24){
 const path=new T.CatmullRomCurve3(points.map(p=>Array.isArray(p)?v(...p):p));
 const o=new T.Mesh(new T.TubeGeometry(path,n,r,6,false),m);
 parent.add(o);return o;
}
export function panel(parent,points,material){
 const p=points.flatMap(a=>Array.isArray(a)?a:a.toArray()),g=new T.BufferGeometry(),indices=[];
 for(let i=2;i<points.length;i++)indices.push(0,i-1,i);
 g.setAttribute('position',new T.Float32BufferAttribute(p,3));
 g.setIndex(indices);g.computeVertexNormals();
 const obj=new T.Mesh(g,material);parent.add(obj);return obj;
}
export function metal(color,roughness=.34,metalness=.48){
 return new T.MeshStandardMaterial({color,roughness,metalness,side:T.DoubleSide});
}
// A curved ribbon follows the measured outer skin. Points are tuples
// [x, y, z, half-height, local dz/dy]. Never replace the stateful lamps.
function band(family,rows,parent,m,mirror=true){
 const top=[],bottom=[];
 const all=mirror?[...rows.slice(1).reverse().map(([x,...p])=>[-x,...p]),...rows]:rows;
 for(const [x,y,z,h,s=0] of all){
   top.push(family.map(v(x,y+h,z+h*s)));bottom.push(family.map(v(x,y-h,z-h*s)));
 }
 const sample=rows.length*5;
 const upper=new T.CatmullRomCurve3(top).getPoints(sample), lower=new T.CatmullRomCurve3(bottom).getPoints(sample);
 const pts=[],index=[];
 for(let i=0;i<=sample;i++){
   pts.push(...upper[i].toArray(),...lower[i].toArray());
   const j=i*2;
   if(i>0)index.push(j-2,j-1,j,j,j-1,j+1);
 }
 const g=new T.BufferGeometry();
 g.setAttribute('position',new T.Float32BufferAttribute(pts,3));g.setIndex(index);g.computeVertexNormals();
 const result=new T.Mesh(g,m);parent.add(result);return result;
}
export function fitAccents(c,s,attach){
 if(!c.asset)return;
 const face=new T.Group(),gate=new T.Group(),hood=new T.Group(),body=new T.Group();
 const night=metal(0x0b1118,.28,.34),carbon=metal(0x171b22,.396,.32),silver=metal(0x9ca6b7,.226,.84),red=metal(0x840a12,.24,.14);
 const stroke=(rows,m,g=face,both=true)=>band({map:p=>p},rows,g,m,both);
 const twin=(rows,m,inside=null,g=face)=>{
   for(const a of [-1,1]){
     const p=rows.map(([x,...t])=>[x*a,...t]);stroke(p,m,g,false);
     if(inside)stroke(p.map(([x,y,z,h,k])=>[x,y+h*.16,z+Math.sign(z)*.006,h*.236,k]),inside,g,false);
   }
 };
 if(c.asset==='Y'){
   for(const z of [-1.467,1.4178])for(const a of [-1,1]){
     const points=Array.from({length:28},(_,i)=>{
       const angle=-.333+(Math.PI+.666)*i/27;
       return v(a*(.925-.02*Math.cos(angle)**2),.369+.404*Math.sin(angle),z+.399*Math.cos(angle));
     });
     line(body,points,.014,carbon,32);
   }
   for(const a of [-1,1])makeBox(body,.069,.089,2.054,carbon,a*.863,.189,-.062,.019);
 }
 if(c.asset==='SA'){
   // The early nose cone and the flush nose are separate finishes of
   // the Model S mesh. The upper intake follows its bonnett line.
   if(c.id!=='noseS'){
     const p=[[0,.637,-2.451,.03],[.15,.637,-2.449,.019],[.282,.641,-2.44,.015],[.365,.644,-2.428,.012],[.439,.651,-2.408,.002]];
     stroke(p,night);
     stroke(p.map(([x,y,z,h])=>[x,y+h*.6,z-.004,h*.15]),silver);
   }
   for(const a of [-1,1]){
     const r=makeBox(face,.275,.093,.076,night,a*.655,.36,-2.353,.036);r.rotation.y=-a*.355;
     const l=makeBox(face,.203,.014,.022,silver,a*.671,.364,-2.392,.006);l.rotation.y=-a*.355;
     makeBox(body,.067,.068,2.042,carbon,.909*a,.207,-.05,.019);
   }
   for(const a of [-1,1])makeBox(body,.059,.342,.04,night,a*.748,1.19,.25,.014).rotation.z=a*.55;
 }
 if(c.asset==='X2'||c.asset==='XF'){
    const felt=metal(0x171b22,.03,.87);
    // The luggage floor is attached to the body, even with the liftgate open.
    makeBox(body,1.256,.117,1.213,felt,0,.736,1.732,.037);
    for(const a of [-1,1])makeBox(body,.174,.307,1.012,felt,.62*a,.891,1.774,.056);
 }
 if(c.truck){
    bedCorners(body,night,panel);
    // Integral tonneau.
    const deck=makeBox(body,1.491,.028,1.811,night,0,1.577,1.822,.006);
    deck.rotation.x=.151;
    for(let i=0;i<28;i++)makeBox(body,1.489,.004,.009,carbon,0,1.725-i*.00957,.953+i*.063,.001);
 }
 if(c.sport&&(c.asset==="Y"||c.asset==="SA")){
    const y=c.S?.777:c.X?.921:c.Y?.871:.746;
    const z=c.S?2.328:c.X?2.427:c.Y?2.231:2.208;
    const badge=makeBox(gate,.122,.017,.005,silver,.416,y,z,.002);
    badge.rotation.y=.344;
    makeBox(gate,.118,.0048,.006,red,.416,y-.009,z,.002).rotation.y=.344;
 }
 for(const [key,group] of [['shell',body],['trunk',gate],['frunk',hood],['nose',face]])if(group.children.length)attach(key,group);
}
