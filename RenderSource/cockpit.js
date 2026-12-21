// Orthographic climate inspection. The base is the same live mesh used by the
// studio. This small, roof-shaped insert only replaces the view THROUGH the
// roof, so the real glazing edges, mirror joints and paint remain untouched.
import * as T from 'three';
import {anchors as A,cabinPlan,cabinFrame} from './cabinLayout.js';

function deck(plan,rightHand,trim,edition,accent){
 const {front:f,waist:m,back:b,classic,truck,cluster,ambient}=plan;
 const canvas=document.createElement('canvas');
 canvas.width=832;canvas.height=1248;
 const c=canvas.getContext('2d');
 c.scale(2.6,2.6);c.translate(160,220);
 const ramp=(x,y,X,Y,...colors)=>{
  const grad=c.createLinearGradient(x,y,X,Y);
  colors.forEach((v,i)=>grad.addColorStop(i/(colors.length-1),v));return grad;
 };
 function path(fill,edge,width=1){
  if(fill){c.fillStyle=fill;c.fill()}
  if(edge){c.strokeStyle=edge;c.lineWidth=width;c.stroke()}
 }
 function box(x,z,w,h,r,fill,edge,width){
  c.beginPath();c.roundRect(x,z,w,h,r);path(fill,edge,width);
 }
 function circle(x,y,r,fill,edge,width){
  c.beginPath();c.arc(x,y,r,0,Math.PI*2);path(fill,edge,width);
 }
 function edge(x,z,X,Z,bend,stroke,width){
  c.beginPath();c.moveTo(x,z);c.quadraticCurveTo((x+X)/2,bend,X,Z);
  path(null,stroke,width);
 }
 const black='#080b10',chrome=trim?'#49515a':'#a7acb4';
 // The base and everything drawn on top stay within the aperture. The first
 // part of the factory windscreen and the backlight are left completely clear.
 c.beginPath();c.moveTo(-f,-149);
 c.quadraticCurveTo(0,truck?-167:-203,f,-149);
 for(const side of [1,-1]){
   c.save();c.scale(side,1);
   if(side<0){
    c.bezierCurveTo(b+3,131,m+1,19,m+3,-2);
    c.quadraticCurveTo(m+6,-89,f,-149);
   }else{
    c.quadraticCurveTo(m+6,-89,m+3,-2);
    c.bezierCurveTo(m+1,19,b+3,131,b-1,199);
    c.quadraticCurveTo(b-2,209,b-16,210);
    c.quadraticCurveTo(0,223,-b+16,210);
    c.quadraticCurveTo(-b+2,209,-b+1,199);
   }
   c.restore();
 }
 c.closePath();path(ramp(-f,0,f,0,'#1c212a','#090c11','#1c252e','#090e12','#15181d'),'#151922',3.3);
 c.save();c.clip();path(null,'#57616a',2);
 c.shadowColor='#000d';c.shadowBlur=27;
 for(const side of [-1,1]){
  c.save();c.scale(side,1);
  // Door pads taper with the roof rails. Two soft contact shadows beneath the seats.
  for(const [x,z,r,h] of [[A.frontX,A.frontZ,84,108],[A.rearX,A.rearZ,73,102]]){
   box(x-r/2,z-h/2+6,r,h,18,'#06070a');
  }
  c.shadowBlur=0;
  c.beginPath();c.moveTo(f,-140);c.quadraticCurveTo(m-15,-55,b-8,207);
  c.lineTo(b+7,213);c.lineTo(f+18,-154);c.closePath();
  path(ramp(m-14,0,m+6,0,'#181d25','#39414b','#141821','#090b0f'),'#151a20');
  for(const [x,z,h] of [[m+3,-84,54],[b-3,58,33]]){
   c.save();c.translate(x,z);c.rotate(.057);
   box(-4,0,8,h,3,ramp(-4,0,4,0,'#222631','#5a6067','#171b20'));
   box(-3,4,6,14,2,'#141921','#56606a',.6);
   c.restore();
  }
  c.restore();
 }
 c.shadowBlur=0;
 // Dash with separate vent, fascia, display edge and driver instruments.
 const hand=rightHand?1:-1;
 c.beginPath();c.moveTo(-f-1,-145);c.quadraticCurveTo(0,truck?-175:-203,f+1,-145);
 c.lineTo(f-6,-103);c.quadraticCurveTo(0,-129,-f+6,-103);c.closePath();
 path(ramp(0,-163,0,-103,'#0c1016','#424955','#2a3039','#090d13','#303743','#05070b'));
 edge(-f,-128,f,-128,-155,black,7);
 edge(-f,-131,f,-131,-158,'#6e7581',1.25);
 edge(-f,-117,f,-117,-141,classic&&!trim?'#856450':chrome,5.2);
 if(ambient)edge(-f,-114,f,-114,-138,accent,1.9);
 if(cluster){
  const u=A.frontX*hand;
  box(u-31,-139,62,18,8,ramp(0,-139,0,-121,'#616978','#11151e','#080c10'));
  box(u-21,-129,42,6,3,'#05080b','#3e4853',.9);
 }
 const display=classic?18:32;
 box(-display,-127,display*2,classic?21:10,3,ramp(0,-127,0,-117,'#83919f','#2a313c','#04070e'),'#232630');
 box(-display+2,-123,display*2-4,4,1,'#0a111d','#45505c',.75);
 // Console, charging mat, cupholders, storage and rear vents.
 box(-23,-101,46,170,11,ramp(-23,0,23,0,'#5e6773','#191d25','#2d333d','#21262e','#505765'),black,2.3);
 box(-19,-91,38,51,5,ramp(0,-91,0,-40,'#080b10','#232730','#10151d'),'#464d58',1.1);
 box(-1,-88,2,46,1,'#3f4650');
 box(-19,-32,38,34,4,'#0f131a','#454851');
 for(const x of [-9,9])circle(x,-15,8.5,black,'#575e6a',1.2);
 box(-19,5,38,54,6,ramp(-19,0,19,3,'#191a23','#494d56','#2b323a','#171d26'),'#080b10');
 box(-16,7,32,49,5,null,'#808594',.6);
 for(let i=0;i<3;i++)box(-15,60+i*2.7,30,1.5,.7,'#090d10');
 // Wheel or yoke, independent of the side of the steering rack.
 c.save();c.translate(hand*A.frontX,A.wheelZ);
 c.scale(1,.79);
 const rim=ramp(-28,-20,25,32,'#767f89','#161b21','#545d68','#0b0e14');
 c.shadowBlur=12;c.shadowColor='#000c';c.shadowOffsetY=11;
 const yoke=truck||edition==='plaid';
 function outline(color,size){
  c.beginPath();
  if(yoke){c.moveTo(-27,-17);c.bezierCurveTo(-25,29,-27,23,0,23);c.bezierCurveTo(27,23,25,29,27,-17)}
  else c.arc(0,0,27,0,Math.PI*2);
  path(null,color,size);
 }
 c.lineCap='round';outline('#050609',9.4);c.shadowBlur=0;c.shadowOffsetY=0;outline(rim,6.6);
 box(-26,-6,52,10,4,'#1e232b',chrome,1.2);
 if(!yoke)box(-4,5,8,21,3,'#151921',chrome,1.1);
 box(-13,-12,26,24,10,ramp(0,-12,0,12,'#454e5c','#242b33','#191c21'),black,1.2);
 for(const x of [-18,18])circle(x,-2,2.9,'#070a0d','#575f68',.9);
 c.restore();
 // Rail shadow is baked once. No repaint or texture upload on an HVAC tick.
 const v=c.createRadialGradient(0,6,22,0,6,205);
 v.addColorStop(0,'#10192900');v.addColorStop(.8,'#0e121700');v.addColorStop(1,'#01040765');
 c.fillStyle=v;c.fillRect(-155,-208,310,451);c.restore();
 const map=new T.CanvasTexture(canvas);map.colorSpace=T.SRGBColorSpace;
 return map;
}

// Rounded seat shells, raised side bolsters, stitched centre pads and individual
// headrests. Vertex colours bake contact shade into the upholstery. The heat
// response follows the selected zone, without recolouring the saved leather.
function cushion(w,h,rear,performance,center){
 const positions=[],indices=[],tones=[],heat=[];
 function patch(cx,cz,ww,hh,rise,base,type){
  const n=type==='pad'?32:16,offset=positions.length/3, power=type==='head'?3.5:5.1;
  for(let j=0;j<=n;j++)for(let i=0;i<=n;i++){
   const u=2*i/n-1,v=2*j/n-1;
   const uu=Math.abs(u),vv=Math.abs(v);
   const ratio=Math.max(uu,vv)/(Math.pow(uu**power+vv**power,1/power)||1);
   const x=u*ratio,z=v*ratio;
   const edge=Math.max(uu,vv);
   const pad=type==='pad';
   const shoulder=pad&&!center?Math.exp(-((Math.abs(x)-.79)**2)/.022)*(performance?1.26:1):0;
   const crease=pad&&!center?Math.exp(-((Math.abs(x)-.55)**2)/.0019):0;
   const pleat=pad?Math.exp(-((z+.32+.1*x*x)**2)/.003)*Math.exp(-(x**6)/.115):0;
   const hgt=base+rise*(.32+.68*Math.sqrt(Math.max(0,1-edge**4)))+shoulder*8-crease*1.6-pleat*1.4;
   positions.push(cx+x*ww/2*(pad&&!rear?.94-.05*z+.055*z*z:1),hgt,cz+z*hh/2);
   const contact=type==='back'?Math.exp(-(x**4)/.15-((z-.16)**2)/.46):0;
   const shade=(1-.68*edge**4)*(1-.63*crease-.41*pleat)*(.72-.14*z-.14*vv)*(.94-.65*contact);
   tones.push(shade,shade,shade);
   heat.push(pad?Math.exp(-(x**4)/.46-z**4/.88):.01);
   if(i<n&&j<n){
    const p=offset+j*(n+1)+i;
    indices.push(p,p+n+1,p+1,p+1,p+n+1,p+n+2);
   }
  }
 }
 patch(0,-h*.085,w,h*.83,12,2,'pad');
 patch(0,h*.302,w*.996,h*.37,15,12,'back');
 patch(0,h*.34,w*(center?.65:.52),h*(center?.192:.239),10,24,'head');
 const g=new T.BufferGeometry();
 g.setIndex(indices);g.setAttribute('position',new T.Float32BufferAttribute(positions,3));
 g.setAttribute('color',new T.Float32BufferAttribute(tones,3));
 g.setAttribute('heat',new T.Float32BufferAttribute(heat,1));
 g.computeVertexNormals();
 return g;
}

function installation(plan,body,data){
 const group=new T.Group();
 group.name='VoltLaneClimateCutaway';
 group.scale.set(plan.span/1000,plan.span/1000,plan.span*plan.depth/1000);
 group.position.set(0,2.24,plan.center*plan.span/1000);
 const map=deck(plan,data.rightHand===true,data.trim,body.edition,data.accent||'#72d7ce');
 const mat=new T.MeshBasicMaterial({map,transparent:true,alphaTest:.16,toneMapped:false,depthWrite:true});
 const base=new T.Mesh(new T.PlaneGeometry(320,480),mat);
 base.rotation.x=-Math.PI/2;base.position.z=20;
 base.renderOrder=5;group.add(base);
 const seats=[];
 for(let i=0;i<5;i++){
  const back=i>=2, middle=i===3;
  const x=back?(i-3)*A.rearX:(i?1:-1)*A.frontX;
  const z=back?A.rearZ:A.frontZ;
  const heat={value:0};
  const leather=new T.MeshStandardMaterial({roughness:.72,metalness:.015,vertexColors:true,envMapIntensity:.35});
  leather.onBeforeCompile=shader=>{
   shader.uniforms.cabinHeat=heat;
   shader.vertexShader='attribute float heat; varying float zoneHeat;\n'+shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\nzoneHeat=heat;');
   shader.fragmentShader='varying float zoneHeat; uniform float cabinHeat;\n'+shader.fragmentShader.replace('#include <emissivemap_fragment>','#include <emissivemap_fragment>\nfloat warm = clamp(cabinHeat*zoneHeat,0.,1.); diffuseColor.rgb*=1.-.94*warm; totalEmissiveRadiance+=vec3(1.,.105,.012)*cabinHeat*zoneHeat;');
  };
  const w=middle?57:back?Math.min(64,2*(plan.back-2-A.rearX)):Math.min(83,2*(plan.waist-4-A.frontX));
  const seat=new T.Mesh(cushion(w,middle?94:back?99:109,back,body.sport&&!back,middle),leather);
  seat.position.set(x,0,z);group.add(seat);
  seats.push({seat,heat});
 }
 return {group,seats,dispose(){
  group.removeFromParent();map.dispose();
  for(const child of group.children){child.geometry.dispose();child.material.dispose()}
 }};
}

// Independent orthographic camera. No orbit, drawer or widget snapshot state
// is reused for this inspection view. Its world-space front always faces up.
export function makeCockpit(scene){
 const overhead=new T.OrthographicCamera(-1,1,1,-1,.1,30);
 overhead.up.set(0,0,-1);
 let rig,key;
 function prepare(body,data,w,h){
  const plan=cabinPlan(body.id);
  const next=[body.id,body.edition,!!data.rightHand,!!data.trim,data.accent].join(':');
  if(next!==key){
    rig?.dispose();rig=installation(plan,body,data);key=next;
    scene.add(rig.group);
  }
  rig.group.visible=true;
  const levels=data.effects!==false?data.heatLevels:null;
  rig.seats.forEach(({seat,heat},i)=>{
    const tone=seat.material.color.set(data.seats||'#b7b9b9');
    tone.multiplyScalar(.72).addScalar(.009);
    heat.value=T.MathUtils.clamp(levels?.[i]||0,0,3)*.60;
  });
  const a=cabinFrame(plan,w,h,data.cabinZoom);
  overhead.left=-a.width/2;overhead.right=a.width/2;
  overhead.top=a.height/2;overhead.bottom=-a.height/2;
  overhead.position.set(0,10,a.z);overhead.lookAt(0,0,a.z);
  overhead.updateProjectionMatrix();overhead.updateMatrixWorld();
  return overhead;
 }
 return {prepare,hide(){if(rig)rig.group.visible=false},dispose(){rig?.dispose();rig=key=null}};
}
