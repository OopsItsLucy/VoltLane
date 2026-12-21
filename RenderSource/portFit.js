// The housing sits on the fixed left body panel. Coordinates in millimetres,
// +u towards the rear, +v up, +w out of the socket. Each fit is in the
// local axes of its own mesh. Corners are rounded before making the seal.
import * as T from 'three';
import {lensDepth} from './lens-data.js';
const V=(...a)=>new T.Vector3(...a);
const fits={
 classic3:{
  center:[-806.037,880.654,1941.039],axis:[-897.6,393.7,198.2],
  rim:[[-142,52],[72,52],[70,-33],[63,-70],[-22,-70],[-68,-39],[-113,12]],pin:-16,glass:0x471920
 },
 HL:{
  center:[-769.473,904.454,1968.288],axis:[-934,296,199],size:.82,shift:[18,6],
  rim:[[-138,55],[72,55],[59,-65],[18,-58],[-51,-20]],pin:-18,glass:0x191920,
  // This moulding has a step below the reflector. Bridge that step.
  curve:[-.04,1.15,-1.16,.34,1.25,-14.07,-.6,-5.48,-17.63,-14.06]
 },
 Y:{
  center:[-723.796,1004,1998],axis:[-911,295,289],size:.94,
  rim:[[-142,50],[73,50],[67,-66],[-13,-66],[-64,-31]],pin:-14,glass:0x341923,
  curve:[.08,.06,3.26,-1.36,-7.33,-25.12,.22,-7.16,-22.35,-33.49]
 },
 J:{
  center:[-775.128,1090,2005],axis:[-911,349,218],size:.82,shift:[18,6],
  rim:[[-126,50],[65,50],[66,-74],[11,-59],[-56,-15]],pin:-11,glass:0x47151b,
  curve:[-.03,-.5,1.71,-6.28,.13,-16.99,-.12,-2.5,-21.06,-18.95]
 },
 SA:{
  center:[-815.772,912,2052],axis:[-950,164,266],size:.82,
  rim:[[-134,-51],[-108,-9],[-30,32],[17,47],[64,47],[78,-53]],pin:29,glass:0x451419,
  curve:[.05,1.66,-2.82,-6.93,1.8,-26.7,-3.95,2.84,-9.63,-12.77]
 },
 SP:{
  center:[-846.741,858,2088],axis:[-942,209,262],size:.86,
  rim:[[-152,-44],[-131,-8],[-34,39],[5,53],[45,53],[47,-45]],pin:12,glass:0x3c1419,
  curve:[.04,.31,.08,-1.29,3.33,-7.97,.17,-.46,-2.4,-1.32]
 },
 XF:{
  center:[-860.9,1017,2060],axis:[-944,162,286],size:.83,
  rim:[[-127,-41],[-104,-8],[-46,29],[-1,46],[67,46],[67,-50]],pin:18,glass:0x1e2432,
  curve:[-.02,.12,.84,-2.6,-1.94,-7.03,-.77,.43,-4.14,-11.93]
 },
 X2:{
  center:[-853.667,1000,2155],axis:[-880,271,390],size:.94,
  rim:[[-128,-28],[-100,6],[-36,43],[10,56],[66,56],[70,-57],[-77,-55]],pin:21,glass:0x37151b,
  curve:[.04,.94,-2.21,-7.54,-.85,4.6,-.83,8.05,-.19,6.49]
 },
 CT:{
  center:[-931.389,1064,2199],axis:[-999,-10,42],radius:3,
  rim:[[-144,76],[141,76],[141,-82],[-44,-82]],pin:12,glass:0x343a44,
  curve:[0,0,0,0,0,0,0,0,0,0]
 }
};
export function surfaceZ(x,y) {
 const u=T.MathUtils.clamp(x/.006+22,0,36.999999),v=T.MathUtils.clamp(y/.006+12,0,22.999999);
 const i=Math.floor(u),j=Math.floor(v),a=u-i,b=v-j;
 const row=r=>lensDepth[r][i]*(1-a)+lensDepth[r][i+1]*a;
 return .0001*(row(j)*(1-b)+row(j+1)*b);
}
export function portFrame(asset,stretch=1) {
 const key=asset||'classic3',fit=fits[key],size=fit.size??1;
 const center=V(...fit.center).multiplyScalar(.001);center.z*=stretch;
 const n=V(...fit.axis);n.z/=stretch;n.normalize();
 const u=V(n.z,0,-n.x).normalize(),v=V().crossVectors(n,u).normalize();
 const base=V(...fit.axis).normalize();
 // Resolve the extended body's horizontal section in its original coordinates.
 const width=Math.hypot(base.z,base.x*stretch)/Math.hypot(base.z,base.x);
 // The narrower triangular lamps need room for the lower contacts.
 const [sx,sy]=fit.shift??[0,0];
 center.addScaledVector(u,sx*.001*width).addScaledVector(v,sy*.001);
 // Cubic least-squares fit to the lamp perimeter. Evaluate in decimetres
 // on the source body and convert the measured depth in mm to local metres.
 const depth=(a,b)=>{
   if(!fit.curve)return surfaceZ(a+.012,b+.008);
   const x=10*a*size/width+sx*.01,y=10*b*size+sy*.01;
   const [c,d,e,f,g,h,i,j,k,l]=fit.curve;
   return (c+x*(d+x*(f+x*i)+y*(g+x*j+y*k))+y*(e+y*(h+y*l)))*.001/size;
 };
 const scale=.001/size,points=fit.rim.map(([x,y])=>new T.Vector2(scale*(x-sx)*width,scale*(y-sy)));
 const y=points.reduce((a,p)=>Math.max(a,p.y),-Infinity)-.0025;
 const x=(fit.pin-sx)*scale*width;
 return {center,n,u,v,key,stretch,size,depth,points,glass:fit.glass,pin:V(x,y,depth(x,y)-.003),radius:(fit.radius??17)*scale};
}
export function rimOutline({points,radius}){
 const path=new T.Shape();
 for(let i=0;i<points.length;i++){
   const point=points[i];
   const edge=delta=>{
     const to=points[(i+points.length+delta)%points.length];
     return point.clone().lerp(to,Math.min(.46,radius/point.distanceTo(to)));
   };
   const a=edge(-1),b=edge(1);
   if(i===0)path.moveTo(a.x,a.y);
   else path.lineTo(a.x,a.y);
   path.quadraticCurveTo(point.x,point.y,b.x,b.y);
 }
 path.closePath();
 return path.getSpacedPoints(104).slice(0,-1).reverse();
}
