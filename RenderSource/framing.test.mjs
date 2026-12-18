import {model} from './lens-fixture.mjs';
import {addSpoiler} from './body.js';
import {frame} from './framing.js';
import * as T from 'three';
import assert from 'node:assert/strict';
globalThis.document={createElement:()=>({getContext:()=>({fillRect(){},translate(){},rotate(){},save(){},restore(){}})})};
addSpoiler(model);
const pose=(k,angle)=>{let joint=model.getObjectByName(k+'_dummy');if(joint)joint.rotation.x+=angle;model.updateMatrixWorld(true)};
function test(label,up=false){
 const coords=[],v=new T.Vector3(),a=2.34;
 model.traverse(o=>{if(!o.isMesh)return;const attr=o.geometry.getAttribute('position');for(let i=0;i<attr.count;i+=3){v.fromBufferAttribute(attr,i).applyMatrix4(o.matrixWorld);coords.push(v.x,v.y,v.z)}});
 const points=new Float32Array(coords);let errors=0,cases=0;let global=[1,1,1,1];
 for(const elev of [.082,.16,.22,.245,.29,.337,.37,.52,.67,.92,1.05]){
  const margins=[1,1,1,1];
  for(let degree=-180;degree<180;degree+=10){
    const ang=degree*Math.PI/180;
    let {height,focus}=frame(ang,elev,a,up?1.14:1,up?1:0);
    assert.deepEqual({height,focus},frame(0,elev,a,up?1.14:1,up?1:0));
    const ca=Math.cos(ang),sa=Math.sin(ang),ce=Math.cos(elev),se=Math.sin(elev);
    let extreme=[1,1,1,1],p=0;
    for(let i=0;i<points.length;i+=3){
      const x=points[i],y=points[i+1]-focus,z=points[i+2];
      const radial=sa*x-ca*z, mult=10/(10-radial*ce-y*se)/(height*.978);
      const u=(-ca*x-sa*z)*mult/a,w=(-se*radial+ce*y)*mult;
      extreme[0]=Math.min(extreme[0],.5+u);extreme[1]=Math.min(extreme[1],.5-u);extreme[2]=Math.min(extreme[2],.5-w);extreme[3]=Math.min(extreme[3],.5+w);
    }
    for(let i=0;i<4;i++){margins[i]=Math.min(margins[i],extreme[i]);global[i]=Math.min(global[i],extreme[i])}
    if(Math.min(...extreme)<0)errors++;cases++;
    if(process.argv.includes('-v')&&elev===.245&&[-180,-140,-100,-90,-50,-10,0].includes(degree))console.log('  ',degree,extreme.map(x=>Math.round(x*100)).join(' '));
  }
  if(process.argv.includes('-v'))console.log(label,elev,'L R T B',margins.map(x=>Math.round(x*1000)/10).join(' '));
 }
 console.log(label,cases,'poses · minimum margins L R T B (%)',global.map(x=>(x*100).toFixed(1)).join(' '),'cropped',errors);
 if(!process.argv.includes('-v')){
  assert.equal(errors,0);
  assert(global[3]>=(up?.042:.114),'Ground reflection clipped');
  assert(global[2]>.036,'Roof clipped')
 }
}
test('parked');
pose('bonnet',1.04);pose('boot',-1.08);test('lids',true);
