// The local renderer receives only paint, camera, lights and positions.
// It cannot send a car command or access network credentials.
import {loadShell,readyShell} from './shell.js';
import {makeScene} from './scene.js';
const post=value=>window.webkit?.messageHandlers?.studio?.postMessage(value);
const error=()=>post('error');
let scene,configuration,lastShot=-1,lastMap=false;
function apply(designChanged=false){
 const d=configuration;
 if(!scene||!d)return;
 const waiting=loadShell(d.series);
 if(waiting){
  waiting.then(()=>{if(configuration===d)apply(true)}).catch(()=>{if(configuration===d)error()});
  return;
 }
 if(d.pinLabels && d.language) {
  document.documentElement.lang=d.language;
  document.querySelectorAll('button.pin').forEach(button=>{
   const label=d.pinLabels[button.dataset.open];
   if(typeof label==="string")button.setAttribute('aria-label',label);
  });
 }
 scene.update(d);
 scene.style(d);
 scene.points(!d.cabinMap&&!d.winter&&!!d.markers&&d.angle!=="tires"&&d.angle!=="plate"&&d.angle!=="rim");
 if(lastShot!==d.shot||lastMap!==!!d.cabinMap){
  lastMap=!!d.cabinMap;
  lastShot=d.shot;
  switch(d.cabinMap?'studio':d.angle){
   case 'tires':scene.view(Math.PI,1.48);break;
   case 'port':scene.port(d.replay);break;
   case 'rear':scene.rear();break;
   case 'rim':scene.rim();break;
   case 'plate':scene.plate();break;
   case 'side':scene.view(-1.57,.23);break;
   case 'top':scene.view(-.05,1.05);break;
   case 'front':scene.view(-.03,.22);break;
   case 'climate':scene.view(-1.482,1.246,false,true);break;
   case 'left':scene.step(-1);break;
   case 'right':scene.step(1);break;
   default:scene.view();
  }
  if(!d.cabinMap&&d.returningHome)scene.easeHome();
 }
 // Render material edits immediately, even when iOS throttles animation
 // callbacks after a keyboard transition. Never wake a hidden stage.
 if(designChanged&&!d.paused&&!document.hidden)scene.redraw();
 else scene.prime();
}
window.snowUpdate=data=>{
 const before=configuration;
 if(before&&Number.isSafeInteger(data.drawID)&&Number.isSafeInteger(before.drawID)&&data.drawID<=before.drawID)return;
 const edited=before&&['cabinMap','cabinZoom','rightHand','series','edition','paint','rims','calipers','wheel','seats','plate','plateArt','studio','trim','tinted','satin','spoiler'].some(k=>data[k]!==before[k]&&(k!=='plateArt'||JSON.stringify(data[k])!==JSON.stringify(before[k])));
 configuration=data;
 apply(!!edited||!!before?.paused&&!data.paused);
};
window.studioPortrait=style=>{
 if(!scene||!configuration||!style||!readyShell(configuration.series))return null;
 if(!['series','edition','paint','rims','calipers','seats','studio','trim','tinted','satin','spoiler'].every(k=>style[k]===configuration[k]))return null;
 if(configuration.wheel!==style.wheel)return null;
 return scene.portrait();
};
window.snowDetach=()=>scene?.releaseInput();
window.snowRedraw=()=>scene?.redraw();
document.querySelectorAll('button.pin').forEach(button=>button.onclick=()=>post(button.dataset.open));
window.addEventListener('error',error);
makeScene(document.querySelector('#stage'),error).then(s=>{scene=s;apply();post('ready')}).catch(error);
