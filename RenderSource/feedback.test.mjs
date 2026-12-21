import assert from 'node:assert/strict';
import {lightEvents,lockPulse} from './feedback.js';
const accept=lightEvents(),quiet={flash:false,lock:false};
for(const unlock of [false,true]){
 const windows=[];
 for(let t=-1;t<=880;t++){
   const lit=lockPulse(t,unlock);
   if(lit&&!lockPulse(t-1,unlock))windows.push(t);
 }
 assert.deepEqual(windows,unlock?[0,387]:[0]);
 assert(!lockPulse(235,unlock)&&!lockPulse(615,unlock));
}
const base={flash:5,lockEvent:8};
for(const locked of [false,true,undefined,false,null,true])
 assert.deepEqual(accept({...base,locked,source:'cache',drawID:42}),quiet);
assert.deepEqual(accept({...base,flash:6}),{flash:true,lock:false});
assert.deepEqual(accept({flash:6,lockEvent:9}),{flash:false,lock:true});
for(const p of [{paused:true},{reduce:true},{}])
 assert.deepEqual(accept({flash:8,lockEvent:11,...p}),quiet);
assert.deepEqual(accept({flash:0,lockEvent:0}),quiet);
assert.deepEqual(accept({flash:0,lockEvent:0,locked:false}),quiet);
console.log("Rendering · cached, BLE and live snapshots remain dark. Explicit flashes and locks play exactly once.");
