import * as T from 'three';
import {line,makeBox} from './signature.js';

// Local body styling only. All the ribbons wrap a custom three-dimensional
// bonnet. The winter scene never mutates the materials or lamps of the car.
export function bonnet(sled,materials,series,edition,lip){
 const {paint,gold,dark,led,ruby}=materials;
 const y=['originalY','juniper','standardY','longY'].includes(series);
 const familyX=series.endsWith('X'),familyS=series.endsWith('S');
 const blade=series==='truck',strip=['juniper','longY','truck'].includes(series);
 const swept=['classic3','originalY'].includes(series);
 const trim=edition==='performance'||edition==='plaid'||edition==='beast';
 const height=(y||familyX?.068:familyS?-.037:0)+(blade?.09:0);
 const width=blade?.591:familyX?.604:.581;
 const length=blade?.458:y?.317:familyS?.466:.383;
 const cols=44, verts=[],idx=[];
 // Nine waist, bumper, lamp and hood profiles, from the underside up.
 const profiles=[[.32,.865,.36],[.367,.958,.753],[.41,.98,.962],[.481,1,1],
                 [.645+height,.999,1.008],[.737+height,.997,.941],[.79+height,.974,.819],
                 [.835+height,.948,.665],[.876+height,.93,.251],[.904+height,.925,-.53]];
 for(let j=0;j<profiles.length;j++){
  const [h,r,s]=profiles[j];
  for(let i=0;i<=cols;i++){
    const u=i/cols*2-1;
    const bevel=blade?Math.max(0,Math.abs(u)-.91)*.43:u*u*.072+u**8*.126;
    const crown=blade?0:.047*u*u*Math.min(1,j/6);
    verts.push(u*width*r,h-crown,-s*length+bevel);
    if(j&&i){
     const n=j*(cols+1)+i,k=n-cols-1;
     idx.push(k-1,n-1,k,n,k,n-1);
    }
  }
 }
 const shape=new T.BufferGeometry();
 shape.setAttribute('position',new T.Float32BufferAttribute(verts,3));shape.setIndex(idx);shape.computeVertexNormals();
 paint.side=T.DoubleSide;
 sled.add(new T.Mesh(shape,paint));
 makeBox(sled,1.11,.42,.415,paint,0,.59,.071,.084);
 for(const a of [-1,1]){
   makeBox(sled,.113,.408,.464,paint,a*.535,.606,.057,.055);
   // Distinct headlamp brows for the older and refreshed cars.
   const path=(strip?[[0,0],[.6,0],[.91,0]]:swept?[[.508,-.041],[.72,-.020],[.87,.031],[.951,.085]]:
       familyX||familyS?[[.36,.017],[.59,.0],[.745,.022],[.951,.074]]:[[.387,0],[.67,.008],[.81,.036],[.943,.054]]);
   const edge=path.map(([u,dh])=>[a*u*width,.661+height+dh,
     -1.02*length+(blade?0:u*u*.072+u**8*.126)+Math.max(0,dh)*.18]);
   line(sled,edge,strip?.034:swept?.046:.039,dark,18);
   line(sled,edge.map(([x,h,z])=>[x,h+.01,z-(strip?.03:.041)]),strip?.013:.011,led,18);
   if(strip&&!blade)line(sled,[[a*.388,.558,-length+.012],[a*.487,.568,-length+.05]],.026,dark,6);
   // Hand-drawn double acanthus scrolls, cast in two widths of gilt wire.
   for(const direction of [-1,1]){
     const z=direction<0?.224:1.923, x=.62*a, w=-direction;
     const curl=[[0,.512],[.062,.653],[.187,.676],[.235,.603],[.189,.551],[.135,.579],[.153,.609]];
     line(sled,curl.map(([u,h])=>[x,h,z+w*u]),.017,gold,32);
     for(const i of [0,1,2]){
       const t=z+w*(.134+.198*i),base=.479+i*.011;
       line(sled,[[x,base,t],[x,base+.061,t+w*.085],[x,base+.026,t+w*.163],[x,base,t+w*.244]],.0125,gold,21);
       line(sled,[[x,base+.045,t+w*.119],[x,base+.106,t+w*.155],[x,base+.114,t+w*.19]],.009,gold,14);
     }
   }
   line(sled,[[a*.633,.17,-.275],[a*.633,.421,-.481],[a*.633,.805,-.409],[a*.633,.981,-.279],
              [a*.633,1.012,-.103],[a*.633,.907,.014],[a*.633,.804,-.074],[a*.633,.849,-.138]],.026,gold,40);
   line(sled,[[a*.633,.399,.164],[a*.633,.394,.91],[a*.633,.404,1.77],[a*.633,.648,2.067]],.012,gold,24);
   line(sled,[[.048*a,.925,2.063],[.337*a,.919,2.061],[.55*a,.947,2.048]],.014,ruby,18);
 }
 const chin=[-1,-.77,0,.77,1].map(u=>[.508*u,.422-.02*Math.abs(u),-length+.046*u*u]);
 line(sled,chin,trim?.042:.032,dark);
 line(sled,chin.map(([x,h,z])=>[x,h-.04,z-.025]),.012,gold);
 if(lip){
    line(sled,[[-.642,1.161,2.187],[-.475,1.123,2.246],[0,1.083,2.283],[.475,1.123,2.246],[.642,1.161,2.187]],.034,dark,28);
    makeBox(sled,.946,.103,.155,dark,0,1.04,2.152,.031);
 }
 if(trim){
    for(let i=-1;i<=1;i++)makeBox(sled,.026,.097,.011,gold,i*.047,.659+height,2.074,.003).rotation.z=.34;
 }
}

export function buddy(sled,palette,ball,batch,group){
 const {gold, dark, led, red, fur, pine}=palette;
 const pilot=group(sled,-.12,1.164,1.404);
 ball(pilot,gold,0,.103,0,.147,.205,.117);
 ball(pilot,dark,0,.258,0,.078,.073,.078);
 ball(pilot,gold,0,.387,0,.157,.16,.15);
 ball(pilot,dark,0,.38,-.045,.158,.146,.155);
 for(const a of [-1,1]){
   ball(pilot,led,.052*a,.4,-.193,.012,.02,.008);
   ball(pilot,gold,a*.161,.167,-.047,.048,.101,.047).rotation.x=.67;
   ball(pilot,dark,a*.16,.098,-.122,.048,.05,.05);
   ball(pilot,pine,a*.15,.115,-.197,.042,.049,.097).rotation.x=.271;
 }
 const cone=new T.Mesh(new T.ConeGeometry(.152,.199,19),red);
 cone.rotation.z=-.42;cone.position.set(.03,.604,.019);pilot.add(cone);
 ball(pilot,fur,0,.514,0,.165,.03,.146);
 ball(pilot,fur,.087,.676,.028,.044,.044,.044);
 batch(pilot);return pilot;
}
