'use strict';
// A single, origin-limited, outbound-only port. Markers are local navigation hints.
// No Java objects, authentication data, Bluetooth functions or commands are exposed.
window.webkit = { messageHandlers: { studio: { postMessage(value) {
  if(typeof value === 'string' && value.length < 48 && window.LaneRenderer) {
    window.LaneRenderer.postMessage(value);
  }
}}}};

// Some Android WebViews resolve the absolute percentage-height chain against
// a zero-height document. Use the actual viewport before the first WebGL frame.
(() => {
  const size = () => {
    const w=window.innerWidth, h=window.innerHeight;
    if(!w || !h)return;
    const host=document.getElementById("stage");
    for(const n of [document.documentElement,document.body,host]){
      if(n){ n.style.height=h+"px";n.style.width=w+"px"; }
    }
    window.snowRedraw?.();
  };
  window.addEventListener("resize",size);
  window.addEventListener("pageshow",size);
  size();
})();
