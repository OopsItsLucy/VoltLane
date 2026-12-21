import {build} from 'esbuild';
import {legacyMirror} from './legacyMirror.mjs';
import {readFileSync as read,writeFileSync as write,mkdirSync} from 'node:fs';
import {dirname,join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createRequire} from 'node:module';
const cwd=dirname(fileURLToPath(import.meta.url));
process.chdir(cwd);
const three=dirname(dirname(createRequire(import.meta.url).resolve('three')));
const body=read(join(three,'LICENSE'),'utf8');
const license=read('Quellen.md','utf8')+"\nDie App passt Lack, Glas, Sitzbezüge, Felgen, Spoiler, Beleuchtung und Perspektive an. Bewegliche Teile, Ladeanschluss und Säule wurden ergänzt. Die Beschriftung liegt auf der originalen Schildfläche.\n\nThree.js\n"+body+"\nMeshoptimizer decoder\nCopyright (c) 2016-2024 Arseny Kapoulkine\n"+body.slice(body.indexOf('Permission is hereby granted'));
const folder='../VoltLane/Renderer/';
mkdirSync(folder,{recursive:true});
write(folder+'Lizenzen.txt',license);
const result=await build({absWorkingDir:cwd,entryPoints:['driver.js'],bundle:true,format:'iife',target:'safari17',loader:{'.glb':'binary'},minify:true,legalComments:'inline',write:false});
write(folder+'Studio.js','/*!\n'+license+'\n*/\n'+result.outputFiles[0].text);
write(folder+'Studio.html',read('Studio.html'));
for(const id of ['X2','XF','Y','J','HL','CT','SA','SP']){
 let mesh=read('Shapes/'+id+'.vlm','utf8');
 if(id==='SA'){
   const early=JSON.parse(mesh);
   early.push(await legacyMirror(JSON.parse(read('Shapes/SP.vlm','utf8'))));
   mesh=JSON.stringify(early);
 }
 write(folder+'Body-'+id+'.js','/* See Lizenzen.txt */ globalThis.VLModel'+id+'='+mesh+';');
}
write(folder+'Report.js',read('Report.js'));
