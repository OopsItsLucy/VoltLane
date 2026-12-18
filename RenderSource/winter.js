import * as T from 'three';
import {bonnet,buddy} from './solstice.js';
import {park,boost} from './north.js';
import {mergeGeometries} from 'three/addons/utils/BufferGeometryUtils.js';
import {makeBox,line} from './signature.js';

const v=(...p)=>new T.Vector3(...p);
const material=(color,metalness=.06,roughness=.54,glow=0)=>new T.MeshStandardMaterial({color,metalness,roughness,emissive:color,emissiveIntensity:glow});
const group=(root,x=0,y=0,z=0)=>{const a=new T.Group();a.position.set(x,y,z);root.add(a);return a};
const ball=(root,m,x,y,z,w,h,d)=>{
 const obj=new T.Mesh(new T.SphereGeometry(1,20,13),m);
 obj.position.set(x,y,z);obj.scale.set(w,h,d);root.add(obj);return obj;
};
function joint(root,m,a,b,r,t){
 const p=v(...a),q=v(...b);
 const obj=new T.Mesh(new T.CylinderGeometry(t,r,p.distanceTo(q),14),m);
 obj.position.copy(p).lerp(q,.5);obj.quaternion.setFromUnitVectors(v(0,1,0),q.sub(p).normalize());root.add(obj);
}
// Batch parts that do not move relative to one another. The reins, legs
// and parcel stacks have their own pivots and stay out of these batches.
function batch(g){
 const buckets=new Map();
 for(const child of [...g.children]){
   if(!child.isMesh)continue;
   const a=child.geometry.index?child.geometry.toNonIndexed():child.geometry.clone();
   child.updateMatrix();a.applyMatrix4(child.matrix);
   a.deleteAttribute('uv');
   if(!buckets.has(child.material))buckets.set(child.material,[]);
   buckets.get(child.material).push(a);child.geometry.dispose();child.removeFromParent();
 }
 for(const [m,parts] of buckets){
   const fixed=new T.Mesh(mergeGeometries(parts),m);
   fixed.matrixAutoUpdate=false;g.add(fixed);parts.forEach(p=>p.dispose());
 }
}
export function sleigh(data={}){
 const root=new T.Group(),sled=group(root),driver=group(sled,0,.736,.784),presents=group(sled,0,.648,1.606);
 const gold=material(0xfbbb51,.785,.21,.091),cranberry=material(0x9b081c,.31,.225),red=material(0xe5192e,.062,.465),pine=material(0x086854),ice=material(0x6fdcca,.29,.26),wine=material(0x590f1b),velvet=material(0xe4c49b),biscuit=material(0x964526),hoof=material(0x2d1b18),fur=material(0xfff9ea),eyes=material(0x170f18,.14,.126),nose=material(0xff2430,.15,.19,.61),rose=material(0xf89975);
 const palette={gold,red,pine,fur,dark:eyes,paint:cranberry,ruby:nose,led:material(0xcdeaff,.11,.235,.73)};
 const series=data.series||'classic3';
 cranberry.color.set(data.paint??'#ab0c21');
 if(series==='truck'&&cranberry.color.g>.74)cranberry.color.set(0xa6aeb6);
 wine.color.set(data.seats??'#590f1b');
 const village=park(root,{group,batch,ball,material},palette);
 const thrust=boost(sled,gold);
 bonnet(sled,palette,series,data.edition,!!data.spoiler);
 const companion=buddy(sled,palette,ball,batch,group);
 makeBox(sled,1.21,.154,1.878,cranberry,0,.383,1.023,.073);
 makeBox(sled,.942,.221,.693,wine,0,.6,.805,.104);
 makeBox(sled,.949,.64,.125,wine,0,.821,1.121,.058).rotation.x=.12;
 const edge=new T.Shape();
 edge.moveTo(.098,.672);
 edge.bezierCurveTo(.067,.37,.268,.321,.414,.32);
 edge.lineTo(1.924,.32);edge.bezierCurveTo(2.284,.404,2.074,1.102,2.229,1.222);
 edge.bezierCurveTo(1.789,1.195,1.762,.732,1.264,.733);
 edge.bezierCurveTo(.498,.642,.545,1.041,.055,.968);
 edge.bezierCurveTo(-.19,.892,-.116,.591,.098,.672);
 for(const a of [-1,1]){
    const side=new T.Mesh(new T.ExtrudeGeometry(edge,{depth:.062,bevelSegments:3,bevelSize:.014,bevelThickness:.014,curveSegments:18}),cranberry);
    side.rotation.y=-Math.PI*.5;side.position.x=a*.565+.031;sled.add(side);
    const x=.618*a;
    const runner=[[x,.264,2.35],[x,.104,2.16],[x,.061,1.69],[x,.061,.118],[x,.132,-.229],[x,.332,-.316],[x,.439,-.171],[x,.378,-.082]];
    line(sled,runner,.033,gold,48);
    line(sled,[[x,.092,.294],[x,.361,.525],[x,.361,1.553],[x,.081,1.874]],.028,gold,32);
    line(sled,[[x,.666,.101],[x,.732,-.076],[x,.911,-.031],[x,.975,.224],[x,.796,.823],[x,.727,1.251],[x,.82,1.564],[x,1.131,1.987],[x,1.223,2.215]],.019,gold,56);
    line(sled,[[x,.543,.172],[x,.386,.468],[x,.391,1.937],[x,.643,2.09]],.019,gold,28);
    ball(sled,gold,x,1.224,2.222,.054,.054,.054);
    for(let i=0;i<3;i++){
      const size=i===1?.101:.05;
      for(const b of [-1,1])makeBox(sled,.016,size,.023,gold,a*.617,.553,.75+.291*i,.007).rotation.x=b*.79;
    }
 }
 makeBox(sled,1.132,.447,.116,cranberry,0,.661,.167,.056).rotation.x=-.19;
 makeBox(sled,1.147,.048,.118,gold,0,.899,.107,.023);
 makeBox(sled,1.124,.512,.175,cranberry,0,.626,1.973,.086);
 // Winter coat, belt, face, spectacles and a folded hat.
 ball(driver,red,0,.156,0,.343,.337,.329);
 ball(driver,hoof,0,.047,-.021,.336,.063,.323);
 makeBox(driver,.121,.109,.04,gold,0,.055,-.339,.016);
 for(const a of [-1,1]){
    joint(driver,red,[a*.227,.306,-.037],[a*.311,.142,-.34],.118,.096);
    ball(driver,fur,a*.313,.14,-.342,.105,.105,.075);
    ball(driver,pine,a*.297,.15,-.417,.087,.081,.099);
    ball(driver,hoof,a*.17,-.135,-.317,.125,.11,.182);
 }
 const head=group(driver,0,.477,-.093);
 ball(head,fur,0,.004,.046,.258,.25,.238);
 ball(head,rose,0,.024,-.027,.239,.226,.221);
 ball(head,fur,0,-.116,-.104,.253,.227,.189);
 for(let i=0;i<9;i++){
   const a=Math.PI*i/8;
   ball(head,fur,.18*Math.cos(a),-.09-.134*Math.sin(a),-.175,.062,.088,.084);
 }
 for(const a of [-1,1]){
   ball(head,eyes,a*.076,.044,-.234,.021,.029,.018);
   const lens=new T.Mesh(new T.TorusGeometry(.055,.0055,6,26),gold);lens.position.set(.079*a,.014,-.251);head.add(lens);
   ball(head,fur,a*.071,-.056,-.28,.092,.039,.037).rotation.z=-a*.12;
 }
 ball(head,rose,0,-.012,-.279,.055,.043,.039);
 joint(head,red,[0,.15,0],[.036,.365,.084],.266,.138);
 joint(head,red,[.036,.351,.084],[.192,.264,.337],.136,.032);
 ball(head,red,.044,.327,.086,.146,.119,.162);
 ball(head,fur,.194,.232,.345,.092,.092,.093);
 for(let i=0;i<20;i++){const t=i*Math.PI/10;ball(head,fur,.24*Math.cos(t),.156,.22*Math.sin(t),.064,.061,.064)}
 const parcels=[[.259,.114,.146,.453,pine],[-.194,.118,.074,.449,red],[.194,.454,.077,.352,red],[-.183,.467,.043,.304,ice],[-.075,.729,.064,.243,pine]];
 for(const [x,y,z,w,m] of parcels){
   makeBox(presents,w,w*.871,w,m,x,y,z,.014);
   makeBox(presents,w*1.049,.058,w*1.049,m,x,y+w*.376,z,.009);
   makeBox(presents,.055,w*.9,w*1.071,gold,x,y,z,.005);
   makeBox(presents,w*1.071,w*.905,.055,gold,x,y,z,.005);
   for(const a of [-1,1]){const loop=new T.Mesh(new T.TorusGeometry(.053,.014,7,17),gold);loop.position.set(x+a*.053,y+.464*w,z);loop.rotation.y=.56;loop.scale.y=.712;presents.add(loop)}
 }
 batch(sled);batch(presents);batch(driver);batch(head);
 const deer=[],straps=[];
 for(const a of [-1,1]){
   const animal=group(root,a*.444,.726,-1.301+a*.113),neck=group(animal,0,.232,-.474);
   ball(animal,biscuit,0,0,0,.216,.233,.535);
   ball(animal,velvet,0,-.072,-.141,.186,.181,.358);
   ball(animal,fur,0,.099,.503,.072,.089,.133).rotation.x=-.471;
   joint(animal,biscuit,[0,-.066,-.289],[0,.349,-.491],.213,.145);
   joint(animal,red,[0,.135,-.392],[0,.218,-.438],.2,.179);
   ball(animal,gold,0,.065,-.584,.061,.067,.062);
   ball(neck,biscuit,0,.206,-.078,.184,.198,.201);
   ball(neck,velvet,0,.13,-.242,.129,.107,.144);
   ball(neck,a<0?nose:hoof,0,.154,-.371,.073,.065,.045);
   for(const side of [-1,1]){
     ball(neck,eyes,.112*side,.226,-.224,.022,.035,.021);
     ball(neck,fur,.117*side,.236,-.242,.006,.007,.006);
     ball(neck,biscuit,.191*side,.306,-.027,.056,.117,.052).rotation.z=-side*.861;
     line(neck,[[.089*side,.319,-.048],[.121*side,.504,.043],[.228*side,.605,.057],[.262*side,.702,.046]],.023,velvet,15);
     line(neck,[[.144*side,.527,.053],[.103*side,.601,0],[.092*side,.651,-.04]],.016,velvet,9);
     joint(neck,velvet,[.224*side,.593,.051],[.251*side,.661,-.047],.019,.011);
     const harness=v(a*.444+side*.151,.862,-1.702+a*.113);
     const strap=line(group(root),[harness,harness.clone().add(v(0,-.117,.658)),v(a*.354,.821,-.423),v(a*.318,.952,.36)],.011,red,22);
     const pts=strap.geometry.attributes.position;
     straps.push({pts,original:pts.array.slice(),animal});
   }
   const legs=[];
   for(const side of [-1,1])for(const end of [-1,1]){
      const thigh=group(animal,side*.11,-.043,.283*end),knee=group(thigh,0,-.32,.031*end);
      joint(thigh,biscuit,[0,0,0],[0,-.33,.038*end],.088,.044);
      ball(thigh,biscuit,0,-.32,.032*end,.056,.066,.059);
      joint(knee,biscuit,[0,.012,0],[0,-.291,-.031*end],.043,.031);
      ball(knee,hoof,0,-.291,-.056*end,.051,.056,.073);
      batch(thigh);batch(knee);legs.push({thigh,knee,side,end});
   }
   batch(neck);batch(animal);deer.push({animal,neck,legs,a});
 }
 // Deterministic flurries. No timers run when the renderer is hidden.
 const flakes=new Float32Array(162*3),sparks=new Float32Array(49*3);
 const points=(array,size,color)=>{
   const geometry=new T.BufferGeometry();
   geometry.setAttribute('position',new T.BufferAttribute(array,3));
   const obj=new T.Points(geometry,new T.PointsMaterial({color,size,opacity:.83,depthWrite:false,transparent:true,blending:T.AdditiveBlending}));
   obj.frustumCulled=false;root.add(obj);return obj;
 };
 const frost=points(flakes,.023,0xd3ecff),stars=points(sparks,.052,0xffd989);
 batch(root);
 let clock=0,burst=20,pace=0;
 function step(dt,reduce,metres,angle=0,pitch=.26){
   if(!reduce){clock+=dt;burst+=dt}
   const speed=Math.min(1,Math.abs(metres||0)*.28);
   pace+=(1-Math.exp(-dt*5.4))*((reduce?0:speed)-pace);
   const wave=Math.sin(clock*1.85);
   driver.rotation.x=.021*wave;head.rotation.y=.18*Math.sin(clock*.971);
   sled.position.y=.148*pace+(.012+.048*pace)*(.5+.5*wave);
   companion.rotation.y=-.171+.322*Math.sin(clock*.91);
   companion.rotation.z=.048*Math.cos(clock*1.382);
   village(angle,pitch,clock,pace);thrust(clock,pace);
   presents.position.y=.648+.164*Math.sin(Math.PI*Math.min(1,burst/.65));
   for(const {animal,neck,legs,a} of deer){
     const beat=clock*9+a*.51;
     animal.position.y=.727+pace*(.104+.06*Math.sin(beat))+.006*wave;
     neck.rotation.x=.064*Math.sin(1.92*clock+a)+.041*pace*Math.sin(beat);
     for(const {thigh,knee,side,end} of legs){
       const cycle=beat+(side<0?Math.PI:0)+(end<0?Math.PI:0);
       thigh.rotation.x=end*.087+Math.sin(cycle)*.685*pace;
       knee.rotation.x=-end*.126+Math.max(0,Math.cos(cycle))*.824*pace;
     }
   }
   for(const {pts,original,animal} of straps){
     for(let i=0;i<pts.count;i++){
       const q=T.MathUtils.clamp((1.68+original[3*i+2])/2.04,0,1);
       pts.setY(i,original[3*i+1]+(animal.position.y-.727)*(1-q)+sled.position.y*q);
     }
     pts.needsUpdate=true;
   }
   for(let j=0;j<flakes.length;j+=3){
     flakes[j]=Math.sin(j*17.423)*3+.234*Math.cos(clock*.82+j);
     flakes[j+1]=3.15-(j*.314+clock*(.251+.064*(j%5)))%3.15;
     flakes[j+2]=Math.sin(j*18.77)*2.65+.117*Math.cos(clock*.741+j);
   }
   frost.geometry.attributes.position.needsUpdate=true;
   stars.visible=burst<1.38&&!reduce;
   if(stars.visible){
     for(let j=0;j<sparks.length;j+=3){
       sparks[j]=Math.sin(j*12.23)*burst*1.31;
       sparks[j+1]=1.25+burst*(1.61+Math.cos(j*2.35)*.96)-1.96*burst*burst;
       sparks[j+2]=.41+Math.sin(j*9.17)*burst*1.542;
     }
     stars.material.opacity=Math.max(0,1-burst/1.38);stars.geometry.attributes.position.needsUpdate=true;
   }
 }
 return {root,step,celebrate(){burst=0},dispose(){
    root.removeFromParent();
    const used=new Set();
    root.traverse(o=>{o.geometry?.dispose();if(o.material)used.add(o.material)});
    used.forEach(m=>m.dispose());
 }};
}
