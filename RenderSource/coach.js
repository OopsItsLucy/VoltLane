import * as T from 'three';
import {assetId,loadParts} from './shell.js';
import {mirrors} from './mirrors.js';
import {fitFascia} from './fascia.js';
import {attachSignals} from './signals.js';
import {fitAccents} from './signature.js';
const V=(...p)=>new T.Vector3(...p);
export const seriesNames=['classic3','highland','originalY','juniper','standardY','longY','noseS','classicS','refreshS','classicX','refreshX','truck'];
// The measurements are per mesh in metres. +Z points towards the rear.
const specs={
 classic3:[1,0,[-.8117,.8733,1.93],[0,.727,2.281]],
 HL:[1,0,[-.771,.914,1.94],[0,.785,2.318]],
 SP:[1.084,.011,[-.834,.845,2.058],[0,.763,2.401]],
 X2:[1.122,.224,[-.926,1.041,2.059],[0,.925,2.484]],
 J:[1.047,.212,[-.794,1.036,1.96],[0,.512,2.369]],
 Y:[1.045,.178,[-.761,.971,1.929],[0,.793,2.318]],
 SA:[1.082,.04,[-.810,.925,1.948],[0,.789,2.41]],
 XF:[1.116,.212,[-.924,1.05,2.1],[0,.914,2.462]],
 CT:[1.229,.304,[-.945,1.064,2.169],[0,.656,2.667]]
};
// Rear deck traced from each model. Do not bend the hatch or rear glass.
const decks={
 J:[[1265,2355],[1264,2353],[1262,2346],[1258,2326],[1253,2301],[1246,2267],[1234,2208],[1211,2177],[1182,2136]],
 HL:[[1060,2304],[1059,2299],[1056,2281],[1052,2257],[1046,2230],[1038,2190],[1025,2143],[1011,2113],[995,2081]],
 SP:[[1042,2428],[1041,2423],[1037,2409],[1032,2388],[1027,2369],[1020,2342],[1011,2309],[997,2283],[990,2261]],
 Y:[[1169,2356],[1168,2350],[1165,2331],[1160,2303],[1155,2264],[1145,2202],[1133,2115],[1128,2078],[1121,2050]],
 SA:[[1054,2411],[1048,2395],[1042,2375],[1036,2350],[1030,2321],[1025,2291],[1022,2258],[1019,2242],[1015,2232]]
};
export function profile(name,edition='base') {
 const id=seriesNames.includes(name)?name:'classic3';
 const asset=assetId(id),[field,roof,port,plate]=specs[asset||'classic3'];
 const truck=id==='truck',S=id.endsWith('S'),X=id.endsWith('X'),Y=asset==='Y'||asset==='J';
 const fresh=asset==='J',sport=edition==='performance'||edition==='plaid'||edition==='beast';
 const stretch=id==='longY'?1.058:1;
 const deck=decks[asset]?.map(([y,z],i)=>[[0,.115,.225,.32,.4,.48,.56,.61,.66][i]*(asset==='Y'?.878:asset==='SA'?.934:1),y/1000*(asset==='SA'?1.046:1)-.006,(z/1000-.009)*stretch]);
 return {id,edition,S,X,Y,fresh,truck,fixedPlate:fresh||truck,nativeCabin:truck||fresh||['HL','X2','XF'].includes(asset),sport,stretch,roof,port:V(...port).multiply(V(1,1,stretch)),registration:V(...plate).multiply(V(1,1,stretch)),field:field*stretch,asset,deck};
}
export function platePoint(p,compact) {
 if(!compact||p.y>.807)return p;
 const x=p.x,y=p.y;
 p.x=x*.594;
 p.y=.729+(y-.727)*1.58;
 p.z+=.011+Math.abs(x)*.062-(y-.727)*.026;
 return p;
}
function partsAtRest(model,lip){
 model.updateMatrixWorld(true);
 const parts=[];
 model.traverse(o=>{
   if(!o.isMesh||o===lip)return;
   const source=o.geometry,matrix=o.matrixWorld.clone(),plate=o.name.includes('platnomor');
   const axle=/^wheels|^hub_|^suspensi/.test(o.name);
   const inner=/^(Seat_|Putih|Carpet|chromeBELT|texture_Leather|movsteer_|interior_|dashboard|steering)/.test(o.name);
   parts.push({o,source,matrix,inv:matrix.clone().invert(),plate,axle,inner,visible:o.visible,parent:o.parent,pose:o.matrix.clone(),auto:o.matrixAutoUpdate});
 });
 return parts;
}
function fit(part,c,compact,wheels){
 const {o,source,matrix,inv,plate,axle,inner,visible}=part;
 if(o.geometry!==source)o.geometry.dispose();
 o.geometry=source;
 if(!axle)o.visible=visible;
 if(o.name.startsWith('suspensi')){o.visible=!c.asset&&visible;return}
 const caliper=o.name.startsWith('hub_');
 if(!c.asset&&!caliper&&(!plate||!compact))return;
 if(c.asset&&!axle&&(!inner||c.nativeCabin)&&!plate){o.visible=false;return}
 const geo=source.clone(),old=source.attributes.position;
 const pos=new T.Float32BufferAttribute(new Float32Array(old.count*3),3),p=V();
 for(let i=0;i<old.count;i++){
   p.fromBufferAttribute(old,i).applyMatrix4(matrix);
   if(plate){
     platePoint(p,compact);
     if(c.asset){
       p.z=.157*(p.z-2.283)-p.x*p.x*(c.truck?0:c.fresh?.049:.179)+.004+(c.fresh?.12*(p.y-.727):0);
       p.y-=.727;p.add(c.registration);
     }
   } else if(axle){
     const back=p.z>0,original=back?1.301:-1.559;
     const [,y,z,edge,r]=wheels?.[+back]??[0,.34,original,.956,.334];
     // Calipers stay centred on the disc regardless of the tire diameter.
     const radius=caliper?Math.min(r,.342):r;
     const sy=caliper&&!back?(c.sport?.765:.665):1;
     const dz=caliper?(back?-.019:c.sport?.009:.004):0;
     p.x*=edge/.956;p.y=y+(p.y-.34)*sy*radius/.334;
     p.z=z*c.stretch+(p.z-original+dz)*radius/.334;
   } else {p.y+=.604*c.roof;p.z*=c.stretch}
   p.applyMatrix4(inv);pos.setXYZ(i,p.x,p.y,p.z);
 }
 geo.setAttribute('position',pos);geo.computeBoundingBox();geo.computeBoundingSphere();o.geometry=geo;
}
const shift=(p)=>new T.Matrix4().makeTranslation(p.x,p.y,p.z);
function rotate(p,r){return shift(p).multiply(r).multiply(shift(p.clone().negate()))}
export function coachworks(model,scene,surface,lip,drive,charger,hinges) {
 const parts=partsAtRest(model,lip);
 const rest=new Map();
 for(const h of hinges){
   if(h.node)rest.set(h.key,{basis:h.node.matrix.clone(),world:h.node.matrixWorld.clone(),parentInv:h.node.parent.matrixWorld.clone().invert()});
 }
 const holders=scene.children.filter(n=>n.name==='VoltLaneCaliperMount'||n.name==='VoltLaneAxle')
    .map(node=>({node,original:node.position.clone()}));
 const dimensions=drive.axles.map(a=>a.radius);
 const originalPlate=rest.get('trunk').world.clone().invert();
 const plateLocal=V(),portDelta=V(),modelInverse=model.matrixWorld.clone().invert();
 let mirrorsRig,prior,extras=[],shape=profile('classic3');
 const wings=new Map();
 function attach(owner,mesh){
    const target=hinges.find(h=>h.key===owner)?.node??model;
    const basis=rest.get(owner)?.world??model.matrixWorld;
    mesh.updateMatrix();
    mesh.matrix.premultiply(new T.Matrix4().makeScale(1,1,shape.stretch));
    mesh.matrix.premultiply(basis.clone().invert());
    mesh.matrixAutoUpdate=false;
    target.add(mesh);
    if(owner.startsWith('wing'))wings.set(mesh,{side:owner==='wingL'?-1:1,base:mesh.matrix.clone()});
    extras.push(mesh);
    return mesh;
 }
 function clear(){
    const preserve=new Set([...Object.values(surface),...parts.map(p=>p.o.material)]);
    for(const n of extras){
      n.removeFromParent();
      n.traverse(o=>{
        if(o.geometry)o.geometry.dispose();
        if(o.material&&!preserve.has(o.material))o.material.dispose();
      });
    }
    extras=[];wings.clear();
 }
 function set(data){
    const key=[data.series,data.edition,!!data.plateArt?.compact].join(':');
    if(prior===key)return;
    clear();shape=profile(data.series,data.edition);
    const c=shape;
    mirrorsRig=mirrors(c);
    const wheels=c.asset?loadParts(c,surface,(owner,mesh)=>{
      mirrorsRig.split(mesh);return attach(owner,mesh);
    }):null;
    c.wheels=wheels;
    for(const entry of parts){
      if(entry.plate){
        const o=entry.o;
        if(c.fixedPlate){
          model.add(o);o.matrix.multiplyMatrices(modelInverse,entry.matrix);o.matrixAutoUpdate=false;
        }else{
          entry.parent.add(o);o.matrix.copy(entry.pose);o.matrixAutoUpdate=entry.auto;
        }
        o.matrixWorldNeedsUpdate=true;
      }
      fit(entry,c,!!data.plateArt?.compact,wheels);
      if(!c.asset)mirrorsRig.split(entry.o,entry.matrix);
    }
    for(const {node,original} of holders){
       node.position.copy(original);node.scale.setScalar(1);
       if(wheels){
        const [,y,z,edge,r]=wheels[+(original.z>0)];
        node.position.set(original.x*edge/.956,y,z*c.stretch);
        node.scale.set(node.name==='VoltLaneAxle'?edge/.956:r/.334,r/.334,r/.334);
       }
    }
    drive.axles.forEach((a,i)=>a.radius=wheels?wheels[+(a.pivot.position.z>0)][4]:dimensions[i]);
    plateLocal.copy(c.registration).applyMatrix4(originalPlate);
    portDelta.copy(c.port).sub(V(-.8117,.8733,1.93));
    charger.relocate(c.port);
    if(lip)lip.reshape(p=>p,c.id,c.edition,c.deck);
    mirrorsRig.attachTo(attach);
    fitAccents(c,surface,attach);
    attachSignals(c,surface,attach);
    fitFascia(c,attach);
    for(const h of hinges){
      if(!h.node)continue;
      const base=rest.get(h.key);
      h.node.matrixAutoUpdate=!c.asset;
      h.node.matrix.copy(base.basis);
      base.basis.decompose(h.node.position,h.node.quaternion,h.node.scale);
      h.node.matrixWorldNeedsUpdate=true;
    }
    prior=key;
 }
 function animate(fold=0){
   mirrorsRig?.pose(fold);
   if(!shape.asset)return;
   for(const h of hinges){
     if(!h.node)continue;
     const a=h.p,base=rest.get(h.key);
     const side=h.key.endsWith('L')?-1:1,rear=h.key.startsWith('doorR');
     const c=shape,w=c.truck?.905:c.X?.956:c.S?.932:c.Y?.888:.87;
     let change;
     if(c.X&&rear){
       const root=V(side*.117,1.632,.887),ankle=V(side*.669,1.542,.866);
       const swing=rotate(root,new T.Matrix4().makeRotationZ(side*a*.97));
       for(const [mesh,info] of wings){
          if(info.side!==side)continue;
          mesh.matrix.copy(modelInverse).multiply(swing).multiply(model.matrixWorld).multiply(info.base);
          mesh.matrixWorldNeedsUpdate=true;
       }
       change=swing.multiply(rotate(ankle,new T.Matrix4().makeRotationZ(-side*a*.42)));
     }else if(h.key.startsWith('door')){
       change=rotate(V(w*side,.803,(c.truck ? (rear?-.276:-1.295):c.fresh ? (rear?.23:-.995) : (rear?.21:-1.012))*c.stretch),new T.Matrix4().makeRotationY(side*(rear?.935:.967)*a));
     }else if(h.key==='trunk'){
       const pivot=c.truck?V(0,.728,2.76):c.fresh?V(0,1.505,1.312*c.stretch):V(0,c.X?1.544:c.Y?1.435:c.S?1.34:1.074,c.id==='highland'?1.748:c.X?1.412:1.293*c.stretch);
       change=rotate(pivot,new T.Matrix4().makeRotationX((c.truck?1:-1)*1.021*a));
     }else{
       change=rotate(c.truck?V(0,1.322,-2.083):V(0,.884+c.roof*.654,-1.23*c.stretch),new T.Matrix4().makeRotationX(a*.991));
     }
     h.node.matrix.copy(base.parentInv).multiply(change).multiply(base.world);h.node.matrixWorldNeedsUpdate=true;
   }
 }
 function neutral(clone,h){
   const part=clone.getObjectByName(h.node.name);
   if(!part)return;
   part.matrixAutoUpdate=false;
   part.matrix.copy(rest.get(h.key).basis);
   part.matrixWorldNeedsUpdate=true;
   for(const [mesh,info] of wings){
     const closed=clone.getObjectByName(mesh.name);
     if(closed){closed.matrix.copy(info.base);closed.matrixWorldNeedsUpdate=true}
   }
 }
 return {get shape(){return shape},set,plateLocal,portDelta,animate,neutral};
}
