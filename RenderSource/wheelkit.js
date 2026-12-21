import * as T from 'three';

const TAU=Math.PI*2;
const v=(r,a,z)=>[r*Math.sin(a),r*Math.cos(a),z];
const rgb=(hex,mul=1)=>new T.Color(hex).multiplyScalar(mul);
const between=(n,a,b)=>Number.isInteger(n)&&n>=a&&n<=b;
function decode(input){
 if(!input||typeof input!=='string'||input.length>9600)return null;
 try{
  const {size,depth,bands,studs,covered,shell,straight=false,silverBrake,pattern}=JSON.parse(input);
  if(typeof straight!=='boolean'||(silverBrake!==undefined && typeof silverBrake!=='boolean'))return null;
  if(!between(size,18,22)||!between(depth,0,100)||!Array.isArray(bands)||bands.length<1||bands.length>5)return null;
  let total=0;
  for(const band of bands){
   const {n,finish,lean,z,rows}=band;
   if(!between(n,3,24)||!between(finish,0,1)||!between(lean,-12,12)||!between(z,-10,5) ||
      !Array.isArray(rows)||rows.length!==18)return null;
   let r0=0;
   for(const [r,a,w] of rows){
    if(!between(r,r0+1,1000)||!between(a,-13000,13000)||!between(w,1,1048))return null;
    r0=r;
   }
   total+=n;
  }
  if(total>48)return null;
  if(straight&&(bands.length!==1||covered||shell))return null;
  return {size,depth,bands,straight,silverBrake,pattern,studs:!!studs,covered:!!covered,shell:!!shell};
 }catch{return null}
}

// Batches closed strips with per-vertex linear metal tones. All four
// instances share geometry and material; the input never contains a bitmap.
class Surface {
 constructor(){this.p=[];this.c=[];this.i=[]}
 grid(height,width,point){
  const first=this.p.length/3;
  for(let y=0;y<height;y++)for(let x=0;x<width;x++){
   const [position,color]=point(y,x);
   this.p.push(...position);this.c.push(color.r,color.g,color.b);
   if(y&&x){
    const j=first+y*width+x;
    this.i.push(j-width-1,j-width,j,j-width-1,j,j-1);
   }
  }
 }
 ring(stations,steps=80,dx=0,dy=0){
  this.grid(stations.length,steps+1,(i,j)=>{
   const [r,z,c]=stations[i],p=v(r,TAU*j/steps,z);
   p[0]+=dx;p[1]+=dy;
   return [p,c];
  });
 }
 mesh(name,options){
  const g=new T.BufferGeometry();
  g.setAttribute('position',new T.Float32BufferAttribute(this.p,3));
  g.setAttribute('color',new T.Float32BufferAttribute(this.c,3));
  g.setIndex(this.i);g.computeVertexNormals();g.computeBoundingSphere();
  const mesh=new T.Mesh(g,new T.MeshStandardMaterial({vertexColors:true,side:T.DoubleSide,...options}));
  mesh.name=name;return mesh;
 }
}

function rimGeometry(spec,hex,scale){
 const surface=new Surface(),rubber=new Surface();
 // Parent hubs follow the original tire radius of each scanned body.
 // Compensate in the mesh so a 20" rim stays 20" even on a pickup.
 const R=(spec.size*.0127+.006)/scale;
 const photon=spec.pattern==='photonCover';
 const forged=spec.pattern==='photon';
 const utility=['cyber20','cyberCover','core20'].includes(spec.pattern);
 const main=rgb(hex),dark=rgb(photon?0x121319:spec.covered?0x1e2026:0x30343c),bore=rgb(0x11151c),edge=rgb(hex,1.31);
 main.addScalar(spec.covered?.005:.012);edge.addScalar(spec.covered?.019:.036);
 const dish=.008+spec.depth*.00034;
 const lip=spec.straight?.021:spec.shell?.013:spec.covered?.003:.006;
 // Outer shoulder continues the stock tread at the same rolling radius.
 // Moving from 18 to 20 inches changes sidewall height, not vehicle stance.
 const tyre=rgb(0x1f2025),rimGuard=rgb(0x2a2a2e),black=rgb(0x141519);
 rubber.ring([[R-.002,-.209,black],[R-.001,-.002,tyre],[R+.003,-.002,black],
   [R+.006,.0005,rimGuard],[R+.009,.001,tyre],[R+.011,.001,black],[R+.012,.0017,tyre],
   [R+.016,.0018,tyre],[.293,-.0009,tyre],[.298,-.0017,tyre],[.301,-.001,black],
   [.304,-.001,tyre],[.305,-.006,black],[.306,-.23,black],[R-.002,-.209,black]],96);
 surface.ring([[R-lip-.013,-.225,bore],[R-lip-.009,-.15,dark],[R-lip-.008,-.019,dark],
   [R-lip-.004,-.007,main],[R-lip,-.002,main],[R-lip+.0008,.0006,edge],
   [R-.002,.0016,edge],[R,.0003,main],[R+.001,-.003,dark],[R+.001,-.206,bore]],96);
 if(spec.straight)surface.ring([[R-.021,.0011,main],[R-.017,.0018,main],[R-.009,.0018,main],
   [R-.006,.0025,dark],[R-.005,.0032,main],[R-.003,.004,edge],[R-.001,.0035,edge],[R,.0003,main]],112);
 for(const band of spec.bands){
  const {n,finish,lean,z,rows}=band;
  const front=finish?dark:main;
  const tint=m=>front.clone().multiplyScalar(m);
  const tones=(spec.straight?[.24,.4,.72,1.17,1.48,.78,1.04,1.07,1.04,.78,1.48,1.17,.72,.4,.24,.24]:
    [.24,.47,.86,1.34,1.06,1.01,1,.95,.89,1.23,.65,.31,.2,.24]).map(tint);
  for(let k=0;k<n;k++){
   const base=k*TAU/n;
   surface.grid(rows.length,tones.length,(i,j)=>{
    const [rad,mid,half]=rows[i],r=rad*R*.001,a=base+mid*.001,h=half*.001;
    const t=i/(rows.length-1);
    const step=Math.min(.32,.0025/(r*h));
    const u=spec.straight?[-1,-1,-.94,-.77,-.73,-.69,-.61,0,.61,.69,.73,.77,.94,1,1,-1][j]:
        [-1,-1,-1+step*.25,-1+step,-.67,-.32,0,.32,.67,1-step,1-step*.25,1,1,-1][j];
    const y=spec.straight?[-.035,-.017,-.011,-.0002,.0013,.0009,.0008,.0009,.0008,.0009,.0013,-.0002,-.011,-.017,-.035,-.035][j]:
        [-.021,-.006,-.0025,0,.0007,.00155,.0017,.00125,.00065,0,-.0025,-.006,-.021,-.021][j];
    const uRad=spec.covered?Math.max(0,(rad-145)/855):t;
    const camber=(utility?.0005:.0032)*Math.sin(Math.PI*uRad);
    const height=z*.001-dish*Math.pow(1-uRad,2.4)+camber+.001;
    const twist=(1-u*lean*.08)*.002*Math.sin(Math.PI*t)-Math.abs(lean)*.0004*(1+u*Math.sign(lean))*.8;
    return [v(r,a+h*u,height+twist+y),tones[j]];
   });
  }
 }
 // Recessed hub and socket seats, plus an outer pocket row on the Warp.
 const hub=spec.straight?.076:spec.covered?.043:spec.shell?.082:.066,cap=photon?.033:spec.covered?.03:.024;
 const z=-dish+.003;
 surface.ring([[cap-.004,z,main],[cap+.001,z+.001,edge],[cap+.005,z-.001,main],
   [hub-.008,z,main],[hub-.002,z+.001,main],[hub,z-.002,main],
   [hub+.002,z-.016,dark],[hub-.006,-.089,bore]],64);
 surface.ring([[0,z+.003,dark],[cap-.006,z+.003,dark],[cap-.003,z+.002,dark],
   [cap-.002,z+.001,edge],[cap-.001,z+.001,main],[cap,z-.002,bore]],48);
 if(!spec.covered){
  const count=utility?6:5;
  for(let k=0;k<count;k++){
   const offset=spec.straight&&spec.bands[0].n===5?spec.bands[0].rows[0][1]*.001:0;
   const a=TAU*(k+.5)/count+offset,spacing=spec.straight?.051:.046,x=Math.sin(a)*spacing,y=Math.cos(a)*spacing;
   const nut=spec.straight||forged?rgb(0xd6d7da):main;
   surface.ring([[0,z+.0025,bore],[.008,z+.0025,bore],[.010,z+.0032,main],[.012,z+.003,edge],[.014,z-.001,main]],20,x,y);
   surface.ring([[0,z+.004,nut],[.005,z+.004,nut],[.007,z+.0034,nut],[.007,z+.002,bore]],6,x,y);
  }
 }
 if(spec.studs)for(let k=0;k<10;k++){
  const a=TAU*(k+.22)/10;
  surface.ring([[0,-.012,bore],[.005,-.012,bore],[.007,-.009,main],[.011,-.014,dark]],12,Math.sin(a)*(R-.019),Math.cos(a)*(R-.019));
 }
 const metal=surface.mesh("VoltLaneRim",{metalness:spec.straight?.49:.71,roughness:spec.straight?.41:.27,envMapIntensity:1.04});
 const tyreMesh=rubber.mesh("VoltLaneShoulder",{metalness:.02,roughness:.79});
 return [metal,tyreMesh];
}

// The swept front face attenuates temporally aliased spokes at high RPM.
// It has no texture or dependency on the user's picture. Actual meshes
// continue rotating at the measured speed underneath this exposure layer.
function swept(size,hex,covered,scale){
 const r=(size*.0127-.001)/scale,metal=rgb(hex,.71),cavity=rgb(0x31343b);
 const mix=f=>cavity.clone().lerp(metal,covered?.81:f);
 const face=new Surface();
 face.ring([[.025,.011,mix(.37)],[.034,.011,mix(.62)],[.054,.011,mix(.76)],
   [.058,.011,mix(.45)],[.062,.011,mix(.39)],[r*.50,.011,mix(.29)],[r*.72,.011,mix(.32)],
   [r*.9,.011,mix(.46)],[r,.011,mix(.64)]],80);
 const mask=face.mesh("VoltLaneExposure",{metalness:.55,roughness:.4,side:T.FrontSide,transparent:true,opacity:0,depthWrite:false});
 mask.visible=false;mask.renderOrder=1;return mask;
}

export function makeWheelKit(scene,model,axles) {
 const originals=[],brakes=[],finishes=new Map();
 const record=o=>{
  if(o.isMesh&&/^wheels(?:001)?_/.test(o.name)&&!/_wheels[34]_/.test(o.name))originals.push([o,o.visible]);
  if(o.isMesh&&/^hub_/.test(o.name))brakes.push([o,o.material]);
 };
 model.traverse(record);
 for(const {pivot} of axles)pivot.traverse(record);
 const caps=originals.filter(([part])=>part.name.includes('_movsteer_')).map(([part])=>({part,scale:part.scale.x,material:part.material}));
 const emblem=new T.MeshStandardMaterial({color:0xc2c5ca,metalness:.73,roughness:.27,side:T.DoubleSide});
 const mounts=[];
 for(const {pivot,radius} of axles)for(const side of [-1,1]){
  const fixed=new T.Group();
  fixed.name="VoltLaneCaliperMount";
  fixed.position.copy(pivot.position);fixed.position.x+=side*.956;fixed.rotation.y=side*Math.PI/2;scene.add(fixed);
  const seat=new T.Group();
  seat.name="VoltLaneWheelMount";seat.position.x=side*.956;seat.rotation.y=side*Math.PI/2;pivot.add(seat);
  mounts.push({seat,fixed,radius});
 }
 let key=null,shared=[],exposures=[],density=10;
 // Preserve fixed discs, lettering, relief and occlusion from the atlas.
 // The finish is a uniform; dragging a colour control must not rebuild
 // four rims or compile a different shader for every picker value.
 const tint={value:new T.Color()};
 function caliperMaterial(source){
   if(finishes.has(source))return finishes.get(source);
   const m=source.clone();
   m.onBeforeCompile=shader=>{
     shader.uniforms.vlCaliper=tint;
     shader.fragmentShader='uniform vec3 vlCaliper;\n'+shader.fragmentShader.replace('#include <map_fragment>',[
       '#include <map_fragment>',
       'float redPaint=smoothstep(.02,.13,diffuseColor.r-max(diffuseColor.g,diffuseColor.b));',
       'diffuseColor.rgb=mix(diffuseColor.rgb,vlCaliper*(.30+.68*diffuseColor.r),redPaint);'
     ].join('\n'));
   };
   m.customProgramCacheKey=()=> 'voltlane-caliper-3';
   finishes.set(source,m);return m;
 }
 function finishBrakes(o){
   const auto=o.series?stockBrake(o):decode(o.wheel)?.silverBrake?'#DCE0E5':null;
   const selected=/^#[0-9a-f]{6}$/i.test(o.calipers)?o.calipers:auto;
   if(selected)tint.value.set(selected);
   for(const [part,source] of brakes)part.material=selected?caliperMaterial(source):source;
 }
 function clear(){
  for(const {seat,fixed} of mounts){seat.clear();fixed.clear()}
  for(const item of shared){item.material.dispose();item.geometry.dispose()}
  shared=[];exposures=[];key=null;
  for(const [part,visible] of originals)part.visible=visible;
  for(const [part,source] of brakes)part.material=source;
  for(const {part,scale,material} of caps){part.scale.x=scale;part.material=material}
 }
 function style(o){
  const hex=/^#[0-9a-f]{6}$/i.test(o.rims)?o.rims:'#a3abb3';
  const scale=mounts[0]?.seat.parent.scale.y||1;
  const next=[o.series,o.edition,scale,hex,typeof o.wheel==='string'?o.wheel:''].join('|');
  if(next===key){finishBrakes(o);return}
  const design=decode(o.wheel);
  clear();key=next;
  if(design)for(const [part] of originals)part.visible=false;
  finishBrakes(o);
  const meshes=design?rimGeometry(design,hex,scale):[];
  // The actual fixed callipers and brake rotors already belong to this
  // model. Preserve its paired raised centre emblems at the new cap depth.
  if(design)for(const {part} of caps) {
   part.visible=true;
   part.scale.x=.956-.008-design.depth*.00034+.0076;
   part.material=emblem;
  }
  const blur=swept(design?.size||20,hex,design?.covered,design?scale:1);
  shared=[...meshes,blur];
  density=design?Math.min(24,design.bands.reduce((a,b)=>a+(b.finish?0:b.n),0)||10):10;
  for(const {seat,fixed} of mounts){
   for(const mesh of meshes)seat.add(mesh.clone());

   const copy=blur.clone();seat.add(copy);exposures.push(copy);
  }
 }
 function blur(velocity,seconds) {
  const hz=clampFrame(seconds);
  const cycles=Math.abs(velocity)*density/(TAU*(mounts[0]?.radius||.334))*hz;
  const alpha=T.MathUtils.smoothstep(cycles,.25,1.42)*.88;
  if(exposures.length)exposures[0].material.opacity=alpha;
  for(const item of exposures)item.visible=alpha>.001;
 }
 return {style,blur,clear,mounts,dispose(){clear();emblem.dispose();for(const m of finishes.values())m.dispose();finishes.clear()}};
}
function clampFrame(dt){return Number.isFinite(dt)?Math.min(.075,Math.max(1/120,dt)):1/60}

// Keep the original painted atlas on trims supplied with red calipers.
export function stockBrake({series,edition}){
 return series==='truck'||!['performance','plaid'].includes(edition)?'#DCE0E5':null;
}
