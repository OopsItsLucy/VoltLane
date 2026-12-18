// The glass has compound curvature. A planar offset floats above the aft edge.
// Coordinates are metres, u towards the back, v up, z along the socket axis.
import * as T from 'three';
import {lensDepth} from './lens-data.js';
const clamp=T.MathUtils.clamp;
const V=(...a)=>new T.Vector3(...a);
export function surfaceZ(x,y) {
 const u=clamp(x/.006+22,0,36.999999),v=clamp(y/.006+12,0,22.999999);
 const i=Math.floor(u),j=Math.floor(v),a=u-i,b=v-j;
 const row=r=>lensDepth[r][i]*(1-a)+lensDepth[r][i+1]*a;
 return .0001*(row(j)*(1-b)+row(j+1)*b);
}
const outline=new T.Shape();
outline.moveTo(-.122,.048);
outline.bezierCurveTo(-.123,.057,-.090,.056,-.045,.056);
outline.lineTo(.061,.056);outline.bezierCurveTo(.081,.056,.084,.049,.084,.027);
outline.bezierCurveTo(.084,.013,.081,-.034,.073,-.049);
outline.bezierCurveTo(.069,-.060,.060,-.063,.044,-.063);
outline.bezierCurveTo(.017,-.064,-.002,-.063,-.020,-.056);
outline.bezierCurveTo(-.048,-.046,-.104,.011,-.122,.048);
const shape=outline.getSpacedPoints(104).slice(0,-1).reverse();
const hub=V(.012,.008,0);
function shell(parent,material,radius,top,bottom,bevel,seat=false){
 const positions=[],indices=[],uv=[],steps=shape.length;
 const profile=[];
 const start=seat?.0378:.00005;
 for(let j=0;j<=16;j++)profile.push([j/16,top,bevel*.42]);
 profile.push([1,top-bevel*.42,0],[1,bottom+bevel*.32,0],[1,bottom,bevel*.32]);
 for(let j=15;j>=0;j--)profile.push([j/16,bottom,bevel*.32]);
 for(let i=0;i<profile.length;i++) {
   let [r,offset,bevelIn]=profile[i];
   for(let j=0;j<steps;j++) {
     const p=shape[j],dx=p.x-hub.x,dy=p.y-hub.y;
     const len=Math.hypot(dx,dy),k=T.MathUtils.lerp(start/len,radius-bevelIn/len,r);
     const x=hub.x+dx*k,y=hub.y+dy*k;
     positions.push(x,y,surfaceZ(x,y)+offset);uv.push(x*4+.56,y*7+.5);
     const a=i*steps+j,b=i*steps+((j+1)%steps),c=(a+steps)%(profile.length*steps),d=(b+steps)%(profile.length*steps);
     indices.push(a,c,b,c,d,b);
   }
 }
 const geo=new T.BufferGeometry();
 geo.setAttribute('position',new T.Float32BufferAttribute(positions,3));
 geo.setAttribute('uv',new T.Float32BufferAttribute(uv,2));
 geo.setIndex(indices);geo.computeVertexNormals();
 const panel=new T.Mesh(geo,material);parent.add(panel);return panel;
}
function aperture(model,port) {
 if(!model)return;
 // Cut only the opening of the receptacle from the fixed optical layers.
 // Everything else, including the opposite rear lamp, remains untouched.
 const materials=new Set();
 model.traverse(o=>{
   if(o.isMesh&&/tembus_belakang|pantulans|black_lights|rear_lights|back_chrome_light/.test(o.name))materials.add(o.material)
 });
 const transform=port.matrixWorld.clone().invert();
 port.userData.inverse=transform;
 for(const mat of materials){
   const prior=mat.onBeforeCompile;
   mat.customProgramCacheKey=()=> 'sf-receptacle-12';
   mat.onBeforeCompile=function(sh,r){
     prior.call(this,sh,r);
     sh.uniforms.sfPort={value:transform};
     sh.vertexShader='varying vec3 sfLocal; uniform mat4 sfPort;\n'+sh.vertexShader.replace('#include <project_vertex>','#include <project_vertex>\n sfLocal=(sfPort*modelMatrix*vec4(transformed,1.)).xyz;');
     sh.fragmentShader='varying vec3 sfLocal;\n'+sh.fragmentShader.replace('#include <clipping_planes_fragment>','#include <clipping_planes_fragment>\n if(abs(sfLocal.z)<.032 && distance(sfLocal.xy,vec2(.012,.008))<.0384) discard;');
   };
   mat.needsUpdate=true;
 }
}
export function assembly(parent,model,m) {
 const {ruby,graphite,metal,rubber,light,ring,cyl,round}=m;
 const n=V(-.8976,.3937,.1982).normalize(),u=V(n.z,0,-n.x).normalize(),v=V().crossVectors(n,u).normalize();
 const port=new T.Group();port.position.set(-.8117,.8733,1.93);
 port.name='Ladeanschluss';
 port.quaternion.setFromRotationMatrix(new T.Matrix4().makeBasis(u,v,n));
 parent.add(port);port.updateMatrixWorld(true);
 aperture(model,port);
 const bed=shell(port,graphite,1,.00072,-.009,.0009,true);
 bed.name='Anliegende Dichtung';
 const socket=new T.Group();socket.position.copy(hub);port.add(socket);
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
 const cap=round(socket,.058,.018,.004,.009,-.053,-.0049,rubber,.002);
 cap.rotation.x=-.14;
 for(const x of [.008,.034]){
   const pin=new T.Group();pin.position.set(x-hub.x,-.053,-.00295);socket.add(pin);
   ring(pin,.0069,.00082,0,metal);
   cyl(pin,.006,.006,.002,0,0,-.00045,graphite,20);
 }
 const flap=new T.Group();flap.name='Scharnierachse';port.add(flap);
 const pivot=V(-.013,.053,-.0028);
 flap.position.copy(pivot);
 const rigid=new T.Group();rigid.position.copy(pivot).negate();flap.add(rigid);
 const lid=shell(rigid,ruby,.969,.00338,.00006,.0008);
 lid.name='Ladeklappe';
 const inner=shell(rigid,rubber,.911,.00015,-.002,.00065);
 inner.name='Innenfutter';
 // The pin runs through both fixed knuckles and the moving centre leaf.
 const axle=cyl(port,.0034,.0034,.075,pivot.x,pivot.y,pivot.z,metal,24);
 axle.rotation.set(0,0,Math.PI/2);axle.name='Bolzen';
 for(const side of [-1,1]){
    const x=pivot.x+side*.029;
    const support=round(port,.013,.015,.013,x,pivot.y-.002,pivot.z-.006,graphite,.003);
    support.name='Lager';
    const collar=cyl(port,.0049,.0049,.012,x,pivot.y,pivot.z,graphite,24);
    collar.rotation.set(0,0,Math.PI/2);
 }
 const sleeve=cyl(flap,.00425,.00425,.045,0,0,0,graphite,24);
 sleeve.rotation.set(0,0,Math.PI/2);
 const foot=round(flap,.044,.017,.005,0,-.007,-.0014,graphite,.002);
 foot.name='Scharnierblatt';
 for(const x of [-.013,.013])cyl(flap,.0019,.0019,.001,x,-.011,-.004,metal,16);
 return {port,n,socket,flap,lid,bed,axle,sleeve,plugTip:socket.localToWorld(V(0,0,-.0052))};
}
