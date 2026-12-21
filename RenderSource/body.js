import * as T from 'three';
import {assembly} from './lens.js';
import {RoundedBoxGeometry} from 'three/addons/geometries/RoundedBoxGeometry.js';
const V=(...a)=>new T.Vector3(...a);
const clamp=T.MathUtils.clamp;
const ease=(t,a,b)=>T.MathUtils.smoothstep(t,a,b);
const mat=(color,metalness=.1,roughness=.38,options={})=>new T.MeshStandardMaterial({color,metalness,roughness,...options});
function add(parent,g,m,x=0,y=0,z=0){
 const o=new T.Mesh(g,m);o.position.set(x,y,z);parent.add(o);return o
}
function round(parent,w,h,d,x,y,z,m,r=.022){
 return add(parent,new RoundedBoxGeometry(w,h,d,4,Math.min(w/2,h/2,d/2,r)),m,x,y,z)
}
function cyl(parent,r1,r2,h,x,y,z,m,n=40){
 const o=add(parent,new T.CylinderGeometry(r1,r2,h,n),m,x,y,z);o.rotation.x=Math.PI/2;return o
}
function ring(parent,r,thick,z,m){
 return add(parent,new T.TorusGeometry(r,thick,9,48),m,0,0,z)
}
function carbon(){
 const cv=document.createElement('canvas');cv.width=cv.height=128;
 const c=cv.getContext('2d');c.fillStyle='#0c1016';c.fillRect(0,0,128,128);
 for(let i=0;i<16;i++)for(let j=0;j<16;j++){
   c.save();c.translate(i*8+4,j*8+4);if((i+j)%4<2)c.rotate(Math.PI/2);
   for(let q=-4;q<4;q++){c.fillStyle=['#242832','#383c44','#16191f','#1b202a'][q+4&3];c.fillRect(q,-4,1,8)}c.restore()
 }
 const tex=new T.CanvasTexture(cv);tex.colorSpace=T.SRGBColorSpace;tex.wrapS=tex.wrapT=T.RepeatWrapping;tex.anisotropy=4;
 return new T.MeshPhysicalMaterial({color:0xf3f5fa,map:tex,metalness:.34,roughness:.39,clearcoat:.36,clearcoatRoughness:.27,side:T.DoubleSide});
}
// The rear deck was measured on the scaled, closed model, in metres.
// The lip and its underside move with the boot hinge.
export function addSpoiler(model){
 const boot=model.getObjectByName('boot_dummy');if(!boot)return;
 model.updateMatrixWorld(true);
 const sections=[[0,1.0182,2.28],[.1,1.018,2.275],[.2,1.0163,2.265],[.3,1.0141,2.245],[.4,1.0095,2.22],[.45,1.0057,2.205],[.5,1.0021,2.18],[.55,.9957,2.155],[.6,.988,2.12],[.65,.9775,2.075],[.674,.972,2.048]];

 // The original accessory follows the last 55–65 mm of the curved deck.
 // Its leading edge is bedded into the paint. Only the trailing edge lifts.
 const lip=new T.Mesh(new T.BufferGeometry(),carbon());
 lip.name='VoltLane • Carbon-Spoilerlippe';
 lip.matrix.copy(boot.matrixWorld).invert();lip.matrixAutoUpdate=false;boot.add(lip);
 lip.reshape=(warp,series,edition,trace)=>{
   const edge=trace??sections;
   const path=new T.CatmullRomCurve3([...edge.slice(1).reverse().map(([x,y,z])=>V(-x,y,z)),...edge.map(p=>V(...p))]);
   const y=/Y$/.test(series)||series==='juniper',s=/S$/.test(series);
   const aero=series==='highland'||(series==='juniper'&&edition==='performance');
   const pos=[],uv=[],idx=[],rows=116;
   // Outboard, raised, crowned and underside returns in longitudinal section.
   const profile=[[-.064,-.002],[-.064,.001],[-.058,.004],[-.042,.006],[-.017,.010],[.002,.016],
      [.016,.021],[.025,.023],[.029,.022],[.030,.019],[.028,.016],[.018,.012],[.004,.002],
      [-.003,-.003],[-.045,-.004],[-.064,-.002]];
   const width=profile.length;
   for(let i=0;i<=rows;i++){
     const t=i/rows,p=path.getPointAt(t),a=Math.min(1,Math.abs(p.x)/edge.at(-1)[0]);
     const tip=Math.sqrt(Math.max(0,1-Math.pow(a,10)));
     const span=(.55+.45*tip)*(1-.32*a*a)*(aero?1.27:y?1.18:s?.91:1);
     const lift=(y?1.32:aero?1.21:s?.91:1)*(1-.35*a*a);
     const slope=.229-.117*ease(a,.54,1);
     for(let j=0;j<width;j++){
       const [dz,dy]=profile[j];
       const reach=dz*span*tip-.009*(1-tip);
       const over=Math.max(0,reach)*(aero?1.46:y?1.22:1);
       const station=V(p.x,p.y+Math.max(0,-reach)*slope+dy*lift*tip,p.z+Math.min(0,reach)+over);
       warp(station);
       pos.push(...station.toArray());
       uv.push(t*19,j/(width-1)*2.8);
       if(i&&j){const q=i*width+j;idx.push(q-width-1,q-width,q-1,q-1,q-width,q)}
     }
   }
   const geo=new T.BufferGeometry();geo.setIndex(idx);geo.setAttribute('position',new T.Float32BufferAttribute(pos,3));
   geo.setAttribute('uv',new T.Float32BufferAttribute(uv,2));geo.computeVertexNormals();
   lip.geometry.dispose();lip.geometry=geo;
 };
 lip.reshape(p=>p,'classic3','base');
 return lip;
}
export function makeCharging(scene,model){
 const graphite=mat(0x12161f,.17,.31),metal=mat(0x424957,.54,.26),plugMat=mat(0x191f2a,.22,.33),rubber=mat(0x0b0f16,.06,.65);
 const ruby=new T.MeshPhysicalMaterial({color:0x471920,roughness:.235,metalness:.18,clearcoat:.4,clearcoatRoughness:.16});
 const lamp=mat(0x4af2c2,.07,.29,{emissive:0x28ffbb,emissiveIntensity:1.55});
 const post=new T.Group();scene.add(post);
 round(post,.345,.068,.37,-1.47,.034,2.38,graphite,.034);
 round(post,.16,1.36,.18,-1.47,.715,2.38,metal,.03);
 round(post,.232,.48,.30,-1.47,1.27,2.38,mat(0xe5edfa,.17,.25),.054);
 round(post,.199,.420,.035,-1.47,1.27,2.229,graphite);
 round(post,.119,.013,.012,-1.47,1.355,2.208,lamp);
 cyl(post,.034,.035,.041,-1.47,1.162,2.206,rubber);
 const outlet=V(-1.47,1.162,2.189);
 const dockOrigin=V(-1.47,1.24,2.206);
 const lampRing=lamp.clone();
 const fit=assembly(scene,model,{ruby,graphite,metal,rubber,light:lampRing,ring,cyl,round});
 const {n,port,plugTip}=fit;
 const plug=new T.Group();scene.add(plug);
 cyl(plug,.032,.034,.042,0,0,.015,rubber);
 cyl(plug,.039,.037,.006,0,0,.009,graphite);
 cyl(plug,.043,.041,.018,0,0,.043,graphite);
 cyl(plug,.042,.044,.038,0,0,.07,plugMat);
 cyl(plug,.038,.043,.086,0,0,.129,plugMat);
 const strip=lamp.clone();ring(plug,.042,.0025,.089,strip);
 round(plug,.046,.014,.078,0,.039,.127,metal,.006);
 const neck=new T.Group();neck.position.set(0,-.002,.157);neck.rotation.x=.83;plug.add(neck);
 cyl(neck,.024,.038,.052,0,0,.022,rubber);
 for(let i=0;i<4;i++)cyl(neck,.025-.001*i,.025-.001*i,.006,0,0,.047+i*.008,plugMat);
 const cableAnchor=V(0,0,.074);
 const dock=dockOrigin.clone(),dockQ=new T.Quaternion().setFromEuler(new T.Euler(-.20,Math.PI,.025));
 const chargeQ=port.quaternion.clone();
 const flow={value:0},active={value:0};
 const cableMat=mat(0x151d27,.16,.3);
 cableMat.onBeforeCompile=shader=>{
   shader.uniforms.sfPhase=flow;shader.uniforms.sfActive=active;
   shader.vertexShader='varying float sfT;\n'+shader.vertexShader.replace('#include <uv_vertex>','#include <uv_vertex>\n sfT=uv.x;');
   shader.fragmentShader='varying float sfT; uniform float sfPhase; uniform float sfActive;\n'+shader.fragmentShader.replace('#include <emissivemap_fragment>',`#include <emissivemap_fragment>
    float sfWave=fract(sfT*3.1-sfPhase);
    float sfPulse=smoothstep(.22,.85,sfWave)*(1.0-smoothstep(.85,1.0,sfWave));
    totalEmissiveRadiance+=vec3(.035,1.,.61)*sfActive*(.09+sfPulse*1.95);`);
 };
 const cord=new T.Mesh(new T.BufferGeometry(),cableMat);scene.add(cord);
 const start=outlet.clone(),lead=V(0,-.016,-.14),control0=start.clone().add(lead);
 const end=V(),endDir=V(),low=V(),bend=V(),line=new T.CatmullRomCurve3([start,control0,V(),low,bend,V(),end],false,'centripetal');
 let oldGrip=-1;
 function moveGrip(f){
  // First clear the cradle, then align with the inclined socket before insertion.
  const approach=ease(f,.04,.73),seat=ease(f,.73,1);
  plug.position.copy(dock).lerp(plugTip,approach).addScaledVector(n,approach*(.245-.245*seat));
  plug.position.z-=Math.sin(approach*Math.PI)*.254;
  plug.position.y+=Math.sin(approach*Math.PI)*.118;
  plug.quaternion.copy(dockQ).slerp(chargeQ,ease(f,.035,.66));
  plug.updateMatrixWorld(true);
  end.copy(cableAnchor).applyMatrix4(neck.matrixWorld);endDir.set(0,0,1).transformDirection(neck.matrixWorld);
  const reach=clamp((end.x-start.x)/.49,0,1);
  line.points[2].set(start.x+.012,.66,2.115+post.position.z);
  low.set((start.x+end.x)/2,.28+reach*.056,1.91+post.position.z);
  bend.set(end.x-.104,.43+clamp(end.y-.91,-.1,.4)*.50,1.785+post.position.z);
  line.points[5].copy(end).addScaledVector(endDir,.105);
  line.updateArcLengths();
  const next=new T.TubeGeometry(line,56,.0185,10,false);
  cord.geometry.dispose();cord.geometry=next;oldGrip=f;
 }
 let t=0,last=0,target=0,charge=false,clock=0,prevGoal=0;
 function set(data,immediate=false){
  charge=data.charging===true;
  target=(data.plugged===true||charge)?1:data.chargePort===true?.34:0;
  if(immediate)t=target;
  if(target!==prevGoal)last=0;
  prevGoal=target;
 }
 function update(now,reduce){
  const dt=last?Math.min(.075,Math.max(0,(now-last)/1000)):0;last=now;
  const delta=target-t;
  t=reduce?target:t+Math.sign(delta)*Math.min(Math.abs(delta),dt/(delta>0?2.45:2));
  fit.lift(ease(t,.005,.326));
  const f=clamp((t-.34)/.66,0,1);
  const connected=(target>.34||t>.34);
  cord.visible=plug.visible=post.visible=connected;
  if(connected&&f!==oldGrip)moveGrip(f);
  const live=charge&&t>=.99999,unplugged=t<=.34;
  if(live&&!reduce)clock=(clock+dt*1.16)%1;
  flow.value=clock;active.value=live?(reduce?.37:1):0;
  lamp.color.set(live?0x4bffd0:unplugged?0xa9d0ff:0x729cff);
  lamp.emissive.set(live?0x28ffbb:unplugged?0x36557c:0x2765bf);
  lamp.emissiveIntensity=live?1.8:1;
  for(const light of [lampRing,strip]){
    light.color.copy(lamp.color);light.emissive.copy(lamp.emissive);
    light.emissiveIntensity=live?(reduce?1.3:1.75+.48*Math.sin(clock*2*Math.PI)):t>.985?.56:.19;
  }
  return {moving:Math.abs(t-target)>1e-5,flow:live&&!reduce,station:connected};
 }
 function replay(){if(target===0)return false;last=0;t=0;oldGrip=-1;return true}
 function relocate(frame){
   fit.mount(frame);
   // The station lives on the floor, aft of this car's inlet. Translate
   // the cradle and every curve anchor together, including during replay.
   // Provide at least 66 cm lateral clearance to the post centre.
   post.position.set(Math.min(0,port.position.x-.66+1.47),0,port.position.z+.584-2.38);
   start.copy(outlet).add(post.position);control0.copy(start).add(lead);
   dock.copy(dockOrigin).add(post.position);
   chargeQ.copy(port.quaternion);
   plug.scale.copy(port.scale);
   oldGrip=-1;
 }
 relocate();
 return {set,update,replay,relocate,...fit,plug,cord,post,plugTip};
}
