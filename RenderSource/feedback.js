// An animation belongs to a completed foreground action. Telemetry can
// change when switching between Bluetooth, cached and live readings.
export function lockPulse(elapsed,unlock){
 return elapsed>=0 && (elapsed<235 || (unlock && elapsed>=387 && elapsed<615));
}
export function lightEvents(){
 let flash,lock;
 return function consume(data){
  const valid=id=>Number.isSafeInteger(id)&&id>=0;
  const arrived=(old,now)=>valid(old)&&valid(now)&&now>old&&!data.paused&&!data.reduce;
  const result={flash:arrived(flash,data.flash),lock:arrived(lock,data.lockEvent)};
  flash=data.flash; lock=data.lockEvent;
  return result;
 };
}
