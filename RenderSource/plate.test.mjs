// Real GLB, no GPU or network. A text overlay in front of this assembly
// would show a double outline, especially off-axis when the boot opens.
import assert from 'node:assert/strict';
import * as T from 'three';
import {model} from './lens-fixture.mjs';
import {plateCaption,plateSurface,drawPlate} from './plate.js';

const boot=model.getObjectByName('boot_dummy');
const original=boot.getObjectByName('platnomor_platnomor1_0');
const frame=boot.getObjectByName('platnomor_hitam0_0');
const letters=boot.getObjectByName('platnomor_platnomor2_0');
const originalChildren=boot.getObjectsByProperty('isMesh',true).length;
const initial=original.matrixWorld.clone();
const positions=original.geometry.attributes.position;
const vertex=i=>new T.Vector3().fromBufferAttribute(positions,i).applyMatrix4(initial);
const before=Array.from({length:positions.count},(_,i)=>vertex(i));
const face=plateSurface(model);
assert.equal(face,original);
assert.equal(boot.getObjectsByProperty('isMesh',true).length,originalChildren);
assert.equal(letters.visible,false);
assert.ok(face.visible && frame.visible);
assert.equal(face.geometry.attributes.position,positions);
const groups=face.geometry.groups;
assert.deepEqual(groups.map(g=>g.materialIndex),[0,1]);
assert.deepEqual(groups.map(g=>g.count),[124*3,24*3]);
const body=new Set();
for (const group of groups) {
  for (let k=group.start;k<group.start+group.count;k++) {
    const id=face.geometry.index.getX(k);
    assert.ok(group.materialIndex ? before[id].y>.82 : before[id].y<.78, 'lamp separation');
    if (!group.materialIndex) body.add(id);
  }
}
assert.equal(body.size,82);
for (const i of body) {
  const pos=vertex(i);
  const uv=new T.Vector2().fromBufferAttribute(face.geometry.attributes.uv,i);
  assert.deepEqual(pos,before[i]);
  assert.ok(Math.abs((uv.x-.5)*.5184-pos.x)<.00025,'centred on metal');
  assert.ok(uv.y>=0&&uv.y<=1);
  assert.ok(uv.y<.14||uv.y>.86,'edge bleed');
}
const offset=frame.matrixWorld.clone().invert().multiply(face.matrixWorld);
const origin=boot.rotation.x;
for (let i=0;i<=36;i++) {
  boot.rotation.x=origin-1.08*(i/36);
  model.updateMatrixWorld(true);
  const rel=frame.matrixWorld.clone().invert().multiply(face.matrixWorld);
  const separation=Math.max(...offset.elements.map((n,k)=>Math.abs(n-rel.elements[k])));
  assert.ok(separation<1e-8,'plate moved relative to frame');
}
boot.rotation.x=origin;model.updateMatrixWorld(true);
for(const [input,expected] of [
  ['a','A'],[' ',''],['SãO-mu\u0308 27','SÃO-MÜ 27'],['<Lu.na!>','LUNA'],
  ['snowflake','SNOWFLAKE'],['wwwwwwwwwwx','WWWWWWWWWW'],[null,'VOLTLANE']
]) assert.equal(plateCaption(input),expected);
for (const text of ['','V','SNOWFLAKE','WWWWWWWWWW','SÃO-MÜ 27']) {
  const canvas={width:1296,height:232};
  let ink;
  const ctx={
    canvas,createLinearGradient:()=>({addColorStop(){}}),fillRect(){},save(){},restore(){},
    measureText(t){
      this.left=4;this.right=Number(t.startsWith("W")?182:132)*t.length;
      this.top=t.includes('Ã')?180:125;this.bottom=4;
      return {actualBoundingBoxAscent:this.top,actualBoundingBoxDescent:this.bottom,
        actualBoundingBoxLeft:this.left,actualBoundingBoxRight:this.right};
    },
    scale(x,y){this.sx=x;this.sy=y},translate(x,y){this.x=x;this.y=y},
    fillText(t,x,y){ink=[this.x+(x-this.left)*this.sx,this.x+(x+this.right)*this.sx,
                        this.y+(y-this.top)*this.sy,this.y+(y+this.bottom)*this.sy]}
  };
  drawPlate(ctx,text);
  if (!text) {assert.equal(ink,undefined); continue}
  const [l,r,t,b]=ink;
  assert.ok(Math.abs(l+r-canvas.width)<.001 && Math.abs(t+b-canvas.height)<.001,'optical centring');
  assert.ok(l>=canvas.width*.059 && t>=canvas.height*.179,'margin');
}
console.log('Rear plate · 82 original vertices, separate lamp trim, 37 hinge poses and 5 caption layouts verified.');
