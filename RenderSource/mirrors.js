import * as T from 'three';
import {metal} from './signature.js';
import {bearing,section} from './mirrorJoint.js';

// One swivel per door. Bounds and pivots are in body coordinates (mm).
// Only partition triangles on a body change. Moving a mirror requires
// two ordinary transforms and never re-uploads a vertex buffer.
const rig={
 //   stem end, housing start, y range, z range, hinge x,y,z, sweep, stem material
 M3: [861,888,854,1020,-951,-589, 916,869,-741,1.25,'movsteer'],
 HL: [822,849,899,1056,-920,-529, 880,908,-681,1.16,'b'],
 Y:  [777,804,996,1165,-928,-542, 834,1013,-716,1.26,'k'],
 J:  [858,894,1067,1246,-940,-605, 920,1082,-766,1.22,'k'],
 SA: [889,921,978,1130,-780,-439, 947,981,-627,1.20,'p'],
 SP: [853,875,927,1090,-787,-425, 918,940,-593,1.14,'b'],
 XF: [872,897,1071,1290,-781,-402, 946,1097,-582,1.105,'K'],
 X2: [916,948,1055,1232,-1004,-659, 979,1063,-818,1.17,'b'],
 CT: [0,0,0,0,0,0, 1033,1344,-1114,1.33,'']
};
const classic=/^door_(?:lf|rf)_(?:movsteer_|mirror_|primary_)/;
const names=['VoltLaneMirrorL','VoltLaneMirrorR'];
export function neutralMirrors(model){
 for(const name of names)model.getObjectByName(name)?.rotation.set(0,0,0);
}
export function mirrorTarget(data,previous){
 if(data.inGear===true||Math.abs(data.metres||0)>.05)return 0;
 return typeof data.locked==='boolean'?Number(data.locked):previous;
}
function extract(src,selected,matrix){
 const ids=[],remap=new Map();
 const indices=selected.map(i=>{
   if(!remap.has(i)){remap.set(i,ids.length);ids.push(i)}
   return remap.get(i);
 });
 const group=new T.BufferGeometry();
 for(const [name,attr] of Object.entries(src.attributes)){
   const n=attr.itemSize,bytes=new Float32Array(ids.length*n);
   ids.forEach((v,i)=>{for(let k=0;k<n;k++)bytes[n*i+k]=attr.getComponent(v,k)});
   group.setAttribute(name,new T.BufferAttribute(bytes,n));
 }
 if(matrix){
    if(matrix.determinant()<0)for(let i=0;i<indices.length;i+=3)
       [indices[i],indices[i+1]]=[indices[i+1],indices[i]];
    group.applyMatrix4(matrix);
 }
 group.setIndex(indices);return group;
}
// The truck shell has no exterior mirrors. Taper the rear of the shell,
// inset the glass behind a bevel and carry the hinge on a closed wedge.
function truckHousing(mount,side){
 const black=metal(0x171b20,.36,.33),seal=metal(0x080b10,.44,.17),glass=metal(0x8597ae,.125,.86);
 const {base,body}=mount;
 function bevel(parent,label,shape,depth,r,material,transform){
   const g=new T.ExtrudeGeometry(shape,{depth,bevelEnabled:true,bevelSize:r,bevelThickness:r,bevelSegments:3,curveSegments:5});
   const a=g.attributes.position;
   for(let i=0;i<a.count;i++){
     const [x,y,z]=transform(a.getX(i),a.getY(i),a.getZ(i));a.setXYZ(i,side*x,y,z);
   }
   if(side<0){
     for(let i=0;i<a.count;i+=3){
       const x=a.getX(i),y=a.getY(i),z=a.getZ(i);
       a.setXYZ(i,a.getX(i+1),a.getY(i+1),a.getZ(i+1));a.setXYZ(i+1,x,y,z);
     }
   }
   g.computeVertexNormals();
   const part=new T.Mesh(g,material);part.name=label;parent.add(part);
 }
 const stem=new T.Shape();
 stem.moveTo(.933,1.303);stem.lineTo(.949,1.330);stem.lineTo(1.043,1.338);
 stem.lineTo(1.056,1.332);stem.lineTo(1.059,1.321);stem.lineTo(1.043,1.316);stem.closePath();
 bevel(base,'MirrorArmEnd',stem,.092,.002,black,(x,y,z)=>[x,y,-1.114+(z-.046)*(1.33-6.5*(x-.933))]);
 const shell=new T.Shape();
 shell.moveTo(.003,.026);shell.lineTo(.004,.138);shell.quadraticCurveTo(.004,.163,.025,.154);
 shell.lineTo(.202,.063);shell.quadraticCurveTo(.215,.057,.215,.044);
 shell.lineTo(.215,.027);shell.lineTo(.202,.007);shell.quadraticCurveTo(.197,.002,.190,.002);
 shell.lineTo(.022,.002);shell.quadraticCurveTo(.015,.002,.012,.008);shell.closePath();
 const plate=(x,y,z)=>[1.001+x,1.345+y,-1.082+z+x*.14];
 bevel(body,'Mirror-truck',shell,.076,.003,black,(x,y,z)=>{
    const tail=Math.max(0,1-z/.076);
    return plate(x+(.082-x)*tail*.10,y+(.043-y)*tail*.23,z-.076);
 });
 bevel(body,'MirrorSeal',shell,.003,.0015,seal,(x,y,z)=>plate(.004+x*.962,.004+y*.943,z+.003));
 bevel(body,'MirrorGlass',shell,.0015,.0011,glass,(x,y,z)=>plate(.01+x*.901,.010+y*.846,z+.007));
}
// A few of the cover's front-facing edges were welded to downward-facing
// bevel normals in the source. Keep the bevel sharp without dark triangles.
function smoothCover(geometry){
 const {position:p,normal:n,contactShade:shade}=geometry.attributes;
 const v=new T.Vector3();
 for(let i=0;i<p.count;i++){
   const x=Math.abs(p.getX(i)),z=p.getZ(i),y=p.getY(i);
   if(x<.815||x>.966||z>-.757+(x-.820)*.70||y>1.060||n.getY(i)>-.3)continue;
   const slope=T.MathUtils.lerp(.27,.73,T.MathUtils.smoothstep(x,.814,.85));
   v.set(Math.sign(p.getX(i))*slope,.147,-1).normalize();
   n.setXYZ(i,v.x,v.y,v.z);
   if(shade)shade.setX(i,.061);
 }
}
// The legacy Y and the later S assets keep the stalk in the body batch.
// Assign its complete connected island to the door, including the portion
// inward of our cut. Do not collect neighbouring window or pillar trim.
function doorRoots(positions,indices,selected){
 const roots=Int32Array.from({length:positions.count},(_,i)=>i);
 function root(i){
   while(roots[i]!==i){roots[i]=roots[roots[i]];i=roots[i]}
   return i;
 }
 const seams=new Map(),sides=new Int8Array(positions.count);
 for(let i=0;i<positions.count;i++){
   const key=positions.getX(i)+','+positions.getY(i)+','+positions.getZ(i);
   if(seams.has(key))roots[i]=seams.get(key);
   else seams.set(key,i);
 }
 for(let i=0;i<indices.length;i+=3){
   const a=root(indices[i]);
   roots[root(indices[i+1])]=a;
   roots[root(indices[i+2])]=a;
 }
 for(let i=0;i<selected.length;i++)if(selected[i])sides[root(i)]=selected[i];
 return i=>sides[root(i)];
}
function earlyCover(mount,kit,paint){
 const {pivot,body,side}=mount,axis=pivot.position;
 const finish={paint,glass:metal(0xb9c4cf,.19,.91),trim:metal(0x646e7c,.21,.78)};
 for(const [kind,vertices,source] of kit){
    const geometry=new T.BufferGeometry(),indices=source.slice();
    const points=[],normals=[],normal=new T.Vector3();
    const sx=.96,sy=.965,sz=.935;
    for(let i=0;i<vertices.length;i+=6){
       points.push(axis.x+side*sx*vertices[i]*.0001,axis.y+sy*vertices[i+1]*.0001,axis.z+sz*vertices[i+2]*.0001);
       normal.set(side*vertices[i+3]/sx,vertices[i+4]/sy,vertices[i+5]/sz).normalize();
       normals.push(normal.x,normal.y,normal.z);
    }
    if(side<0)for(let i=0;i<indices.length;i+=3)[indices[i+1],indices[i+2]]=[indices[i+2],indices[i+1]];
    geometry.setAttribute('position',new T.Float32BufferAttribute(points,3));
    geometry.setAttribute('normal',new T.Float32BufferAttribute(normals,3));
    geometry.setIndex(indices);
    const mesh=new T.Mesh(geometry,finish[kind]);mesh.name='Mirror-S-'+kind;body.add(mesh);
 }
}
export function mirrors(c){
 const key=c.asset||'M3', [shoe,cut,y0,y1,z0,z1,px,py,pz,angle,stem]=rig[key];
 const mounts=[-1,1].map((side,i)=>{
    const base=new T.Group(),pivot=new T.Group(),body=new T.Group();
    pivot.name=names[i];pivot.position.set(px*side,py,pz).multiplyScalar(.001);
    body.position.copy(pivot.position).negate();
    base.add(pivot);pivot.add(body);
    const mount={side,base,pivot,body};
    bearing(mount,pivot.position,c.truck?.026:.023);
    if(c.truck)truckHousing(mount,side);
    return mount;
 });
 function split(mesh,matrix=null){
   if(c.truck)return;
   if(matrix ? !classic.test(mesh.name) :
      !/^VLModel-doorF[LR]:[pbckKl]$/.test(mesh.name)&&
      !(key==='Y'&&/^VLModel-shell:[kc]$/.test(mesh.name))&&
      !(key==='SP'&&mesh.name==='VLModel-shell:b'))return;
   const src=mesh.geometry,ps=src.attributes.position,count=ps.count;
   const indices=src.index?.array||Uint32Array.from({length:count},(_,i)=>i);
   const joined=matrix ? mesh.name.includes(stem) :
      key==='Y'?mesh.name==='VLModel-shell:k':
      key==='SP'?mesh.name==='VLModel-shell:b':mesh.name.endsWith(':'+stem);
   const v=new T.Vector3(),inside=new Int8Array(count),axial=new Float32Array(count);
   let any=false;
   for(let i=0;i<count;i++){
      v.fromBufferAttribute(ps,i);if(matrix)v.applyMatrix4(matrix);
      const x=v.x*1000,y=v.y*1000,z=v.z*1000;
      axial[i]=Math.abs(x);
      if(axial[i]>(joined?shoe:cut)&&y>y0&&y<y1&&z>z0&&z<z1){inside[i]=Math.sign(x);any=true}
   }
   if(!any)return;
   const batches=[[],[],[]],fixedRoots=[[],[],[]],cuts=new Map();
   const anchor=joined&&(key==='Y'||key==='SP')?doorRoots(ps,indices,inside):null;
   const flip=matrix&&matrix.determinant()<0;
   const nm=matrix&&new T.Matrix3().getNormalMatrix(matrix);
   function vertex(i){
     const pos=new T.Vector3().fromBufferAttribute(ps,i);
     const n=new T.Vector3().fromBufferAttribute(src.attributes.normal,i);
     if(matrix){pos.applyMatrix4(matrix);n.applyNormalMatrix(nm)}
     return {pos,n};
   }
   for(let i=0;i<indices.length;i+=3){
      const a=indices[i],b=indices[i+1],d=indices[i+2];
      const side=inside[a]||inside[b]||inside[d];
      if(!side){
        const root=anchor?.(a);
        (root?fixedRoots[1+root]:batches[1]).push(a,b,d);
        continue;
      }
      const lo=Math.min(axial[a],axial[b],axial[d]),hi=Math.max(axial[a],axial[b],axial[d]);
      if(!joined||lo>=cut){batches[side+1].push(a,b,d);continue}
      if(!cuts.has(side)){
        const m=mounts[side<0?0:1];
        cuts.set(side,[section(m,false,shoe*.001,mesh.material),key==='SA'?null:section(m,true,cut*.001,mesh.material)]);
      }
      const [fixed,movable]=cuts.get(side);
      const tri=(flip?[a,d,b]:[a,b,d]).map(vertex);
      if(lo<shoe)fixed.clip(tri);
      if(hi>cut)movable?.clip(tri);
   }
   for(const pair of cuts.values())for(const item of pair)item?.finish();
   if(batches[1].length===indices.length)return;
   for(const {body,side,base} of mounts){
      if(fixedRoots[side+1].length){
         const foot=new T.Mesh(extract(src,fixedRoots[side+1]),mesh.material);
         foot.name='MirrorDoorTrim';base.add(foot);
      }
      const selected=batches[side+1];
      if(!selected.length)continue;
      if(key==='SA'){
        if(joined)earlyCover(mounts[side<0?0:1],mesh.userData.mirrorKit,mesh.material);
        continue;
      }
      // A black trim selection must not turn the reflective face black.
      const glass=key==='XF'?mesh.name.endsWith(':k'):mesh.name.endsWith(':c');
      const finish=glass?metal(0xb9c4cf,.19,.91):mesh.material;
      const moving=new T.Mesh(extract(src,selected,matrix),finish);
      if(key==='Y'&&mesh.name.endsWith(':p'))smoothCover(moving.geometry);
      moving.name='Mirror-'+mesh.name;body.add(moving);
   }
   if(matrix)mesh.geometry=src.clone();
   mesh.geometry.setIndex(batches[1]);
 }
 function attachTo(add){
   for(const {side,base} of mounts)add(side<0?'doorFL':'doorFR',base);
 }
 function pose(value){
   for(const {pivot,side} of mounts)pivot.rotation.set(c.truck?0:-value*.14,-side*value*angle,0,'XYZ');
 }
 return {split,attachTo,pose};
}
