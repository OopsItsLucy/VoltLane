import assert from 'node:assert/strict';
import {lightEvents} from './feedback.js';
const accept=lightEvents(),quiet={flash:false,lock:false};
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
