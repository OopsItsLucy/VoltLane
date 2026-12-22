import {makeCockpit} from './cockpit.js';
import {studio,makeShadow} from './photometry.js';
import {sleigh} from './winter.js';
import {coachworks} from './coach.js';
import {finishContact} from './shell.js';
import {mirrorTarget,neutralMirrors} from './mirrors.js';
import {lightEvents} from './feedback.js';
import {shieldSignals} from './signals.js';
import {makeDrive} from './driving.js';
import * as T from 'three';
import {tiltDelta,idleOrbit,returnEase} from './orbit.js';
import {startup} from './startup.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';
import { Reflector } from 'three/addons/objects/Reflector.js';
import {addSpoiler,makeCharging} from './body.js';
import {frame as framing,stationShift} from './framing.js';
import {attachDetails,attachCabin} from './effects.js';
import {makePoints,makeTireLabels} from './points.js';
import car from './tesla-model-3-2018.glb';
const clamp=T.MathUtils.clamp;
function tuneCar(model){
 let bounds=new T.Box3().setFromObject(model,true),scale=4.694/(bounds.max.z-bounds.min.z);
 model.scale.multiplyScalar(scale);const center=bounds.getCenter(new T.Vector3());center.y=bounds.min.y;model.position.copy(center).multiplyScalar(-scale);
 const mat=(color,metalness,roughness,extras={})=>new T.MeshPhysicalMaterial({color,metalness,roughness,...extras});
 const white=mat(0xf3f6fc,.19,.245,{clearcoat:.77,clearcoatRoughness:.18,side:T.DoubleSide});
 const glass=mat(0x0b121e,.17,.126,{specularIntensity:.41,envMapIntensity:.36,clearcoat:.32,clearcoatRoughness:.119,transparent:true,opacity:.81,depthWrite:false,side:T.DoubleSide});
 const roof=glass.clone();roof.opacity=.91;
 const leather=mat(0xc0c0b9,.0,.77,{envMapIntensity:.32});
 const brake=mat(0x37121b,.26,.23,{emissive:0xe60e15,emissiveIntensity:.065,clearcoat:.73});
 const chrome=mat(0xdce3ec,.94,.18),rim=mat(0x8c949d,.8,.26),tire=mat(0x19191c,.02,.78);
 const lens=mat(0x344354,.15,.13,{transparent:true,opacity:.32,depthWrite:false});
 const led=mat(0xe4f6ff,.2,.11,{emissive:0xc2e9ff,emissiveIntensity:1.75});
 const trim=mat(0x0d1016,.12,.43);
 model.traverse(o=>{
  if(!o.isMesh)return;
  const n=o.material.name;
  if(n==='primary'||n==='primary.004')o.material=white;
  if(n.startsWith('glass')){o.material=n==='glass.1'?roof:glass;o.renderOrder=2}
  if(n==='Putih.0')o.material=leather;
  if(o.name.startsWith('rear_lights'))o.material=brake;
  if(n==='wheels.3')o.material=tire;
  // The spokes (.6) and the rim barrel (.2) must use the same material.
  if(n==='wheels.2'||n==='wheels.6')o.material=rim;
  if(n==='mirror_inside.0'||(/chrome/i.test(o.name)&&!/light/i.test(o.name)))o.material=chrome;
  if(n==='chassis.0'||o.name.includes('chrome_bonnet'))o.material=trim;
  if(o.name.includes('chrome_Lights_head'))o.material=led;
  if(o.name.includes('tembus_depan'))o.material=lens;
 });
 finishContact(white);finishContact(chrome);
 return {paint:white,rim,chrome,leather,led,brake,glass,roof};
}
export async function makeScene(host,onError){
 const r=new T.WebGLRenderer({alpha:true,antialias:true,preserveDrawingBuffer:false,powerPreference:'low-power'});
 r.setPixelRatio(Math.min(window.devicePixelRatio||1,2.1));r.toneMapping=T.ACESFilmicToneMapping;r.toneMappingExposure=.92;
 const scene=new T.Scene(),camera=new T.PerspectiveCamera(26,1,.1,65);

 const loader=new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
 let model;
 try{model=(await loader.parseAsync(car.buffer.slice(car.byteOffset,car.byteOffset+car.byteLength),'')).scene}
 catch(e){r.dispose();throw e}
 const cockpit=makeCockpit(scene,model);
 const env=studio(r);scene.environment=env.texture;scene.environmentIntensity=.78;
 const surface=tuneCar(model);scene.add(model);const lip=addSpoiler(model);const shadow=makeShadow();scene.add(shadow);
 const shader={...Reflector.ReflectorShader};
 shader.fragmentShader=shader.fragmentShader.replace('vec4( blendOverlay( base.rgb, color ), 1.0 )','vec4(base.rgb, base.a * 0.154 * smoothstep(-0.015,0.23,vUv.y/vUv.w))');
 const floor=new Reflector(new T.PlaneGeometry(14,14),{textureWidth:768,textureHeight:448,shader,multisample:0,clipBias:.001});
 floor.rotation.x=-Math.PI/2;floor.material.transparent=true;floor.material.depthWrite=false;floor.renderOrder=-3;scene.add(floor);
 const sun=new T.DirectionalLight(0xffefd9,2.1);sun.position.set(-5,5,-4);scene.add(sun);
 const rim=new T.DirectionalLight(0xa6c8ff,2.5);rim.position.set(1,3,5);scene.add(rim);
 const canvas=r.domElement;canvas.setAttribute('aria-hidden','true');canvas.addEventListener('webglcontextlost',onError);host.append(canvas);
 const markers=makePoints(host,model),details=attachDetails(model,scene,surface,request);
 const charger=makeCharging(scene,model);
 const driving=makeDrive(scene,model);
 const cabin=attachCabin(model,surface),wheels=makeTireLabels(host);
 const hinges=[['frunk','bonnet','x',1.04],['trunk','boot','x',-1.08],['doorFL','door_lf','z',-.91],['doorFR','door_rf','z',.91],['doorRL','door_lr','z',-.84],['doorRR','door_rr','z',.84]].map(([key,name,axis,angle])=>{
   const node=model.getObjectByName(name+'_dummy');return {key,node,axis,angle,init:node?.rotation[axis]||0,p:0}
 });
 // A separate inspection shot centres the existing mesh rather than
 // placing a new sign in front of it. Follow the actual boot when it opens.
 const bootHinge=hinges.find(h=>h.key==='trunk');
 const coach=coachworks(model,scene,surface,lip,driving,charger,hinges);
 const plateOrigin=coach.plateLocal;
 const plateTarget=new T.Vector3();
 let inspectPlate=false,plateFocus=0,postPresence=0,inspectRim=false,rimFocus=0;
 const frontWheel=driving.kit.mounts.find(o=>o.fixed.position.z<0&&o.fixed.position.x<0)?.fixed.position;
 const standard=-.929,pitch=.281;
 let holiday=null;
 let data={},angle=standard-.09,target=standard,elevation=.37,el=pitch,drag=null,frame=0,dead=false,zoom=1;
 let userScale=1,goalScale=1,paused=false,still=false,velocity=0;
 const idle=idleOrbit(id=>{
  if(!dead&&!pan.size&&!data.tour&&data.shot===id)
   window.webkit?.messageHandlers?.studio?.postMessage('idle-view:'+id);
 });
 let returning=null,wheelUntil=-1,wheelTurn=false;
 function hideIdle(){
  const hidden=paused||!visible||document.hidden;
  if(hidden)releaseInput();
  idle.hide(hidden);
 }
 function interrupt(){
  if(!returning)return;
  returning=null;target=angle;el=elevation;goalScale=userScale;
 }
 const acceptLights=lightEvents();
 let folding=0,foldTarget=0,foldSeries;
 let unlocking=false,indicatorsAt=-10000,flashAt=-10000,pan=new Map(),startPinch=null;
 const styles={
  midnight:[0xb6d5ff,1.08,0x899fed,3.4,.60,.83],
  ice:[0xfff5ec,1.12,0xb4cdfd,1.95,.79,.862],
  dusk:[0xffc299,2.84,0xbd92ff,3.12,.51,.89],
  aurora:[0x9fe5ff,1.78,0xc0a7ff,4.76,.64,.84],
  graphite:[0xf8f9ff,1.81,0xdbe0ee,3.26,.55,.88]
 };
 let previous=0;
 function setStyle(o){
  const [a,b,c,d,e,f]=styles[o.studio]||styles.ice;
  paused=!!o.paused;still=!!o.reduce;hideIdle();
  surface.paint.color.set(o.paint??'#f3f6fc');
  const steel=o.series==='truck' && surface.paint.color.r>.82 && surface.paint.color.g>.82 && surface.paint.color.b>.82;
  if(steel)surface.paint.color.set(0xa6aeb6);
  surface.paint.metalness=steel?.785:o.satin?.31:.448;
  surface.paint.roughness=steel?.295:o.satin?.49:.262;
  surface.paint.clearcoat=o.satin?.14:.78;
  surface.paint.clearcoatRoughness=o.satin?.39:.127;
  surface.rim.color.set(o.rims??'#8c949d');
  const changed=foldSeries!==o.series;
  foldTarget=mirrorTarget(o,changed?0:foldTarget);
  if(changed){folding=foldTarget;foldSeries=o.series}
  coach.set(o);shadow.fit(coach.shape);
  driving.kit.style(o);
  surface.leather.color.set(o.seats??'#c0c0b9');
  surface.chrome.color.set(o.trim?'#33363e':'#dce3ec');
  if(lip)lip.visible=!!o.spoiler&&!coach.shape.truck&&!coach.shape.X;
  // The cabin shader eases the glass opacity when inspecting the seats.
  sun.color.set(a);sun.intensity=b;rim.color.set(c);rim.intensity=d;
  scene.environmentIntensity=e;r.toneMappingExposure=f;
  const event=acceptLights(o);
  if(event.flash)flashAt=performance.now();
  if(event.lock){indicatorsAt=performance.now();unlocking=o.unlocking??(o.locked===false)}
  if(paused||still)indicatorsAt=flashAt=-10000;
  if(paused){cancelAnimationFrame(frame);frame=0;clearTimeout(timer)}else request();
 }
 let near=0,detail=false,cabinShot=false,inside=0,visible=true,timer=0,lift=0,portReplay=false,portTime=0;
 const motion=matchMedia('(prefers-reduced-motion: reduce)');
 const look=new T.Vector3(),portTarget=new T.Vector3(-1.022,.841,1.777);
 let preview=await startup(r,scene,camera,surface.paint,floor,charger.cord.material);
 function fullQuality(){preview=null;request()}
 let presented=false,configured=false,painted=0;
 let frameWidth=0,frameHeight=0;
 function render(now=performance.now(),prime=false){
  frame=0;if(dead||!configured||paused||(!prime&&(!visible||document.hidden)))return;
  const viewportWidth=host.clientWidth,viewportHeight=host.clientHeight;
  if(!viewportWidth||!viewportHeight)return;
  // Changing the canvas backing size clears WebGL immediately. Keep the
  // previous frame intact during keyboard and tab transitions until we
  // can draw its replacement, even when WebKit postpones the next frame.
  if(viewportWidth!==frameWidth||viewportHeight!==frameHeight){
   r.setSize(viewportWidth,viewportHeight,false);
   frameWidth=viewportWidth;frameHeight=viewportHeight;
  }
  const map=data.cabinMap===true;
  const reduce=motion.matches||still||map;
  const elapsed=previous?(now-previous)/1000:0;previous=now;
  const dt=clamp(elapsed,.003,.055);
  const rolling=driving.step(data,Date.now(),elapsed,reduce);
  const time=now-flashAt;
  const flash=!reduce&&time>=0&&time<1030;
  const lamp=flash?(time<240||time>450&&time<720?1:0):0;
  const sunX=map?standard:angle;
  scene.environmentRotation.y=.105*Math.sin(sunX-.64);
  sun.position.set(-1.3+Math.sin(sunX)*1.12,7.36,-4.75+.35*Math.cos(sunX));
  const tour=!!data.tour&&!reduce;
  if(tour&&pan.size===0&&!detail){velocity=0;target-=dt*.34}
  if(!reduce&&pan.size===0&&Math.abs(velocity)>.02){
   target+=velocity*dt;velocity*=Math.exp(-dt*5.7);
  }else if(reduce)velocity=0;
  const home=returning;
  const travel=home?(reduce?1:returnEase((now-home.start)/820)):0;
  userScale=home?T.MathUtils.lerp(home.scale,goalScale,travel):
            reduce?goalScale:T.MathUtils.lerp(userScale,goalScale,1-Math.exp(-dt*14));
  const electrical=charger.update(now,reduce);
  const a=viewportWidth/viewportHeight,interpolate=reduce?1:1-Math.exp(-dt*8.75);
  let more=false;
  function approach(v,to){if(Math.abs(to-v)<.0006)return to;more=true;return v+(to-v)*interpolate}
  if(home){
   angle=T.MathUtils.lerp(home.angle,target,travel);
   elevation=T.MathUtils.lerp(home.elevation,el,travel);
   if(travel>=1)returning=null;else more=true;
  }else{
   angle=approach(angle,target);elevation=approach(elevation,el);
  }
  for(const h of hinges)if(h.node){h.p=approach(h.p,data[h.key]===true?1:0);h.node.rotation[h.axis]=h.init+h.p*h.angle}
  folding=approach(folding,foldTarget);
  coach.animate(folding);
  const extra=details(now,dt,data,reduce,approach,angle,lamp,indicatorsAt,unlocking);
  const keepAnimating=cabin(now,data,reduce,approach);
  near=home?T.MathUtils.lerp(home.near,detail?1:0,travel):approach(near,detail?1:0);
  const up=data.frunk||data.trunk||data.doorFL||data.doorFR||data.doorRL||data.doorRR;
  lift=approach(lift,up?1:0);
  zoom=approach(zoom,up?1.14:(data.plugged||data.charging)?1.09:1);
  const fit=framing(angle,elevation,a,zoom,lift);
  // Follow the moving connector, then ease back to the full charging view.
  if(!detail||reduce)portReplay=false;
  if(portReplay)portTime+=dt;
  const close=portReplay?T.MathUtils.smoothstep(portTime,0,.52)*(1-T.MathUtils.smoothstep(portTime,2.26,3.54)):0;
  if(portTime>=3.55)portReplay=false;
  if(portReplay)more=true;
  // The unconnected inspection view is about the lamp, not empty space
  // reserved for a station. Ease back out when the cable is presented.
  postPresence=approach(postPresence,electrical.station?1:0);
  const closeUp=1-postPresence*(1-close);
  const targetHeight=T.MathUtils.lerp(Math.max(1.95,2.05/a),Math.max(.49,.715/a),closeUp);
  // The roof shot is a side-on view. The default orbit includes generous
  // floor clearance for front/rear views at this pitch and makes it tiny.
  const roof=cabinShot&&!up&&!tour?1:0;
  inside=home?T.MathUtils.lerp(home.inside,roof,travel):approach(inside,roof);
  const orbitHeight=T.MathUtils.lerp(fit.height*.978,Math.max(2.42,5.56/a),inside)*coach.shape.field;
  plateFocus=approach(plateFocus,inspectPlate&&plateOrigin&&!tour?1:0);
  rimFocus=approach(rimFocus,inspectRim&&frontWheel&&!tour?1:0);
  const baseHeight=T.MathUtils.lerp(T.MathUtils.lerp(orbitHeight,targetHeight,near),
                              Math.max(.61,1.52/a),plateFocus);
  const winter=!!data.winter&&!preview&&!detail&&!inspectRim&&!inspectPlate&&!cabinShot;
  const height=(winter?Math.max(fit.height*1.093,2.573,4.804/a):T.MathUtils.lerp(baseHeight,Math.max(.98,1.16/a),rimFocus))/userScale;
  const center=coach.shape.port;
  portTarget.set(center.x-.175,.684,center.z+.028).lerp(center,closeUp);
  portTarget.y+=.038*closeUp;
  portTarget.x-=.056*closeUp;
  camera.aspect=a;camera.fov=2*Math.atan(height/20)*180/Math.PI;camera.updateProjectionMatrix();
  look.set(0,T.MathUtils.lerp(fit.focus+coach.shape.roof*.42,.679+coach.shape.roof*.5,inside),.045*inside).lerp(portTarget,near);
  const shift=postPresence>0?stationShift(angle,elevation,a,orbitHeight,look.y,charger.post.position)*postPresence*(1-near)*(1-inside):0;
  // Feather the enlarged bodywork into the studio, especially by the
  // charging/lock row above and the camera selector below on small iPhones.
  canvas.classList.toggle('inspect-plate',plateFocus>.57||rimFocus>.57);
  look.x-=Math.cos(angle)*shift;
  look.z-=Math.sin(angle)*shift;
  if(plateFocus>0){
   if(coach.shape.fixedPlate)plateTarget.copy(coach.shape.registration);
   else bootHinge.node.localToWorld(plateTarget.copy(plateOrigin));
   look.lerp(plateTarget,plateFocus);
  }
  if(rimFocus>0)look.lerp(frontWheel,rimFocus);
  if(winter)look.set(0,.808,-.042);
  const pitchAtPlate=elevation+plateFocus*(coach.shape.fixedPlate?0:bootHinge?.p||0)*1.02;
  camera.position.set(Math.sin(angle)*10*Math.cos(pitchAtPlate),10*Math.sin(pitchAtPlate),-Math.cos(angle)*10*Math.cos(pitchAtPlate)).add(look);
  camera.lookAt(look);
  shieldSignals(surface,camera,look);
  if(map){
    const overhead=cockpit.prepare(coach.shape,data,viewportWidth,viewportHeight);
    const saved=floor.visible;
    floor.visible=false;
    try{
      if(preview)preview.draw(fullQuality,overhead);
      else r.render(scene,overhead);
    }finally{
      floor.visible=saved;cockpit.hide();
    }
  }
  else if(preview)preview.draw(fullQuality);
  else if(winter){
    const signature=[data.series,data.edition,data.spoiler,data.paint,data.seats].join('|');
    if(holiday?.key!==signature){
       holiday?.dispose();
       holiday=sleigh(data);holiday.key=signature;scene.add(holiday.root);
    }
    const hidden=scene.children.filter(o=>o.visible&&o!==holiday.root&&o!==sun&&o!==rim&&o!==floor&&o!==shadow&&o!==driving.lane);
    for(const o of hidden)o.visible=false;
    holiday.root.visible=true;
    try{
       holiday.step(dt,reduce,rolling?data.metres:0,angle,elevation);r.render(scene,camera);
    }finally{
       holiday.root.visible=false;for(const o of hidden)o.visible=true;
    }
  }else{if(holiday){holiday.dispose();holiday=null}r.render(scene,camera);}
  if(!presented&&configured){
    presented=true;
    window.webkit?.messageHandlers?.studio?.postMessage('present');
  }
  // An accepted JS update is not evidence that a WebGL frame reached
  // the canvas. Acknowledge only new native states, never animation ticks.
  if(Number.isSafeInteger(data.drawID)&&painted!==data.drawID){
    painted=data.drawID;
    window.webkit?.messageHandlers?.studio?.postMessage('painted:'+painted);
  }
  wheels(data,camera,host.clientWidth,host.clientHeight,elevation);
  markers.project(camera,angle,near,host.clientWidth,host.clientHeight,lift);
  if(rolling||more||electrical.moving||extra.animated||tour||flash||Math.abs(velocity)>.02||Math.abs(userScale-goalScale)>.0009)request();
  else if(winter&&!reduce)timer=setTimeout(request,21);
  else if(electrical.flow||extra.active||keepAnimating)timer=setTimeout(request,45);
 }
 function request(){clearTimeout(timer);if(!dead&&!paused&&visible&&!document.hidden&&!frame)frame=requestAnimationFrame(render)}
 function resume(){
  previous=0;hideIdle();
  // Reparenting or the software keyboard can invalidate a pending frame.
  // Never reuse its handle when the viewport becomes visible again.
  if(frame)cancelAnimationFrame(frame);
  frame=0;clearTimeout(timer);
  if(!dead&&!paused&&visible&&!document.hidden)request();
 }
 function redraw(){
  if(dead||paused||!configured||!host.clientWidth||!host.clientHeight)return;
  if(frame)cancelAnimationFrame(frame);
  frame=0;clearTimeout(timer);
  // A native, on-screen request can arrive before intersection observers.
  visible=true;hideIdle();
  render(performance.now(),true);
 }
 window.addEventListener('blur',releaseInput);
 window.addEventListener('pagehide',releaseInput);
 const observer=new IntersectionObserver(items=>{visible=!!items[items.length-1]?.isIntersecting;resume()});
 observer.observe(host);document.addEventListener('visibilitychange',resume);motion.addEventListener('change',request);
 const resize=new ResizeObserver(resume);resize.observe(host);
 function view(a=standard,e=pitch,close=false,interior=false){
  releaseInput();idle.cancel();returning=null;wheelUntil=-1;
  cabinShot=interior;inspectPlate=inspectRim=false;
  detail=close;velocity=0;goalScale=1;
  const diff=a-target;target+=Math.atan2(Math.sin(diff),Math.cos(diff));el=e;request()
 }
 function easeHome(){
  const diff=target-angle;
  target=angle+Math.atan2(Math.sin(diff),Math.cos(diff));
  if(!still&&!motion.matches)returning={start:performance.now(),angle,elevation,near,inside,scale:userScale};
 }
 function step(dir){view(target+dir*Math.PI/4,Math.min(el,.54));idle.moved(data.shot)}
 function gap(){const [a,b]=pan.values();return a&&b?Math.hypot(a[0]-b[0],a[1]-b[1]):0}
 // WKWebView can be moved to another SwiftUI host during a drag. A
 // lost pointerup must never leave the next tab holding an old finger.
 function releaseInput(){
  if(!pan.size&&!drag&&!startPinch)return;
  const ids=[...pan.keys()];
  pan.clear();drag=null;startPinch=null;velocity=0;
  for(const id of ids)try{
   if(canvas.hasPointerCapture?.(id))canvas.releasePointerCapture(id);
  }catch{}
  idle.release();
 }
 canvas.onpointerdown=e=>{
  if(data.cabinMap||e.button!==0)return;
  if(pan.has(e.pointerId)||e.isPrimary===true&&pan.size)releaseInput();
  idle.hold();
  if(returning){interrupt();idle.moved(data.shot)}
  if(data.tour||data.angle==='tires')window.webkit?.messageHandlers?.studio?.postMessage('manual');
  velocity=0;pan.set(e.pointerId,[e.clientX,e.clientY]);try{canvas.setPointerCapture(e.pointerId)}catch{releaseInput();return}
  portReplay=false;
  if(pan.size===2){startPinch=[gap(),userScale];drag=null;return}
  if(pan.size>1)return;
  drag=[e.clientX,e.clientY,angle,elevation,e.pointerId,e.timeStamp,angle];
 };
 canvas.onpointermove=e=>{
  if(!pan.has(e.pointerId))return;pan.set(e.pointerId,[e.clientX,e.clientY]);
  if(pan.size===2&&startPinch){
   idle.moved(data.shot);
   goalScale=clamp(startPinch[1]*gap()/Math.max(1,startPinch[0]),.80,1.68);request();return;
  }
  if(!drag||drag[4]!==e.pointerId)return;
  const dx=e.clientX-drag[0],dy=e.clientY-drag[1];
  if(Math.abs(dx)+Math.abs(dy)<2)return;
  if(Math.abs(dx)+Math.abs(dy)>7){
   if(inspectPlate||inspectRim)window.webkit?.messageHandlers?.studio?.postMessage('manual');
   detail=false;cabinShot=false;inspectPlate=inspectRim=false;
  }
  // Horizontal orbit follows the gesture. Derive inertia from this
  // same signed angle so releasing never reverses the swipe.
  idle.moved(data.shot);
  target=angle=drag[2]+dx*5.35/host.clientWidth;
  el=elevation=clamp(drag[3]+tiltDelta(dx,dy)*1.18/host.clientHeight,.082,Math.max(data.inDrawer?.62:.92,drag[3]));
  velocity=clamp((angle-drag[6])*1000/Math.max(10,e.timeStamp-drag[5]),-3.1,3.1);
  drag[5]=e.timeStamp;drag[6]=angle;request()
 };
 canvas.onlostpointercapture=canvas.onpointerup=canvas.onpointercancel=e=>{
  if(!pan.delete(e.pointerId))return;
  if(e.type==='pointerup'&&drag&&data.winter&&Math.hypot(e.clientX-drag[0],e.clientY-drag[1])<7)holiday?.celebrate();
  if(!pan.size)idle.release();
  if(!drag||e.timeStamp-drag[5]>95||Math.abs(velocity)<.4||detail||still)velocity=0;
  drag=null;startPinch=null;request()
 };
 canvas.ondblclick=()=>{
  if(data.cabinMap)return;
  view();
  window.webkit?.messageHandlers?.studio?.postMessage('reset-view');
 };
 canvas.onwheel=e=>{
  if(data.cabinMap)return;
  portReplay=false;
  if(!e.deltaX&&!e.deltaY)return;
  interrupt();
  if(data.tour||data.angle==='tires'||inspectPlate||inspectRim)window.webkit?.messageHandlers?.studio?.postMessage('manual');
  idle.moved(data.shot);
  const x=Math.abs(e.deltaX),y=Math.abs(e.deltaY),now=e.timeStamp||0;
  if(!now||now>wheelUntil||x>4*y||y>4*x)wheelTurn=x>y;
  wheelUntil=now+165;
  if(wheelTurn&&!e.ctrlKey){
   inspectPlate=inspectRim=cabinShot=detail=false;velocity=0;target+=e.deltaX*.004;
  }
  else {goalScale=clamp(goalScale*Math.exp(-e.deltaY*.0025),.80,1.68)}
  e.preventDefault();request()
 };
 // A one-shot studio portrait. Keep the live camera, controls, animation,
 // reflective floor and all telemetry out of the thumbnail.
 function portrait(){
  if(dead||!configured||preview||pan.size||document.hidden)return null;
  const w=448,h=240,stage=new T.Scene(),eye=new T.PerspectiveCamera(14.8,w/h,.1,65);
  stage.environment=env.texture;stage.environmentIntensity=scene.environmentIntensity;
  const body=model.clone(true);stage.add(body,sun.clone(),rim.clone());
  const target=new T.WebGLRenderTarget(w,h,{samples:4,colorSpace:T.SRGBColorSpace});
  target.texture.internalFormat="RGBA8"; // the display shader already converts to sRGB
  target.isXRRenderTarget=true; // same display tone mapping as the on-screen pass
  const previous=r.getRenderTarget();
  const restorePort=charger.hideSocket();
  try{
   for(const hinge of hinges)if(hinge.node){
    coach.neutral(body,hinge);
   }
   neutralMirrors(body);
   body.traverse(o=>{if(o.name.includes('platnomor')||/^VoltLane(Rear|Front|Lower)Turn$/.test(o.name))o.visible=false});
   for(const part of scene.children)if(['VoltLaneAxle','VoltLaneCaliperMount'].includes(part.name)){
    const copy=part.clone(true);stage.add(copy);
    if(copy.name==='VoltLaneAxle')copy.rotation.x=0;
   }
   const focus=new T.Vector3(0,.515+coach.shape.roof*.39,0);
   eye.setViewOffset(w,h,-13,0,w,h);
   eye.position.set(-7.93,2.54,-5.54).multiplyScalar(coach.shape.field).add(focus);eye.lookAt(focus);
   r.setRenderTarget(target);r.render(stage,eye);
   const pixels=new Uint8Array(w*h*4);
   r.readRenderTargetPixels(target,0,0,w,h,pixels);
   const canvas=document.createElement('canvas');canvas.width=w;canvas.height=h;
   const ctx=canvas.getContext('2d'),image=ctx.createImageData(w,h);
   for(let y=0;y<h;y++)image.data.set(pixels.subarray((h-y-1)*w*4,(h-y)*w*4),y*w*4);
   if(image.data[(w*(h/2)+w/2)*4+3]<120)return null;
   ctx.putImageData(image,0,0);return canvas.toDataURL('image/png').split(',')[1];
  }finally{restorePort();r.setRenderTarget(previous);target.dispose()}
 }
 return {
 view,portrait,releaseInput,style:setStyle,points(show){markers.toggle(show);request()},step,easeHome,
 port(replay=false){
   view(-1.49,.233,true);
   portTime=0;portReplay=!!(replay&&!motion.matches&&!still&&charger.replay());request()
  },
 rear(){view(2.69,.294,false)},
 rim(){view(-1.35,.105);inspectRim=!!frontWheel},
 plate(){view(Math.PI-.146,.211);inspectPlate=!!plateOrigin},
 update(d){
  // The cutaway is an independent, stable inspection view. Do not start a
  // second charge animation or project a door above the controls here.
  const cutaway = !!data.cabinMap || !!d.cabinMap;
  if(d.cabinMap){
   if(!data.cabinMap)releaseInput();
   data={...d,markers:false,pressure:[],tour:false,winter:false,angle:'cabinMap',
    plugged:false,charging:false,chargePort:false,frunk:false,trunk:false,
    doorFL:false,doorFR:false,doorRL:false,doorRR:false,metres:0,until:0};
  }else data=d;
  if(d.tour||d.cabinMap){idle.cancel();returning=null}
  canvas.style.touchAction=d.cabinMap?'pan-y':'none';
  canvas.style.cursor=d.cabinMap?'default':'';
  configured=true;charger.set(data,cutaway);request();
 },
 prime(){if(!presented)redraw()},
 redraw,
 destroy(){dead=true;window.removeEventListener('blur',releaseInput);window.removeEventListener('pagehide',releaseInput);releaseInput();idle.cancel();preview?.dispose();clearTimeout(timer);cancelAnimationFrame(frame);observer.disconnect();resize.disconnect();document.removeEventListener('visibilitychange',resume);motion.removeEventListener('change',request);cockpit.dispose();driving.kit.dispose();floor.dispose();env.dispose();canvas.removeEventListener('webglcontextlost',onError);scene.traverse(o=>{if(o.isMesh||o.isPoints){o.geometry.dispose();for(const material of [o.material].flat()){material.map?.dispose();material.dispose()}}});r.dispose();canvas.remove()}
 }
}
