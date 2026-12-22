// Orthographic climate inspection. The base is the same live mesh used by the
// studio. This small, roof-shaped insert only replaces the view THROUGH the
// roof, so the real glazing edges, mirror joints and paint remain untouched.
import * as T from 'three';
import {seatCutaway} from './seatSurfaces.js';
import {anchors as A,cabinPlan,cabinFrame} from './cabinLayout.js';

export function cabinFinish(body,data){
 const three=body.id==='classic3',early=(three||body.id==='originalY')&&(data.earlyConsole??three);
 const paint=new T.Color(data.seats||'#c0c0b9');
 const bright=paint.r*.2126+paint.g*.7152+paint.b*.0722>.53;
 const tint=k=>'#'+paint.clone().multiplyScalar(k).getHexString();
 const heritage=body.id==='noseS'||body.id==='classicS'||body.id==='classicX';
 const modern=body.id==='highland'||body.fresh;
 const carbon=body.edition==='plaid'||body.sport&&modern;
 const fascia=carbon?'#383d43':bright?tint(.81):heritage?'#664930':modern?'#41454c':body.truck?'#69717e':'#966a46';
 return {early,heritage,modern,carbon,bright,fascia,top:tint(.69),edge:tint(.24),core:tint(.44),dark:tint(.12),
   wheel:body.truck||body.edition==='plaid'?'yoke':modern?'flat':'round'};
}
function deck(plan,body,data){
 const {rightHand,accent='#72d7ce'}=data;
 const {early,heritage,modern,carbon,bright,fascia,top,edge:padEdge,core,dark,wheel}=cabinFinish(body,data);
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
 const black='#080b10',chrome=carbon?'#636b74':early||classic?'#c5c8cb':'#828a93';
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
  // Match both leather inserts to the saved interior rather than the window trim.
  for(const [x,z,h,tilt] of [[m-5,-109,130,.036],[b-3,26,141,.047]]){
   c.save();c.translate(x,z);c.rotate(tilt);
   const w=modern?11:early?10:12;
   box(-w*.6,0,w+8,h,5,ramp(-w*.6,0,w,0,'#090d13','#303743','#161920','#080b10'),'#090c0e');
   c.beginPath();c.moveTo(-1,4);c.quadraticCurveTo(-w*.62,h*.44,-1,h-9);
   c.quadraticCurveTo(1,h-1,w*.7,h-8);c.lineTo(w+3,4);c.closePath();
   path(ramp(-6,0,9,0,dark,core,top,padEdge),dark,.7);
   if(ambient)edge(6,5,6,h-10,h*.47,accent,1);
   c.translate(0,h*.32);
   box(-3,-8,8,35,3,ramp(-4,0,5,0,'#252932','#101319','#5e6267','#14181d'));
   box(-2,-6,5,12,2,'#141921','#56606a',.6);
   box(-1,-5,2,5,.9,chrome);
   box(-3,28,8,7,1.8,padEdge);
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
 edge(-f,-117,f,-117,-141,fascia,modern?7.2:early?6.6:5.7);
 edge(-f,-121,f,-121,-145,'#dbedff42',.95);
 if(!bright&&!carbon&&!modern&&!truck){
   for(let i=0;i<5;i++)edge(-f,-119+i,f,-119+i,-143+i+(i%3)*.65,'#35210d45',.45);
 }
 if(carbon)for(let i=-f;i<=f;i+=3){
   const z=-129+12*i*i/(f*f);
   edge(i-1,z+2,i+1,z-2,z,'#151921a0',1);
 }
 if(ambient)edge(-f,-114,f,-114,-138,accent,1.9);
 if(cluster){
  const u=A.frontX*hand;
  box(u-31,-139,62,18,8,ramp(0,-139,0,-121,'#616978','#11151e','#080c10'));
  box(u-21,-129,42,6,3,'#05080b','#3e4853',.9);
 }
 const display=heritage?20:truck?39:cluster?36:33;
 c.save();
 if(cluster&&!heritage){c.translate(-hand*4,0);c.rotate(hand*.035)}
 const topScreen=heritage?-135:-128;
 box(-display,topScreen,display*2,heritage?29:9,2.4,ramp(0,topScreen,0,-109,'#9aa5b2','#1b2028','#04070e'),'#232630');
 box(-display+1,topScreen+2,display*2-2,heritage?22:5,1.6,'#090e15','#475263',.65);
 if(heritage){
  box(-display+3,topScreen+4,display+8,17,1,'#21313e');
  edge(-14,-117,-3,-130,-124,'#679999',.9);
  for(let i=0;i<4;i++)circle(display-6,topScreen+6+i*4,.7,'#8796a2');
 }
 c.restore();
 // Split-lid piano black, sliding matte console, or the wider S/X tray.
 const wide=cluster||truck;
 const rail=wide?23.6:early?21.8:22.3;
 c.shadowBlur=12;c.shadowColor='#000d';c.shadowOffsetY=3;
 box(-rail,-104,rail*2,173,wide?10:7,ramp(-rail,0,rail,0,'#181d25','#454b54','#1b2027','#1b2027','#353943','#090d15'),black,1.6);
 c.shadowBlur=0;c.shadowOffsetY=0;
 const iw=rail-3;
 const gloss=ramp(-16,-104,17,-23,'#0c1016','#444953','#1c2028','#0a0d11','#141820','#282c34');
 box(-iw,-101,iw*2,105,4,early?gloss:'#1f232a',early?'#838893':'#363b41',.75);
 if(early){
   box(-iw,-100,iw*2,29,3,gloss);
   edge(-iw,-70,iw,-70,-69,'#030507',1.8);
   edge(-iw,-68.5,iw,-68.5,-68,'#595d66',.8);
   box(-8,-66,16,.8,.4,'#95999e');
 }else{
   box(-iw+1,-99,iw*2-2,37,2,ramp(0,-99,0,-62,'#10151d','#2d333d','#15181d'),'#424953',.7);
   if(!heritage)box(-.85,-98,1.7,36,.8,'#565d64');
   box(-iw,-60,iw*2,28,2,ramp(0,-60,0,-32,'#353841','#1e2229'));
   box(-iw+1,-36,iw*2-2,2,1,chrome);
 }
 if(body.id!=='noseS'){
   for(const x of [-9,9]){
    circle(x,-15,8.85,'#0a0c11',early?'#777e85':'#383e47',.8);
    circle(x,-15,7.2,ramp(0,-21,0,-9,'#050609','#1b1f26'));
   }
 }
 const arm=wide||modern;
 const padding=arm?ramp(-iw,0,iw,0,dark,core,top,core,dark):ramp(-iw,0,iw,0,'#10141c','#313741','#3a414b','#272e36','#111720');
 box(-iw,1,iw*2,57,6,padding,black,1);
 box(-iw+2.25,4,iw*2-4.5,51.25,4,null,arm?padEdge:'#777e88',.55);
 if(heritage)box(-.55,1,1.1,56,.5,'#14161b');
 if(ambient||truck)box(-16,60,32,5,2,'#080d12','#4b535c',1);
 else for(let i=0;i<3;i++)box(-15,59+i*2.7,30,1.5,.7,'#090d10');
 // Wheel or yoke, independent of the side of the steering rack.
 c.save();c.translate(hand*A.frontX,A.wheelZ);
 c.scale(1,.79);
 const rim=ramp(-28,-20,25,32,'#767f89','#161b21','#545d68','#0b0e14');
 c.shadowBlur=12;c.shadowColor='#000c';c.shadowOffsetY=11;
 const yoke=wheel==='yoke';
 function outline(color,size){
  c.beginPath();
  if(yoke){c.moveTo(-27,-17);c.bezierCurveTo(-25,29,-27,23,0,23);c.bezierCurveTo(27,23,25,29,27,-17)}
  else if(wheel==='flat'){
    c.arc(0,0,27,2.28,7.14);c.lineTo(-17.5,20.5);c.closePath();
  }else c.arc(0,0,27,0,Math.PI*2);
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

// Position is in the actual seat mesh. Shading follows the upholstery
// surface and stitches are filtered at the current pixel size. A soft
// transition across the bench keeps the heat field independent of triangle
// boundaries, even on a model with a single rear cushion.
const leatherFragment=`
varying vec3 vlPad;
varying float zoneHeat;
uniform float cabinHeat;
uniform vec3 vlBench;
uniform vec4 vlFit;
uniform float vlVentilated;
float vlLine(float d, float px) {
 return (1.-smoothstep(.15,.55+px,abs(d)))*min(1.,.66/px);
}`;
const finishFragment=`
#include <emissivemap_fragment>
float rear=vlFit.x;
float padX=vlPad.x+vlFit.y;
float seatDistance=padX-clamp(floor(padX/61.+.5),-1.,1.)*61.;
float localX=mix(padX,seatDistance,rear);
float u=abs(localX)/vlFit.z;
float t=vlPad.z/(65.-8.*rear);
float px=max(.01,length(fwidth(vlPad.xz)));
float onPad=1.-smoothstep(8.,22.,vlPad.y);
float edge=1.-smoothstep(.69,1.08,u);
float crease=abs(localX)-vlFit.z*(.57+.065*t*t-.06*vlFit.w);
float stitches=vlLine(crease,px)*onPad;
float high=vlLine(crease-1.1,px)*onPad;
float grip=exp(-pow(abs(crease/7.),2.));
float roll=1.-.52*grip-.34*(1.-edge);
float hem=vlLine((t+.33-.04*u*u)*58.,px)*(1.-smoothstep(.43,.58,u));
float base=mix(.85,.51,smoothstep(-.4,.53,t))+.095*(1.-u);
float contact=1.-.39*exp(-abs(t-.36)*8.);
float side=mix(.84,1.,smoothstep(.06,.68,abs(normal.z)));
float shade=mix(side*(.72+.22*edge),roll*base*contact,onPad);
float punch=length(fract(vlPad.xz/2.1)-vec2(.5));
float pores=(1.-smoothstep(.045,.23,punch))*(1.-smoothstep(.22,.72,px))*vlVentilated*onPad;
diffuseColor.rgb*=max(.07,shade)*(1.-.49*stitches+.22*high-.33*hem-.17*pores);
float heatLeft=mix(vlBench.x,vlBench.y,smoothstep(-43.,-18.,padX));
float power=mix(cabinHeat,mix(heatLeft,vlBench.z,smoothstep(18.,43.,padX)),rear);
float level=power*zoneHeat*(.25+.75*edge)*(.82+.18*shade);
float warmth=clamp(level,0.,1.);
diffuseColor.rgb*=1.-.92*warmth;
totalEmissiveRadiance+=vec3(1.,.094,.009)*level;
`;

function installation(plan,body,data,model){
 const native=seatCutaway(model,body,plan);
 if(!native)throw new Error("Missing vehicle upholstery: "+body.id);
 const group=new T.Group();
 group.name='VoltLaneClimateCutaway';
 group.scale.set(plan.span/1000,plan.span/1000,plan.span*plan.depth/1000);
 group.position.set(0,2.24,plan.center*plan.span/1000);
 let finish;
 const mat=new T.MeshBasicMaterial({transparent:true,alphaTest:.16,toneMapped:false,depthWrite:true});
 const base=new T.Mesh(new T.PlaneGeometry(320,480),mat);
 base.rotation.x=-Math.PI/2;base.position.z=20;
 base.renderOrder=5;group.add(base);
 const seats=[],bench={value:new T.Vector3()};
 for(let i=0;i<5;i++){
  const back=i>=2;
  const x=back?(i-3)*A.rearX:(i?1:-1)*A.frontX;
  const z=back?A.rearZ:A.frontZ;
  const heat={value:0};
  const leather=new T.MeshStandardMaterial({roughness:.72,metalness:.015,vertexColors:true,envMapIntensity:.35,side:T.DoubleSide});
  const fit={value:new T.Vector4(+back,back?x:0,back?32:Math.min(body.sport?45:44,plan.waist-A.frontX-4),+body.sport)};
  const ventilated={value:+(body.id==='highland'||body.fresh||plan.cluster||body.truck)};
  leather.onBeforeCompile=shader=>{
   Object.assign(shader.uniforms,{cabinHeat:heat,vlBench:bench,vlFit:fit,vlVentilated:ventilated});
   shader.vertexShader='attribute float heat; varying float zoneHeat; varying vec3 vlPad;\n'+shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\nzoneHeat=heat; vlPad=position;');
   shader.fragmentShader=leatherFragment+'\n'+shader.fragmentShader.replace('#include <emissivemap_fragment>',finishFragment);
  };
  const seat=new T.Mesh(native[i],leather);
  seat.position.set(x,0,z);group.add(seat);
  seats.push({seat,heat});
 }
 return {group,seats,bench,update(next){
  const key=[!!next.rightHand,next.earlyConsole,next.seats,next.accent].join(':');
  if(finish===key)return;
  finish=key;
  const previous=mat.map;
  mat.map=deck(plan,body,next);
  if(!previous)mat.needsUpdate=true;
  previous?.dispose();
 },dispose(){
  group.removeFromParent();mat.map?.dispose();
  for(const child of group.children){child.geometry.dispose();child.material.dispose()}
 }};
}

// Independent orthographic camera. No orbit, drawer or widget snapshot state
// is reused for this inspection view. Its world-space front always faces up.
export function makeCockpit(scene,model){
 const overhead=new T.OrthographicCamera(-1,1,1,-1,.1,30);
 overhead.up.set(0,0,-1);
 let rig,key;
 function prepare(body,data,w,h){
  const plan=cabinPlan(body.id);
  const next=[body.id,body.edition].join(':');
  if(next!==key){
    rig?.dispose();rig=installation(plan,body,data,model);key=next;
    scene.add(rig.group);
  }
  rig.update(data);
  rig.group.visible=true;
  const levels=data.effects!==false?data.heatLevels:null;
  rig.seats.forEach(({seat,heat},i)=>{
    seat.material.color.set(data.seats||'#c0c0b9');
    heat.value=T.MathUtils.clamp(levels?.[i]||0,0,3)*.60;
    if(i>1)rig.bench.value.setComponent(i-2,heat.value);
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
