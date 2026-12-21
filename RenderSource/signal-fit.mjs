// Calibrate against the bundled, unposed outer shells. Coordinates are in mm.
// node signal-fit.mjs --write refreshes the runtime strips. Without --write
// this checks that the fitted surfaces still match the production geometry.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import * as T from 'three';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
import {splitGate} from './truckLights.js';
import {unpack} from './shell.js';
import {model} from './lens-fixture.mjs';

await MeshoptDecoder.ready;
const V=(...xyz)=>new T.Vector3(...xyz);
const at=file=>new URL(file,import.meta.url);

// Front, rear and (on Juniper) lower rear. Each calibration uses a local
// orthographic basis [centre x,y,z, azimuth,elevation], then a trace of
// the optical insert [u,v,half width] in its 650 × 405 mm inspection frame.
const reference={
  M3:[
    [[649,680,-2059,39,14],[[125,271,1],[147,278,5],[200,291,6],[251,294,6],[320,291,6],[392,283,6],[460,269,5],[493,257,2]]],
    [[680,861,2110,34,10],[[256,200,2],[261,198,5],[310,198,5],[361,197,5],[372,198,3]]]
  ],
  HL:[
    [[668,688,-2072,39,14],[[106,243,1],[125,240,4],[214,238,4],[306,234,5],[330,235,5],[355,242,6],[398,239,6],[447,233,6],[510,221,6],[550,203,7],[587,170,7],[626,131,2]]],
    [[655,886,2143,34,10],[[208,246,3],[236,246,7],[328,244,7],[399,241,7],[425,235,2]]],
    [[461,394,2277,22,6],[[208,222,2],[247,212,7],[291,206,8],[341,203,8],[408,200,7.5],[442,197,6],[468,189,2]]]
  ],
  Y:[
    [[654,796,-2023,39,14],[[107,292,2],[134,302,4],[182,319,5],[224,321,5],[293,315,5],[358,305,5],[421,294,4],[457,279,2]]],
    [[613,971,2170,34,10],[[264,202,3],[283,201,5],[367,198,5],[381,198,3]]]
  ],
  J:[
    [[688,767,-2214,39,14],[[126,214,5],[170,215,9],[260,213,10],[345,205,12],[416,195,14],[487,180,14],[551,164,14],[597,132,2]]],
    [[622,1041,2180,28,8],[[257,236,1],[269,234,4.2],[312,233.5,4.4],[343,233.5,4.3],[381,232,4.2],[415,230.5,4.1],[454,229,4.1],[483,227.5,3.8],[491,226,1]]],
    [[632,635,2286,31,9],[[348,298,1],[375,284,10],[398,274,11],[422,258,8],[470,251,8],[539,244,8],[559,232,1]]]
  ],
  SA:[
    [[693,736,-2319,38,12],[[281,293,2],[348,285,5],[420,272,5.5],[503,255,6],[560,239,6],[593,221,6],[626,193,2]]],
    [[689,911,2235,36,9],[[163,214,3],[205,218,7],[260,218,7],[322,218,7],[346,217,5]]]
  ],
  SP:[
    [[704,699,-2182,38,12],[[380,276,1],[414,270,4.7],[462,259,5],[508,242,5],[552,212,5],[584,178,5],[618,132,5],[632,111,1]]],
    [[730,879,2251,35,9],[[225,245,3],[234,245,6],[310,245,6],[367,245,6],[377,245,3]]]
  ],
  XF:[
    [[669,501,-2198,40,9],[[144,270,2],[165,263,7],[221,253,8],[287,241,8],[337,230,8],[376,222,7],[390,220,3]]],
    [[729,1033,2235,35,8],[[224,256,3],[238,256,9],[313,256,9],[362,255,9],[369,255,5]]]
  ],
  X2:[
    [[720,478,-2240,34,9],[[217,208,3],[227,207.5,6.2],[269,205,6.5],[311,203.5,6.5],[348,201,6],[356,201,3]]],
    [[758,1009,2312,35,8],[[258,240,3],[267,240,6],[340,240,6],[405,240,6],[417,240,3]]]
  ],
  CT:[
    [[789,670,-2640,25,7],[[205,206.5,6],[210,206.5,8],[320,206.5,8],[457,206.5,8],[463,206.5,6]]],
    [[840,1380,2835,20,6],[[264,212,10],[267,212,12],[320,210,12],[360,208,12],[364,208,10]]]
  ],
};

function surfaces(key){
 const pieces=[];
 function add(label,g,transform=new T.Matrix4()){
    const points=g.attributes.position;
    const coordinates=Array.from({length:points.count},(_,i)=>
       V().fromBufferAttribute(points,i).applyMatrix4(transform).multiplyScalar(1000));
    pieces.push({label,coordinates,index:g.index?.array||coordinates.map((_,i)=>i)});
 }
 if(key==='M3')model.traverse(o=>{if(o.isMesh)add(o.name,o.geometry,o.matrixWorld)});
 else{
    const [,parts]=JSON.parse(readFileSync(at('Shapes/'+key+'.vlm'),'utf8'));
    for(const [name,value] of Object.entries(parts)){
       const g=unpack(value);
       if(key==='CT'&&name.startsWith('trunk:')){
          const [gate,ends]=splitGate(g);
          add(name,gate);
          add(name.replace('trunk:','shell:'),ends);
       }else add(name,g);
    }
 }
 return pieces;
}

// Intersect an orthographic ray with the outermost triangle, including
// transparent covers. Each side is sampled separately, not mirrored.
function surfaceAt(pieces,side,end,[x,y,z,az,el]){
 const a=T.MathUtils.degToRad(az),e=T.MathUtils.degToRad(el);
 const origin=V(-x,y,z), n=V(-Math.sin(a)*Math.cos(e),Math.sin(e),(end?1:-1)*Math.cos(a)*Math.cos(e));
 const u=V().crossVectors(V(0,1,0),n).normalize(),v=V().crossVectors(n,u);
 const faces=[];
 for(const {label,coordinates,index} of pieces){
   const points=coordinates.map(p=>{
     if(-p.x*side>-180||p.z*(end?1:-1)<1050)return;
     const w=V(-p.x*side,p.y,p.z).sub(origin);
     return V(325+u.dot(w),202.5-v.dot(w),n.dot(w));
   });
   for(let i=0;i<index.length;i+=3){
     const A=points[index[i]],B=points[index[i+1]],C=points[index[i+2]];
     if(!A||!B||!C)continue;
     const left=Math.min(A.x,B.x,C.x),right=Math.max(A.x,B.x,C.x);
     const top=Math.min(A.y,B.y,C.y),bottom=Math.max(A.y,B.y,C.y);
     if(left>650||right<0||top>405||bottom<0)continue;
     const det=(B.y-C.y)*(A.x-C.x)+(C.x-B.x)*(A.y-C.y);
     if(Math.abs(det)>.000001)faces.push({A,B,C,left,right,top,bottom,det,label});
   }
 }
 return (x,y,insert)=>{
   let depth=-Infinity,part;
   for(const f of faces){
      if(x<f.left||x>f.right||y<f.top||y>f.bottom)continue;
      const {A,B,C,det}=f;
      const r=((B.y-C.y)*(x-C.x)+(C.x-B.x)*(y-C.y))/det;
      const s=((C.y-A.y)*(x-C.x)+(A.x-C.x)*(y-C.y))/det;
      if(r<0||s<0||r+s>1)continue;
      const d=A.z*r+B.z*s+C.z*(1-r-s);
      if(d>depth){depth=d;part=f.label}
   }
   if(insert){
     // The Model X shells contain an empty recess between two pieces
     // of trim. Fit the missing auxiliary lens behind the top lip.
     const t=(x-(insert==='XF'?260:280))/100;
     const f=insert==='XF'?108+13*t-10*t*t-.11*(y-245):46-3.85*t-2.17*t*t-.132*(y-205);
     depth=f;
     part='insert';
   }
   assert(Number.isFinite(depth),'no face under '+x+', '+y);
   const p=origin.clone().addScaledVector(u,x-325).addScaledVector(v,202.5-y).addScaledVector(n,depth+.95);
   p.x*=-side;
   return {p,depth,part};
 };
}

function sample(key,pieces,side,end,[basis,trace]){
 const get=surfaceAt(pieces,side,end,basis);
 const insert=end===0&&(key==='XF'||key==='X2')?key:null;
 const arc=new T.CatmullRomCurve3(trace.map(p=>V(...p)));
 const count=Math.ceil(arc.getLength()/7);
 const rows=[];
 const parts=new Set();
 let last,drop=0;
 for(let j=0;j<=count;j++){
   const t=j/count;
   const {x,y,z}=arc.getPointAt(t),d=arc.getTangentAt(t);
   const cross=new T.Vector2(-d.y,d.x).setLength(z);
   const at=f=>get(x+cross.x*f,y+cross.y*f,insert);
   const strip=[-1,0,1].map(at);
   for(const hit of strip)parts.add(hit.part);
   const [lo,mid,hi]=strip.map(q=>q.p);
   const max=last?Math.max(...strip.map((hit,k)=>Math.abs(hit.depth-last[k].depth))):0;
   const sag=mid.distanceTo(lo.clone().lerp(hi,.5));
   assert(max<12,key+' discontinuous lens depth');
   drop=Math.max(drop,sag);last=strip;
   rows.push([lo,mid,hi].flatMap(p=>p.toArray().map(mm=>Math.round(mm*10))));
 }
 // A trim change must not pull a point onto the bumper, charging door
 // or sheet metal. The primary Juniper slit has a chrome backing.
 assert(drop<1.6,key+' cross-section curvature');
 const allowed=key==='M3'?/^tembus_(depan_ok|belakang)_tembus_red0_0$/:
   insert?/^insert$/:key==='J'&&end===1?/^trunk:[jc]$/:
   key==='HL'&&end===1?/^trunk:R$/:/^shell:[rtR]$/;
 for(const part of parts)assert(allowed.test(part),key+' misplaced lamp on '+part);
 return rows;
}
// Endpoint pairs of the return surfaces in the bumper cut-out.
function bucket(key,pieces,side){
 const get=surfaceAt(pieces,side,0,reference[key][0][0]);
 const lines=key==='XF'?
   [[112,249,253],[135,245,273],[166,235,284],[203,229,280],[255,220,271],[312,211,261],[363,200,250],[389,194,243],[406,193,214]]:
   [[190,196,198],[213,189,233],[232,188,244],[277,186,242],[314,184,239],[343,182,237],[364,181,235]];
 return lines.map(([x,top,bottom])=>[top,bottom].flatMap(y=>
    get(x,y,key).p.toArray().map(mm=>Math.round(mm*10))));
}
const fitted={},buckets={};
for(const [key,paths] of Object.entries(reference)){
 const pieces=surfaces(key);
 if(key==='X2'||key==='XF')buckets[key]=[-1,1].map(side=>bucket(key,pieces,side));
 fitted[key]=paths.map((path,i)=>[-1,1].map(side=>sample(key,pieces,side,i,path)));
}
const output='// Fitted lens edges and centres in tenths of a millimetre. Rebuild with node signal-fit.mjs --write.\n'+
  'export const optics={\n'+Object.entries(fitted).map(([k,v])=>'  '+k+':['+v.map(paths=>
    '[\n'+paths.map(rows=>rows.map(r=>'    '+JSON.stringify(r)).join(',\n')).map(r=>'  [\n'+r+'\n  ]').join(',\n')+'\n]').join(',')+']').join(',\n')+'\n};\nexport const inserts='+JSON.stringify(buckets)+';\n';
if(process.argv.includes('--write'))writeFileSync(at('signal-data.js'),output);
else assert(readFileSync(at('signal-data.js'),'utf8')===output,'stale turn signal calibration');

console.log('Studio · both sides of '+Object.values(fitted).flat().length+' signal paths fit the shipped bodywork.');
