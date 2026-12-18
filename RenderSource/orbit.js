// A relaxed thumb arc should produce a perfectly level turn. Fade the
// second axis in continuously when the user deliberately tilts the car.
export function tiltDelta(dx,dy){
 const x=Math.abs(dx), start=4+Math.min(5,x*.25)+x*.255, end=Math.max(start+8,x*.52);
 const t=Math.max(0,Math.min(1,(Math.abs(dy)-start)/(end-start)));
 return dy*t*t*(3-2*t);
}

// Off the render loop, so an idle scene consumes no animation frames.
// Keep an expired reset pending while the page is hidden. Native code
// checks the revision again before touching the selected camera.
export function idleOrbit(post,clock=globalThis){
 let pending=false,held=false,hidden=false,timer=null,due=0,revision=0;
 function stop(){if(timer!==null)clock.clearTimeout(timer);timer=null}
 function ready(){
  timer=null;
  if(!pending||held||hidden)return;
  pending=false;post(revision);
 }
 function resume(){
  if(!pending||held||hidden||timer!==null)return;
  timer=clock.setTimeout(ready,Math.max(0,due-clock.performance.now()));
 }
 function restart(){due=clock.performance.now()+5000;stop();resume()}
 return {
  hold(){held=true;stop()},
  moved(id){revision=id;pending=true;if(!held)restart()},
  release(){held=false;if(pending)restart()},
  hide(value){hidden=value;if(value)stop();else resume()},
  cancel(){pending=false;held=false;stop()}
 };
}

// Minimum-jerk easing. Zero speed and acceleration at both ends.
export function returnEase(t){
 if(t<=0)return 0;
 if(t>=1)return 1;
 return t*t*t*(10+t*(-15+6*t));
}
