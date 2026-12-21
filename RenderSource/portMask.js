// Keep the actual glass and its continuous reflections at rest. A fine seam
// marks the edge. Open only the fixed panel behind the moving leaf, using
// inward half-spaces from that panel's measured contour. No second opaque
// cover or visible hardware on top of a closed lamp.
import * as T from 'three';
const sides=14;
const layers=new WeakSet();
const codes={HL:'Rkr',Y:'tRrk',J:'Rrbk',SP:'RrK',SA:'rp',XF:'tRrdKk',X2:'Rrdk',CT:'p'};
export const isPortLayer=m=>layers.has(m);
export function portMask(model,port){
 const inverse=new T.Matrix4(),open={value:0},ink={value:1};
 const planes=Array.from({length:sides},()=>new T.Vector3());
 const seen=new WeakSet();
 function bind(material,skin=false,reflector=false) {
   if(seen.has(material))return;
   seen.add(material);layers.add(material);
   const prior=material.onBeforeCompile,key=material.customProgramCacheKey();
   material.customProgramCacheKey=()=>key+'-vl-port-2-'+Number(skin)+Number(reflector);
   material.onBeforeCompile=function(sh,r){
     prior.call(this,sh,r);
     sh.uniforms.vlPort={value:inverse};
     sh.uniforms.vlRim={value:planes};
     sh.uniforms.vlLift=open;
     sh.uniforms.vlInk=ink;
     sh.vertexShader='varying vec3 vlLocal; uniform mat4 vlPort;\n'+sh.vertexShader.replace(
       '#include <project_vertex>',
       '#include <project_vertex>\n vlLocal=(vlPort*modelMatrix*vec4(transformed,1.)).xyz;'
     );
     sh.fragmentShader='varying vec3 vlLocal; uniform vec3 vlRim['+sides+']; uniform float vlLift,vlInk;\n'+sh.fragmentShader.replace(
       '#include <clipping_planes_fragment>',[
       '#include <clipping_planes_fragment>',
       'float vlEdge=1.;',
       'float vlPixel=max(length(fwidth(vlLocal.xy)),.0003);',
       'if('+(skin||reflector?'':'vlLift>.5 && ')+'abs(vlLocal.z)<.09 && abs(vlLocal.y)<.105 && abs(vlLocal.x)<.22){',
       '  vlEdge=-1.;',
       '  for(int i=0;i<'+sides+';i++){ vlEdge=max(vlEdge,dot(vlRim[i],vec3(vlLocal.xy,1.))); }',
       '  if(vlLift>.5 && vlEdge<-.0022) discard;',
       '}'].join('\n')
     ).replace('#include <opaque_fragment>',[
       'if(vlEdge<.012 && vlLift<.5){',
       ' float groove=(1.-smoothstep(.00024,.00067+.46*vlPixel,abs(vlEdge)))*min(1.,.002/vlPixel);',
       skin?' outgoingLight*=1.-groove*.88*vlInk;':'',
       reflector?' outgoingLight*=mix(.12,1.,smoothstep(-.003,0.,vlEdge));':'',
       '}',
       '#include <opaque_fragment>'].join('\n'));
   };
   material.needsUpdate=true;
 }
 if(model)model.traverse(o=>{
   if(o.isMesh&&/tembus_belakang|pantulans|black_lights|rear_lights|back_chrome_light/.test(o.name))bind(o.material,o.name.includes('tembus_belakang'),o.name.includes('pantulans'));
 });
 port.userData.inverse=inverse;
 function align({points,radius,key}){
   inverse.copy(port.matrixWorld).invert();
   ink.value=['CT','HL','Y','XF'].includes(key)?0:1;
   let j=0;
   for(let i=0;i<points.length;i++){
     const a=points[i],b=points[(i+1)%points.length];
     const prev=points[(i+points.length-1)%points.length];
     const edge=b.clone().sub(a).normalize(),back=prev.clone().sub(a).normalize();
     const corner=edge.clone().add(back).normalize().negate();
     const shift=.25*(Math.min(radius,a.distanceTo(b)*.46)+Math.min(radius,a.distanceTo(prev)*.46));
     planes[j++].set(-edge.y,edge.x,edge.y*a.x-edge.x*a.y);
     planes[j++].set(corner.x,corner.y,-corner.dot(a)-shift*corner.dot(edge));
   }
   for(;j<sides;j++)planes[j].set(0,0,-1);
 }
 function attach(part,mesh,asset){
   if(part!=='shell')return;
   const code=mesh.name.split(':').pop();
   // Only the layers actually crossed by the socket. In particular, avoid
   // installing a discard branch on unrelated interior and body shaders.
   if(code.length===1&&codes[asset]?.includes(code))
      bind(mesh.material,code==='R'||asset==='SA'&&code==='r');
 }
 function hide(){
   const value=open.value;
   open.value=0;
   return ()=>{open.value=value};
 }
 return {align,attach,open,hide};
}
