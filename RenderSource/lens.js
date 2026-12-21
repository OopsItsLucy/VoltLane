// Metres, +x towards the back, +y up, +z out of the receptacle.
import * as T from 'three';
import {portFrame,rimOutline} from './portFit.js';
import {portMask} from './portMask.js';
const V=(...a)=>new T.Vector3(...a);
// Seat the ring behind the most curved part of the glass, including the
// first few degrees of motion. Connector and pins use the same origin.
const recess=.0125;
function shell(shape,depth,inset,top,bottom,bevel,seat=false,combo=false){
 const positions=[],indices=[],uv=[],steps=shape.length;
 const profile=[];
 const start=seat?.0378:.00005;
 for(let j=0;j<=16;j++)profile.push([j/16,top,bevel*.42]);
 profile.push([1,top-bevel*.42,0],[1,bottom+bevel*.32,0],[1,bottom,bevel*.32]);
 for(let j=15;j>=0;j--)profile.push([j/16,bottom,bevel*.32]);
 for(let i=0;i<profile.length;i++) {
   let [r,offset,bevelIn]=profile[i];
   for(let j=0;j<steps;j++) {
     const p=shape[j],dx=p.x,dy=p.y;
     const len=Math.hypot(dx,dy),k=T.MathUtils.lerp(start/len,1-(inset+bevelIn)/len,r);
     const x=dx*k,y=dy*k;
     // Ease into a flat socket land, keeping the outer gasket curved.
     const z=depth(x,y);
     const backing=seat?T.MathUtils.lerp(-recess-.0014-top,z-.004,T.MathUtils.smoothstep(r,0,.95)):0;
     let seal=backing+.004*T.MathUtils.smoothstep(r,.8,.99);
     if(combo&&y<0){
       // A continuous recess behind both DC contacts instead of lifting
       // the lower half of the gasket through the contact faces.
       const lip=Math.max(Math.abs(x)-.022,-y-.061);
       const flat=(1-T.MathUtils.smoothstep(lip,0,.005))*T.MathUtils.smoothstep(-y,.030,.041);
       seal=T.MathUtils.lerp(seal,-recess-.0025-top,flat);
     }
     positions.push(x,y,(seat?seal:z)+offset);uv.push(x*4+.56,y*7+.5);
     const a=i*steps+j,b=i*steps+((j+1)%steps),c=(a+steps)%(profile.length*steps),d=(b+steps)%(profile.length*steps);
     indices.push(a,c,b,c,d,b);
   }
 }
 const geo=new T.BufferGeometry();
 geo.setAttribute('position',new T.Float32BufferAttribute(positions,3));
 geo.setAttribute('uv',new T.Float32BufferAttribute(uv,2));
 geo.setIndex(indices);geo.computeVertexNormals();
 return geo;
}

export function assembly(parent,model,m) {
 const {ruby,graphite,metal,rubber,light,ring,cyl,round}=m;
 const port=new T.Group(),n=V(),plugTip=V();
 port.name='Ladeanschluss';
 parent.add(port);
 const mask=portMask(model,port);
 function panel(group,mat,name){
   const item=new T.Mesh(new T.BufferGeometry(),mat);item.name=name;group.add(item);return item;
 }
 const bed=panel(port,graphite,'Anliegende Dichtung');
 const socket=new T.Group();socket.position.z=-recess;port.add(socket);
 socket.name='Typ 2';
 cyl(socket,.0376,.0378,.006,0,0,-.015,graphite);
 const tube=new T.CylinderGeometry(.0379,.0389,.015,64,1,true);
 tube.rotateX(Math.PI/2);
 const liner=new T.Mesh(tube,new T.MeshStandardMaterial({color:0x10141b,side:T.DoubleSide,roughness:.7}));
 socket.add(liner);liner.position.z=-.0086;
 ring(socket,.0373,.00145,-.0017,rubber);ring(socket,.0394,.00130,-.00015,metal);
 ring(socket,.0414,.00122,-.00036,light);
 for(const [x,y] of [[-.014,.019],[.014,.019],[0,.004],[-.021,0],[.021,0],[-.011,-.0185],[.011,-.0185]]){
   cyl(socket,.0054,.0056,.0065,x,y,-.0089,metal,18);
   cyl(socket,.0044,.0044,.007,x,y,-.0087,rubber,18);
   cyl(socket,.0018,.0018,.0076,x,y,-.0083,metal,16);
 }
 // Covered lower DC contacts on the European port.
 const dc=new T.Group();socket.add(dc);
 round(dc,.044,.018,.007,0,-.052,-.0039,rubber,.0034);
 for(const x of [-.011,.011]){
   const pin=new T.Group();pin.position.set(x,-.052,0);dc.add(pin);
   ring(pin,.00655,.0008,0,metal);
   cyl(pin,.0058,.0058,.001,0,0,-.00038,graphite,20);
 }

 const bearing=new T.Group(),flap=new T.Group(),rigid=new T.Group();
 flap.name='Scharnierachse';port.add(bearing,flap);flap.add(rigid);
 const lid=panel(rigid,ruby,'Ladeklappe');
 const inner=panel(rigid,rubber,'Innenfutter');
 const axle=cyl(bearing,.002,.002,.044,0,0,0,metal,24);
 axle.rotation.set(0,0,Math.PI/2);axle.name='Bolzen';
 for(const side of [-1,1]){
    const x=side*.017;
    const support=round(bearing,.009,.008,.013,x,-.0006,-.0058,graphite,.002);
    support.name='Lager';
    const collar=cyl(bearing,.003,.003,.009,x,0,0,graphite,24);
    collar.rotation.set(0,0,Math.PI/2);
 }
 const sleeve=cyl(flap,.003,.003,.025,0,0,0,graphite,24);
 sleeve.rotation.set(0,0,Math.PI/2);
 const foot=round(flap,.024,.014,.004,0,-.005,.0002,graphite,.0015);
 foot.name='Scharnierblatt';
 for(const x of [-.007,.007])cyl(flap,.0014,.0014,.001,x,-.009,-.002,metal,16);
 let fitted;
 function mount(frame=portFrame()){
   const {n:normal,u,v,size,center,pin,key,depth}=frame;
   if(fitted?.key===key&&fitted.stretch===frame.stretch)return;
   fitted=frame;
   n.copy(normal);
   port.position.copy(center);port.scale.setScalar(size);
   port.quaternion.setFromRotationMatrix(new T.Matrix4().makeBasis(u,v,n));
   bearing.position.copy(pin);flap.position.copy(pin);rigid.position.copy(pin).negate();
   ruby.color.setHex(frame.glass);
   const shape=rimOutline(frame);
   function remesh(item,...recipe){
      item.geometry.dispose();item.geometry=shell(shape,depth,...recipe);
   }
   dc.visible=['classic3','Y','HL','J'].includes(key);
   remesh(bed,0,.00075,-.012,.0006,true,dc.visible);
   remesh(lid,.00125,.00092,-.00165,.00052);
   remesh(inner,.0054,-.0016,-.0039,.00065);
   port.updateMatrixWorld(true);
   mask.align(frame);plugTip.copy(socket.localToWorld(V(0,0,-.0052)));
 }
 function lift(fraction){
   flap.rotation.x=-2.045*fraction;
   const raised=fraction>0;
   mask.open.value=raised?1:0;
   port.visible=socket.visible=raised;
 }
 lift(0);
 return {port,n,socket,flap,lid,bed,inner,axle,sleeve,plugTip,mount,lift,bindSurface:mask.attach,hideSocket:mask.hide};
}
