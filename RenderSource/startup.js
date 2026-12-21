import * as T from 'three';
import {isPortLayer} from './portMask.js';

// Apple can spend many seconds warming the Metal shader cache once per
// device. Probe just the car paint. Skip the temporary materials entirely
// on a warm cache or on engines without asynchronous GPU compilation.
export async function startup(renderer,scene,camera,paint,floor,pulse){
 if(!renderer.extensions.has('KHR_parallel_shader_compile'))return null;
 let body;
 scene.traverseVisible(o=>{if(!body&&o.isMesh&&o.material===paint)body=o});
 if(!body)return null;
 let timer;
 const slow=await Promise.race([
   renderer.compileAsync(body,camera,scene).then(()=>false,()=>false),
   new Promise(resolve=>{timer=setTimeout(()=>resolve(true),260)})
 ]).finally(()=>clearTimeout(timer));
 if(!slow)return null;
 // Reuse every mesh, texture, joint and camera. Start with one common
 // opaque/transparent material family while WebGL prepares the final
 // clear coat, lenses and upholstery. Keep plate pixels and the live floor.
 const white=new T.DataTexture(new Uint8Array([255,255,255,255]),1,1);
 white.needsUpdate=true;
 const cache=new Map(),swaps=[];
 function proxy(m){
  // Keep the charging pulse, including on an already connected car.
  // Preserve the opening in the lamp during a cold launch while charging.
  if(!m.isMeshStandardMaterial||m===pulse||isPortLayer(m))return m;
  if(cache.has(m))return cache.get(m);
  const out=new T.MeshStandardMaterial({
    side:T.DoubleSide,forceSinglePass:true,map:m.map||white,transparent:m.transparent,
    depthWrite:m.depthWrite,depthTest:m.depthTest,envMapIntensity:m.envMapIntensity,
    polygonOffset:m.polygonOffset,polygonOffsetFactor:m.polygonOffsetFactor,
    polygonOffsetUnits:m.polygonOffsetUnits
  });
  out.color=m.color;out.emissive=m.emissive;
  cache.set(m,out);
  return out;
 }
 scene.traverse(o=>{
  if(!o.isMesh||o===floor)return;
  const src=o.material,low=Array.isArray(src)?src.map(proxy):proxy(src);
  if(low!==src)swaps.push({o,src,low});
 });
 let queued=false,disposed=false;
 function dispose(){
  if(disposed)return;
  disposed=true;
  white.dispose();
  for(const mat of cache.values())mat.dispose();
  cache.clear();swaps.length=0;
 }
 function queue(done){
  if(queued)return;
  queued=true;
  setTimeout(async()=>{
   if(disposed)return;
   try{
    const target=renderer.getRenderTarget();
    try{
     renderer.setRenderTarget(floor.getRenderTarget());
     renderer.compile(scene,camera);
    }finally{renderer.setRenderTarget(target)}
    await renderer.compileAsync(scene,camera);
   }catch{
    // The full scene can still compile on demand at the next draw.
   }finally{
    if(!disposed){dispose();done()}
   }
  },70);
 }
 function draw(done,eye=camera){
  for(const [src,low] of cache){
   low.metalness=src.metalness;low.roughness=src.roughness;
   low.emissiveIntensity=src.emissiveIntensity;low.opacity=src.opacity;
  }
  for(const pair of swaps)pair.o.material=pair.low;
  try{renderer.render(scene,eye)}
  finally{for(const pair of swaps)pair.o.material=pair.src}
  queue(done);
 }
 return {dispose,draw};
}
