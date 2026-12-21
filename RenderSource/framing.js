// Use one pivot and one field of view for the full turn. The silhouette
// changes with yaw, but the camera never follows the nearer bumper up and down.
export function frame(_angle,elevation,a,zoom,up){
 const pitch=Math.max(0,Math.min(1,(elevation-.08)/.21));
 const clearance=(.05+pitch*(.111+Math.max(0,elevation-.24)*.29))*1.80;
 const focus=.65+(zoom-1)*.58-clearance*(1-.65*up);
 const height=Math.max((2.61+Math.max(0,elevation-.23)*3.5)*(1+pitch*(.07+.11*Math.max(0,elevation-.25))+.055*up),5.72/a)*zoom;
 return {focus,height};
}

// A small lateral shift leaves room for the pedestal in a rear three-quarter
// view, without changing the car's scale or the reflection plane. Dimensions
// enclose the base and upper housing in body.js. Positive = camera right.
const stationBounds=[[-1.643,-1.297,0,.068,2.195,2.565],
                     [-1.586,-1.354,.068,1.51,2.185,2.53]];
export function stationShift(angle,elevation,aspect,height,focus,station) {
  const c=Math.cos(angle),s=Math.sin(angle),up=Math.sin(elevation),level=Math.cos(elevation);
  const halfWidth=height*aspect*.458;
  let shift=0;
  for(const bounds of stationBounds){
    for(let i=0;i<8;i++){
      const x=bounds[i&1]+(station?.x||0),y=bounds[2+(i>>1&1)],z=bounds[4+(i>>2)]+(station?.z||0);
      const horizontal=-c*x-s*z;
      const distance=10-((x*s-z*c)*level+(y-focus)*up);
      const delta=Math.abs(horizontal)-halfWidth*distance/10;
      if(delta>Math.abs(shift))shift=Math.sign(horizontal)*delta;
    }
  }
  return shift;
}
