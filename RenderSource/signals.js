import * as T from 'three';
import {inserts,optics} from './signal-data.js';

export function signalMaterials(surface){
  surface.signalLens=new T.MeshBasicMaterial({vertexColors:true,toneMapped:false});
  surface.signalGlow=new T.MeshBasicMaterial({transparent:true,vertexColors:true,opacity:.58,
    depthWrite:false,toneMapped:false,blending:T.AdditiveBlending});
  surface.hatchSignal=surface.signalLens.clone();
  surface.hatchGlow=surface.signalGlow.clone();
  surface.lowerSignal=surface.signalLens.clone();
  surface.lowerGlow=surface.signalGlow.clone();
  illuminate(surface,false,false);
}

// Highland and Juniper move the indicator to the bumper when the rear lid rises.
export function illuminate(surface,lit,hatchOpen){
 surface.signalLens.visible=surface.signalGlow.visible=lit;
 surface.hatchSignal.visible=surface.hatchGlow.visible=lit&&!hatchOpen;
 surface.lowerSignal.visible=surface.lowerGlow.visible=lit&&hatchOpen;
}

// The original meshes have no opaque lamp buckets behind the lenses.
// Baffle the far side so a flash cannot leak through the cabin or roof.
export function shieldSignals(surface,camera,look){
 const lamps=surface.emitters;
 if(!lamps||!surface.signalLens.visible)return;
 const x=camera.position.x-look.x,z=camera.position.z-look.z;
 const norm=Math.hypot(x,z);
 for(const {core,glow,side,end} of lamps){
   const permitted=(end?z:-z)>=-.28*norm && x*side>=-.76*norm;
   core.visible=glow.visible=permitted;
 }
}

// Measured upper edge, optical centre and lower edge at 7 mm intervals.
// A single-sided strip follows the lens even as it wraps onto the wing.
function diffuser(rows,side,halo,red=false){
 const positions=[],indices=[],colors=[];
 const sections=halo?[-1.95,-1.36,-1,1,1.36,1.95]:[-1,-.81,-.44,0,.44,.81,1];
 const tints=halo?(red?[0,0x3e0000,0xef2306]:[0,0x602500,0xfc7b03])
                   :(red?[0xf02208,0xff3922,0xff6553,0xff8069]:[0xff7804,0xff9d07,0xffc333,0xffd865]);
 const palette=tints.map(t=>new T.Color(t));
 const n=sections.length;
 for(const [i,row] of rows.entries()){
   const mid=new T.Vector3().fromArray(row,3);
   for(const [k,f] of sections.entries()){
     const edge=new T.Vector3().fromArray(row,f<0?0:6);
     const size=Math.min(Math.abs(f),1+53/Math.max(1,edge.distanceTo(mid)));
     const p=edge.lerp(mid,1-size).multiplyScalar(.0001);
     positions.push(p.x,p.y,p.z);
     const c=palette[Math.min(k,n-1-k)];
     colors.push(c.r,c.g,c.b);
     const j=i*n+k;
     // Keep the halo outside the luminous core. Overlapping coplanar
     // triangles produce a noisy flicker even with depth writes disabled.
     if(i&&k&&!(halo&&k===n/2)){
       if(side===-1)indices.push(j-n-1,j-n,j,j-n-1,j,j-1);
       else indices.push(j-n-1,j,j-n,j-n-1,j-1,j);
     }
   }
 }
 const g=new T.BufferGeometry();
 g.setAttribute('position',new T.Float32BufferAttribute(positions,3));
 g.setAttribute('color',new T.Float32BufferAttribute(colors,3));
 g.setIndex(indices);return g;
}

// The two X meshes omit the slim marker inside the bumper aperture.
// Recess the diffuser into a smoked surround, including the end returns.
function housing(rows,side){
 const pts=[],index=[],colors=[];
 const sections=[[-.04,-45,0x05070a],[0,-3,0x13181e],[.08,-1.7,0x343b46],
                 [.25,-1.6,0x0d1523],[.58,-1.6,0x161b23],[.68,-1.6,0x535f73],
                 [.72,-1.6,0x2a3749],[.87,-1.6,0x080d14],[1,-3,0x15181f],[1,-46,0x080c12]];
 const n=sections.length;
 for(const [i,row] of rows.entries()){
   const top=new T.Vector3().fromArray(row);
   for(const [k,[f,offset,tint]] of sections.entries()){
     const p=new T.Vector3().fromArray(row,3).lerp(top,1-f).multiplyScalar(.0001);
     p.z-=offset*.001;
     p.x+=offset*.00065*side;
     pts.push(...p.toArray());colors.push(...new T.Color(tint).toArray());
     const j=i*n+k;
     if(i&&k)index.push(j-n-1,j-n,j,j-n-1,j,j-1);
   }
 }
 for(const i of [0,(rows.length-1)*n]){
   for(let j=2;j<n;j++)index.push(i,i+j-1,i+j);
 }
 const g=new T.BufferGeometry();
 g.setAttribute('position',new T.Float32BufferAttribute(pts,3));
 g.setAttribute('color',new T.Float32BufferAttribute(colors,3));
 g.setIndex(index);g.computeVertexNormals();
 const unit=new T.Mesh(g,new T.MeshStandardMaterial({vertexColors:true,metalness:.27,roughness:.29,side:T.DoubleSide}));
 unit.name='VoltLaneFrontHousing';
 return unit;
}
export function attachSignals(shape,surface,attach){
 const key=shape.asset||'M3',traces=optics[key];
 surface.emitters=[];
 if(!traces||!surface.signalLens)return;
 for(const [end,paths] of traces.entries()){
   const hatch=traces.length===3&&end===1,lower=end===2;
   const owner=hatch?'trunk':'shell';
   const group=new T.Group();
   const lens=hatch?surface.hatchSignal:lower?surface.lowerSignal:surface.signalLens;
   const light=hatch?surface.hatchGlow:lower?surface.lowerGlow:surface.signalGlow;
   group.name=lower?'VoltLaneLowerTurn':end?'VoltLaneRearTurn':'VoltLaneFrontTurn';
   for(const [i,rows] of paths.entries()){
     const side=i*2-1;
     const red=key==='CT'&&end===1;
     const core=new T.Mesh(diffuser(rows,side,false,red),lens);
     const glow=new T.Mesh(diffuser(rows,side,true,red),light);
     core.renderOrder=4;glow.renderOrder=8;
     group.add(core,glow);
     surface.emitters.push({core,glow,side,end});
     if(!end&&shape.X)attach(owner,housing(inserts[key][i],side));
   }
   attach(owner,group);
 }
}
