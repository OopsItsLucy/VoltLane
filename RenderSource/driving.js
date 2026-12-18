import * as T from 'three';
import {makeWheelKit} from './wheelkit.js';

// Four wheels are delivered as two full axles in this GLB. Keep fixed
// calipers attached to the chassis. Establish a pivot through each tyre's
// measured centre so rim, rotor, cap and rubber turn without any wobble.
export function rollingAxles(scene,model) {
 const groups=new Map();
 model.updateMatrixWorld(true);
 model.traverse(o=>{
  if(!o.isMesh||!/^wheels(?:001)?_/.test(o.name)||/_wheels0_/.test(o.name))return;
  const key=o.parent;
  if(!groups.has(key))groups.set(key,[]);
  groups.get(key).push(o);
 });
 const axles=[];
 for(const parts of groups.values()){
  const tyre=parts.find(o=>/_wheels3_/.test(o.name));
  if(!tyre)continue;
  const box=new T.Box3().setFromObject(tyre,true),size=box.getSize(new T.Vector3());
  const radius=size.y/2;
  if(radius<.27||radius>.40||Math.abs(size.y-size.z)>.02)continue;
  const pivot=new T.Group();
  pivot.name='VoltLaneAxle';
  box.getCenter(pivot.position);
  scene.add(pivot);pivot.updateMatrixWorld(true);
  for(const part of parts)pivot.attach(part);
  axles.push({pivot,radius});
 }
 return axles;
}

// All distances are metres. Only the exposure and contrast depend on the
// display cadence. Never compress velocity to hide spinning-spoke aliasing.
export function studioSpeed(speed,expires,now,reduce=false) {
 if(reduce||!Number.isFinite(expires)||!Number.isFinite(now)||!Number.isFinite(speed)||expires<=now||
    expires-now>38000||!speed||Math.abs(speed)>106)return 0;
 return speed;
}

const period=7.6;
function road() {
 const material=new T.ShaderMaterial({
  transparent:true,depthWrite:false,toneMapped:false,
  uniforms:{phase:{value:0},travel:{value:0},intensity:{value:0},direction:{value:1}},
  vertexShader:'varying vec2 p; void main(){p=vec2(position.x,-position.y);gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
  fragmentShader:String.raw`
   varying vec2 p;
   uniform float phase,travel,intensity,direction;
   // Integrate the visible part of each dash over the virtual shutter.
   float dash(float x,float z,float centre,float width,float length,float spacing){
    float aa=max(0.001,fwidth(x)*.56);
    float edge=1.-smoothstep(width-aa,width+aa,abs(x-centre));
    float t=abs(mod(z+spacing*.5,spacing)-spacing*.5);
    float d=max(.003,fwidth(z)*.65+travel*.5);
    float over=max(0.,min(length*.5,t+d)-max(-length*.5,t-d))/(2.*d);
    return edge*over;
   }
   void main(){
    float x=abs(p.x), z=p.y-phase+direction*travel*.5;
    float a=dash(x,z,1.49,.033,2.38,7.6)*.58;
    a+=dash(x,z+3.19,1.29,.017,.58,7.6)*.26;
    a+=dash(x,z-2.37,1.29,.017,.27,7.6)*.23;
    a+=dash(x,z+1.6,1.71,.011,1.82,7.6)*.14;
    a+=dash(x,z-2.27,1.75,.013,.93,7.6)*.12;
    float fade=1.-smoothstep(2.85,5.83,abs(p.y));
    gl_FragColor=vec4(.71,.86,.96,a*fade*intensity);
   }`
 });
 const lane=new T.Mesh(new T.PlaneGeometry(3.88,12),material);
 lane.name='VoltLaneMotion';lane.visible=false;lane.rotation.x=-Math.PI*.5;
 lane.position.y=.006;lane.renderOrder=-1;
 return lane;
}

export function makeDrive(scene,model){
 const axles=rollingAxles(scene,model);
 const lane=road();scene.add(lane);
 const kit=makeWheelKit(scene,model,axles);
 let distance=0;
 function step(data,now,dt,reduce){
  const metres=studioSpeed(data.metres,data.until,now,reduce);
  lane.visible=!!metres;
  kit.blur(metres,dt);
  if(!metres)return false;
  // Skip suspended intervals rather than jumping on foreground return.
  const delta=metres*(Number.isFinite(dt)&&dt>0&&dt<=.15?dt:0);
  distance=(distance+delta)%period;
  for(const {pivot,radius} of axles)pivot.rotation.x=(pivot.rotation.x-delta/radius)%(2*Math.PI);
  const u=lane.material.uniforms;
  u.phase.value=distance;
  u.travel.value=Math.min(1.7,Math.abs(delta)*.64);
  u.intensity.value=Math.min(1,Math.abs(metres)*1.8);
  u.direction.value=Math.sign(metres);
  return true;
 }
 return {step,axles,lane,kit};
}
