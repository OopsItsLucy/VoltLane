import * as T from 'three';

// The original plate follows the curve of the boot. The two small bulbs
// above the recess share its mesh. Keep their original material and indices.
export function plateSurface(model) {
  const boot = model.getObjectByName('boot_dummy');
  const face = boot?.getObjectByName('platnomor_platnomor1_0');
  const letters = boot?.getObjectByName('platnomor_platnomor2_0');
  if (!face || !letters || !face.geometry.index) return;
  face.updateWorldMatrix(true, false);
  const geom = face.geometry;
  const vertices = geom.getAttribute('position');
  const points = Array.from({length:vertices.count}, (_,i) =>
    new T.Vector3().fromBufferAttribute(vertices,i).applyMatrix4(face.matrixWorld));
  // Measured on the closed, upright model. Bulbs start at 823 mm.
  const isFace = p => p.y < .8;
  const skin = points.filter(isFace);
  if (!skin.length) return;
  const bounds = new T.Box3().setFromPoints(skin);
  const width = bounds.max.x-bounds.min.x;
  if (width < .49 || width > .54) return;
  const uv = new T.BufferAttribute(new Float32Array(vertices.count*2),2);
  // Project along the actual arc. The centre of the pressed metal is about
  // 4 mm higher than the outside corners, at both the top and the bottom.
  for (const [i,p] of points.entries()) {
    if (!isFace(p)) continue;
    const u = (p.x-bounds.min.x)/width;
    const fall = .00415 * Math.pow(2*u-1,2);
    const v = (p.y + fall - .6826)/.089;
    uv.setXY(i, u, T.MathUtils.clamp(v,0,1));
  }
  geom.setAttribute('uv',uv);
  geom.clearGroups();
  for (let k=0;k<geom.index.count;k+=3) {
    const isPlate = isFace(points[geom.index.getX(k)]);
    const slot = isPlate ? 0 : 1;
    const last = geom.groups.at(-1);
    if (last?.materialIndex === slot) last.count += 3;
    else geom.addGroup(k,3,slot);
  }
  letters.visible = false;
  return face;
}

export function plateCaption(raw) {
  return (typeof raw === 'string' ? raw : 'VOLTLANE')
    .normalize('NFC').toUpperCase().replace(/[^A-Z0-9À-ÖØ-ÞĀ-ſ -]/gu,'').trim().slice(0,10);
}

// Fit the ink bounds, including accents and the overhang of e.g. V, not just
// the font baseline. Preserve the full cap height for short & long names.
export function drawPlate(ctx,text,style={},photo){
 const w=ctx.canvas.width,h=ctx.canvas.height,mode=style.theme||'graphite';
 const safe=(s,d)=>/^#[0-9a-f]{6}$/i.test(s)?s:d;
 const ink=safe(style.ink,'#f6faff');
 const fill=safe(style.fill,'#162431');
 const bg=ctx.createLinearGradient(0,0,mode==='aurora'?w:0,h);
 if(mode==='aurora'){
   bg.addColorStop(0,'#614acc');bg.addColorStop(.55,fill);bg.addColorStop(1,'#18aa92');
 }else if(mode==='coast'){
   bg.addColorStop(0,'#ffb065');bg.addColorStop(.54,fill);bg.addColorStop(1,'#79d4ef');
 }else{bg.addColorStop(0,fill);bg.addColorStop(1,fill)}
 ctx.fillStyle=bg;ctx.fillRect(0,0,w,h);
 ctx.save();
 if(mode==='picture'&&photo){
   ctx.drawImage(photo,0,0,w,h);
   ctx.fillStyle='rgba(0,0,0,'+T.MathUtils.clamp((Number(style.shadow)||0)/100,0,.85)+')';
   ctx.fillRect(0,0,w,h);
 }
 let column=0;
 if(mode==='europe'){
   column=h*(style.compact?.37:.51);
   ctx.fillStyle='#153fa6';ctx.fillRect(0,0,column,h);
   ctx.fillStyle='#ffdc50';
   for(let j=0;j<12;j++){
     const a=j*Math.PI/6;ctx.beginPath();
     ctx.arc(column*.5+Math.cos(a)*h*.125,h*.31+Math.sin(a)*h*.125,h*.019,0,Math.PI*2);ctx.fill();
   }
   ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillStyle='white';
   ctx.font='bold '+h*.265+'px Helvetica, Arial, sans-serif';
   ctx.fillText(/^[A-Z]{1,3}$/.test(style.tag)?style.tag:'D',column/2,h*.7,column*.82);
 }
 if(mode==='coast'){
    ctx.fillStyle='#a22638';ctx.textAlign='center';ctx.textBaseline='middle';
    ctx.font='italic bold '+h*.19+'px Georgia, serif';
    ctx.fillText('VoltLane',w/2,h*.16,w*.82);
 }
 if(ctx.strokeRect){
   ctx.lineWidth=h*.018;ctx.strokeStyle=ink+'8c';
   ctx.strokeRect(h*.029,h*.029,w-h*.058,h*.942);
 }
 if(text){
    ctx.fillStyle=ink;ctx.textAlign='left';ctx.textBaseline='alphabetic';
    ctx.font='bold 180px "Helvetica Neue", Arial, sans-serif';
    if(mode==='picture'||mode==='aurora'){
      ctx.shadowColor=ink==='#131721'?'rgba(255,255,255,.9)':'rgba(0,0,0,.98)';ctx.shadowBlur=h*.043;
    }
    const m=ctx.measureText(text);
    const width=m.actualBoundingBoxLeft+m.actualBoundingBoxRight;
    const height=m.actualBoundingBoxAscent+m.actualBoundingBoxDescent;
    const scaleY=h*(style.compact?.48:mode==='coast'?.51:.64)/Math.max(1,height);
    const scaleX=Math.min(scaleY,(w-column)*.88/Math.max(1,width));
    ctx.translate((w+column)/2,h*(mode==='coast'?.58:.5));ctx.scale(scaleX,scaleY);
    ctx.fillText(text,(m.actualBoundingBoxLeft-m.actualBoundingBoxRight)/2,(m.actualBoundingBoxAscent-m.actualBoundingBoxDescent)/2);
 }
 ctx.restore();
}

export function makePlate(model,redraw=()=>{}) {
  const panel = plateSurface(model);
  if (!panel) return ()=>{};
  const canvas = document.createElement('canvas');
  canvas.width = 1296;
  canvas.height = 232;
  const ctx = canvas.getContext('2d');
  let texture = new T.CanvasTexture(canvas);
  texture.colorSpace = T.SRGBColorSpace;
  texture.anisotropy = 8;
  const material = new T.MeshStandardMaterial({map:texture,metalness:.1,roughness:.55});
  panel.material = [material,panel.material];
  let caption,bitmap,source,version=0,style;
  function paint(){
    drawPlate(ctx,caption,style,bitmap);
    texture.needsUpdate=true;
  }
  return (raw,art={})=>{
    const clean=plateCaption(raw);
    const next=JSON.stringify(art);
    if(caption===clean&&next===style?.signature)return;
    caption=clean;style={...art,signature:next};
    if(canvas.width!==(art.compact?464:1296)){
      canvas.width=art.compact?464:1296;
      texture.dispose();
      texture=new T.CanvasTexture(canvas);
      texture.colorSpace=T.SRGBColorSpace;texture.anisotropy=8;
      material.map=texture;material.needsUpdate=true;
    }
    if(art.pixels!==source){
      const token=++version;
      bitmap=null;source=art.pixels;
      if(art.theme==='picture'&&typeof source==='string'&&source.length<=9600&&/^[A-Za-z0-9+/]+=*$/.test(source)){
        const photo=new Image();
        photo.onload=()=>{if(version!==token)return;bitmap=photo;paint();redraw()};
        photo.src='data:image/jpeg;base64,'+source;
      }
    }
    paint();
  };
}
