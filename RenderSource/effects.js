import * as T from 'three';
import {illuminate,signalMaterials} from './signals.js';
import {lockPulse} from './feedback.js';
import {makePlate} from './plate.js';
const V=(...values)=>new T.Vector3(...values);
const clamp=T.MathUtils.clamp;
function vents(model) {
  const panes=[];
  for(const [key,side] of [['winFL','lf'],['winFR','rf'],['winRL','lr'],['winRR','rr']]){
    const pane=model.getObjectByName('door_'+side+'_glass0_0');
    if(!pane)continue;
    const origin=pane.position.clone();
    const diff=V(side[0]==='l'?-.022:.022,-.067,0);
    const parent=pane.parent;
    diff.applyMatrix4(parent.matrixWorld.clone().invert()).sub(parent.worldToLocal(V(0,0,0)));
    panes.push({key,pane,origin,diff,position:0})
  }
  return (data,approach)=>{
    for(const entry of panes){
      entry.position=approach(entry.position,data[entry.key]===true?1:0);
      entry.pane.position.copy(entry.origin).addScaledVector(entry.diff,entry.position);
    }
  }
}
function circulation(scene) {
  const group=new T.Group();
  scene.add(group);
  const phase={value:0},gain={value:0},tint={value:new T.Color(0x76ceff)};
  const material=new T.ShaderMaterial({
    uniforms:{phase,gain,tint},transparent:true,side:T.DoubleSide,depthWrite:false,blending:T.AdditiveBlending,
    vertexShader:'varying vec2 waveUV; void main(){waveUV=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader:'varying vec2 waveUV; uniform float phase; uniform float gain; uniform vec3 tint; void main(){float t=waveUV.x;float peak=pow(.5+.5*cos(6.28318*(t*1.35-phase)),2.0);float opacity=smoothstep(.0,.13,t)*(1.-smoothstep(.72,1.,t))*(.34+.64*peak);gl_FragColor=vec4(tint,opacity*gain);}'
  });
  for(const side of [-1,1]){
    for(let i=-1;i<=1;i++) {
      const x=side*.39+i*.117;
      const curve=new T.CatmullRomCurve3([
        V(x,.872,-.807),
        V(x*.96,.925,-.687),
        V(x*.91,1.034,-.558),
        V(x*.922,1.073+.01*i,-.41),
        V(x*.991,1.064,-.208)
      ]);
      const ribbon=new T.Mesh(new T.TubeGeometry(curve,24,.0095,5,false),material);
      ribbon.renderOrder=1;group.add(ribbon)
    }
  }
  const lamp=new T.PointLight(0x7bdfff,0,1.84,1.8);
  lamp.position.set(0,1.073,-.47);scene.add(lamp);
  let t=0,level=0;
  return (dt,data,reduce,approach)=>{
    const air=!data.cabinMap&&data.effects!==false&&data.climate===true;
    level=approach(level,air?1:0);
    const active=level>0.001;
    if(active&&!reduce)t=(t+dt*.62)%1;
    group.visible=active;
    lamp.color.set(data.heating?0xffbe7b:0x61cdff);
    lamp.intensity=level*1.22;
    phase.value=t;gain.value=level;tint.value.copy(lamp.color);
    return active&&!reduce;
  }
}

function opticalGlow(){
  const c=document.createElement('canvas');c.width=c.height=128;
  const ctx=c.getContext('2d'),g=ctx.createRadialGradient(64,64,1,64,64,62);
  for(const [t,a] of [[0,1],[.08,.82],[.19,.44],[.45,.115],[1,0]])g.addColorStop(t,'rgba(215,237,255,'+a+')');
  ctx.fillStyle=g;ctx.fillRect(0,0,128,128);
  const map=new T.CanvasTexture(c);map.colorSpace=T.SRGBColorSpace;
  return map;
}
export function attachDetails(model,scene,surface,redraw) {
  model.updateMatrixWorld(true);
  const plate=makePlate(model,redraw),windows=vents(model),air=circulation(scene);
  signalMaterials(surface);
  const indicator=new T.MeshStandardMaterial({color:0x25231f,roughness:.26,metalness:.28});
  const running=new T.MeshStandardMaterial({color:0x92a4b2,emissive:0xc2e8ff,metalness:.24,roughness:.13,emissiveIntensity:.9});
  const backLens=new T.MeshPhysicalMaterial({color:0x4e1017,metalness:.1,roughness:.19,transparent:true,opacity:.43,depthWrite:false,clearcoat:.77});
  model.traverse(o=>{
    if(!o.isMesh)return;
    if(/(^turn_indicat_|^light_turn_|^indicator_lights_)/.test(o.name))o.material=indicator;
    if(o.name.startsWith('chrome_foglight_'))o.material=running;
    if(o.name.startsWith('tembus_belakang')||o.name.startsWith('tembus_boot'))o.material=backLens;
  });
  const lampMap=opticalGlow(),glints=[];
  for(const sign of [-1,1]){
    const material=new T.SpriteMaterial({map:lampMap,transparent:true,blending:T.AdditiveBlending,opacity:.28,depthWrite:false});
    const halo=new T.Sprite(material);halo.position.set(.589*sign,.648,-2.116);scene.add(halo);glints.push(halo);
  }
  return function effects(now,dt,data,reduce,approach,angle,lamp,signal=-10000,unlock=false){
    plate(data.plate,data.plateArt);
    windows(data,approach);
    const active=air(dt,data,reduce,approach);
    const pulse=now-signal;
    const animated=pulse>=0&&pulse<780&&!reduce;
    const lit=animated&&lockPulse(pulse,unlock);
    illuminate(surface,lit,data.trunk===true);
    const night=data.studio==='midnight'||data.studio==='dusk';
    const lights=data.runningLights===true;
    running.emissiveIntensity=(lights?1.63:0.03)+lamp*3.1;
    surface.led.emissiveIntensity=(lights?1.25:.07)+lamp*8.9;
    surface.brake.emissiveIntensity=(lights?(night?.75:.35):.03)+lamp*1.25;
    const clearCabin=!data.cabinMap && data.effects!==false && data.climate===true;
    const inspect=data.angle==='climate' && data.effects!==false;
    surface.roof.opacity=approach(surface.roof.opacity,data.cabinMap?(data.tinted?.997:.978):inspect?.12:data.tinted?.858:clearCabin?.51:.762);
    surface.glass.opacity=approach(surface.glass.opacity,data.cabinMap?(data.tinted?.83:.644):inspect?.20:data.tinted?.684:clearCabin?.36:.445);
    const seen=clamp((Math.cos(angle)+.035)*1.25,0,1);
    for(const halo of glints) {
      halo.visible=lamp>0;
      halo.scale.setScalar(lamp?.94:.43);
      halo.material.opacity=seen*(lamp?.97:.46);
    }
    return {animated,active};
  }
}

// Warm the upholstery on its actual 3D surfaces. A separate windscreen
// material brings out the demister vents without tinting the side glass.
export function attachCabin(model,surface) {
 const amount={value:new T.Vector2()},rear={value:new T.Vector3()},vent={value:0},phase={value:0};
 const worldSpace=shader=>{
   shader.vertexShader='varying vec3 sfPoint;\n'+shader.vertexShader.replace('#include <project_vertex>','#include <project_vertex>\n sfPoint=(modelMatrix*vec4(transformed,1.)).xyz;');
   shader.fragmentShader='varying vec3 sfPoint;\n'+shader.fragmentShader;
 };
 const trim=model.getObjectByName('Seat_Leather_white_Seat_Leather_white0_0');
 if(trim){
  const fabric=surface.leather.clone();
  trim.material=fabric;
  fabric.onBeforeCompile=shader=>{
    worldSpace(shader);shader.uniforms.sfSeats=amount;shader.uniforms.sfRear=rear;
    shader.fragmentShader='uniform vec2 sfSeats;uniform vec3 sfRear;\n'+shader.fragmentShader.replace('#include <emissivemap_fragment>',`#include <emissivemap_fragment>
    float sfLevel=sfPoint.x<0.?sfSeats.x:sfSeats.y;
    float sfFront=1.-smoothstep(.21,.35,sfPoint.z);
    float sfFalloff=(1.-smoothstep(.12,.29,abs(abs(sfPoint.x)-.383)))*(1.-smoothstep(.85,1.08,sfPoint.y));
    // The front seat backs end at z=.24, the bench starts at z=.36.
    // Fade the three bench zones separately over their bolsters.
    float sfCushion=1.-smoothstep(.93,1.105,sfPoint.y);
    vec3 sfDistance=abs(vec3(sfPoint.x)-vec3(-.446,0.,.446));
    vec3 sfZones=vec3(1.)-smoothstep(vec3(.115,.095,.115),vec3(.274,.215,.274),sfDistance);
    float sfHeat=mix(dot(sfZones,sfRear)*sfCushion,sfLevel*sfFalloff,sfFront);
    totalEmissiveRadiance+=vec3(1.,.099,.02)*sfHeat*1.68;`);
  };
  surface.upholstery=fabric;
 }
 const pane=model.getObjectByName('windscreen_ok_glass0_0');
 if(pane){
  const lens=surface.glass.clone();pane.material=lens;
  lens.onBeforeCompile=shader=>{
    worldSpace(shader);shader.uniforms.sfVent=vent;shader.uniforms.sfPhase=phase;
    shader.fragmentShader='uniform float sfVent;uniform float sfPhase;\n'+shader.fragmentShader.replace('#include <emissivemap_fragment>',`#include <emissivemap_fragment>
      float sfStreak=pow(max(0.,cos(34.0*sfPoint.x+1.6*sin(sfPoint.z*8.-sfPhase))),8.);
      float sfLength=smoothstep(.82,.94,sfPoint.y)*(1.-smoothstep(.95,1.24,sfPoint.y));
      totalEmissiveRadiance+=vec3(1.,.365,.115)*sfVent*sfLength*(.35+sfStreak);`);
  };
  surface.screen=lens;
 }
 return (now,data,reduce,approach)=>{
   const levels=data.effects!==false&&Array.isArray(data.heatLevels)?data.heatLevels:[0,0];
   amount.value.x=approach(amount.value.x,Math.min(3,Math.max(0,levels[0]||0))/3);
   amount.value.y=approach(amount.value.y,Math.min(3,Math.max(0,levels[1]||0))/3);
   for(let seat=0;seat<3;seat++){
     const target=Math.min(3,Math.max(0,levels[seat+2]||0))/3;
     rear.value.setComponent(seat,approach(rear.value.getComponent(seat),target));
   }
   vent.value=approach(vent.value,data.defrost&&data.effects!==false?1:0);
   phase.value=reduce?0:now*.003;
   if(surface.upholstery)surface.upholstery.color.copy(surface.leather.color);
   if(surface.screen)surface.screen.opacity=surface.glass.opacity;
   return !reduce&&vent.value>.01;
 };
}
