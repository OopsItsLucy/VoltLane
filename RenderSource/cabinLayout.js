// Positive Z is aft. Distances are measured on the shipped, stationary bodies.
// Each section gives half the width of the roof opening at the cowl, B-pillar
// and rear shelf. There is deliberately no substitute windshield or body outline.
const profiles={
  classic3:  [5.09, .687,.607,.555],
  highland:  [5.12, .675,.598,.539],
  originalY: [5.16, .622,.534,.474],
  juniper:   [5.20, .671,.598,.555],
  standardY: [5.20, .671,.598,.555],
  longY:     [5.50, .671,.598,.555],
  noseS:     [5.40, .667,.559,.547],
  classicS:  [5.45, .714,.630,.569],
  refreshS:  [5.45, .714,.630,.569],
  classicX:  [5.47, .721,.636,.568],
  refreshX:  [5.47, .752,.683,.617],
  truck:     [6.16, .747,.693,.685]
};
export const anchors = {
  frontX:67, rearX:61, frontZ:-5, rearZ:143, wheelZ:-109, screenZ:-212
};
export function cabinPlan(series){
 const [span,front,waist,back]=profiles[series] || profiles.classic3;
 const truck=series==='truck';
 // Work in thousandths of the camera span so a native target has a fixed
 // registration, independent of screen density and WebGL's pixel ratio.
 return {
   span, front:front*1000/span, waist:waist*1000/span, back:back*1000/span,
   center:truck?-62:0,depth:truck?.82:1,
   truck, classic:['noseS','classicS','classicX'].includes(series),
   cluster:/[SX]$/.test(series), ambient:['highland','juniper','longY','refreshS','refreshX','truck'].includes(series)
 };
}
export function cabinFrame(plan,w,h,zoom){
 const unit=zoom?Math.min(h*1.82,w*1.62):Math.min(h,w*1.24);
 return {unit, width:w*plan.span/unit, height:h*plan.span/unit, z:zoom?plan.span*(plan.center+12*plan.depth)/1000:0};
}
