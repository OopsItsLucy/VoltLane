// Exercise the exact launch path without a GPU, network or npm install.
import {strict as assert} from 'node:assert';
import {readFileSync as read} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {setTimeout as delay} from 'node:timers/promises';

let freed=0;
class Temp {
 constructor(options){Object.assign(this,options)}
 dispose(){freed++}
}
const T={MeshStandardMaterial:Temp,DataTexture:Temp,DoubleSide:2};
const source=read(new URL('startup.js',import.meta.url),'utf8')
 .replace("import * as T from 'three';",'')
 .replace("import {isPortLayer} from './portMask.js';",'')
 .replace('export async function startup','async function startup');
const {startup}=runInNewContext(source+'\n;({startup})',{T,setTimeout,clearTimeout,isPortLayer:m=>m.portLayer});

function setup(mode){
 const camera={},floor={isMesh:true,getRenderTarget:()=>'floor'},canvas={};
 const material=()=>({isMeshStandardMaterial:true,color:{hex:0},emissive:{},metalness:.4,roughness:.2,opacity:.8});
 const paint=material(),heated=material(),plate=material();
 plate.map=canvas;plate.onBeforeCompile=()=>{};heated.onBeforeCompile=()=>{};
 const body={isMesh:true,material:paint};
 const labels=[plate,paint],panel={isMesh:true,material:labels},cable={isMesh:true,material:heated};
 const lamp=Object.assign(material(),{portLayer:true}),port={isMesh:true,material:lamp};
 const each=fn=>[body,panel,cable,port,floor,{isMesh:false}].forEach(fn);
 const scene={traverse:each,traverseVisible:each};
 let target='original',queues=0,shown=0,finish=0;
 function restored(){
  assert.equal(body.material,paint);assert.equal(panel.material,labels);assert.equal(cable.material,heated);assert.equal(port.material,lamp);
 }
 const renderer={
  extensions:{has:key=>mode!=='unsupported'&&key==='KHR_parallel_shader_compile'},
  compileAsync(item,cam,root){
   assert.equal(cam,camera);
   if(item===body){
    assert.equal(root,scene);
    if(mode==='fast')return Promise.resolve();
    if(mode==='unsupported')throw Error('probe without extension');
    return new Promise(()=>{});
   }
   assert.equal(item,scene);assert.equal(target,'original');restored();
   return delay(16);
  },
  compile(item,cam){
   assert.equal(item,scene);assert.equal(cam,camera);assert.equal(target,'floor');restored();queues++;
   if(mode==='recover')throw Error('compile on demand');
  },
  getRenderTarget:()=>target,
  setRenderTarget:v=>{target=v},
  render(item,cam){
   shown++;
   assert.equal(item,scene);assert.equal(cam,camera);
   assert.notEqual(body.material,paint);
   assert.equal(body.material.color,paint.color);
   assert.equal(body.material.roughness,paint.roughness);
   assert.notEqual(panel.material[0],plate);assert.equal(panel.material[0].map,canvas);
   assert.equal(panel.material[1],body.material);
   assert.equal(cable.material,heated);assert.equal(port.material,lamp);
  }
 };
 return {run:()=>startup(renderer,scene,camera,paint,floor,heated),paint,restored,
         done:()=>{finish++},status:()=>[queues,shown,finish,target]};
}

for(const mode of ['fast','unsupported'])assert.equal(await setup(mode).run(),null);
assert.equal(freed,0);
for(const mode of ['slow','recover','cancel']){
 const page=setup(mode),before=freed,temporary=await page.run();
 assert(temporary,mode);
 for(let i=0;i<32;i++){
  page.paint.roughness=i/32;
  page.paint.color.hex=0x65FFFF-i;
  temporary.draw(page.done);page.restored();
 }
 if(mode==='cancel')temporary.dispose();
 await delay(165);
 const count=mode==='cancel'?0:1;
 assert.deepEqual(page.status(),[count,32,count,'original']);
 temporary.dispose();
 assert.equal(freed-before,3,'each temporary material and texture must be released exactly once');
}
console.log('First render · warm/cold cache, 96 edits, live plate, custom shaders, recovery and disposal passed.');
