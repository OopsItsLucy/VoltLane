import * as T from 'three';
import {line,makeBox} from './signature.js';

// A pocket-sized park behind the team. The presents, tree and lanterns
// share geometry by material. No external images, timers or web requests.
export function park(root,kit,palette){
 const {group,batch,ball,material}=kit;
 const {gold,red,pine,fur,dark}=palette;
 const backdrop=group(root),lights=group(backdrop),square=group(backdrop);
 const ember=material(0xffaf39,.11,.46,.74), teal=material(0x3ce4bf,.12,.43,.65);
 const ruby=material(0xfe3a47,.11,.21,.76), blue=material(0x5898fe,.11,.21,.67);
 const evergreen=material(0x07503f),snow=material(0xccdaec,.04,.89),navy=material(0x243b6b,.16,.44);
 const gifts=[red,navy,pine],bulbs=[ember,ruby,teal,blue];
 function cone(target,m,r,h,x,y,z,n=14){
  const o=new T.Mesh(new T.ConeGeometry(r,h,n),m);o.position.set(x,y,z);target.add(o);
 }
 function pineTree(x,h,z){
  for(let n=0;n<3;n++){
    const r=(.233-.046*n)*h,b=(.275+.222*n)*h;
    cone(square,n%2?pine:evergreen,r,h*.512,x,b,z);
    cone(square,snow,r*.79,h*.366,x,b+h*.082,z);
    for(let i=0;i<6;i++){
      const a=i/6*Math.PI*2+n*.75;
      ball(square,bulbs[(i+n)%4],x+Math.cos(a)*r*.849,b-h*.15,z+Math.sin(a)*r*.849,.019,.019,.019);
    }
  }
  const shape=new T.Shape();
  for(let n=0;n<10;n++){
    const phi=.628319*n,rad=n%2?.038:.086;
    shape[n?'lineTo':'moveTo'](Math.sin(phi)*rad,Math.cos(phi)*rad);
  }
  shape.closePath();
  const top=new T.Mesh(new T.ExtrudeGeometry(shape,{depth:.012,bevelEnabled:false}),ember);
  top.position.set(x,h+.027,z-.031);square.add(top);
 }
 pineTree(2.111,1.091,1.023);pineTree(-2.154,.632,1.019);
 for(let side of [-1,1]){
  const x=side*2.174;
  line(square,[[x,.018,1.352],[x,.741,1.352],[x,.833,1.348],[x-.091*side,.902,1.318],[x-.143*side,.807,1.275]],.021,red);
  for(let n=1;n<9;n++)makeBox(square,.044,.023,.046,fur,x,n*.092,1.35,.01).rotation.z=.34*side;
  for(let i=0;i<3;i++){
    const k=side>0?i:2-i,h=.127+k*.047,z=1.147-i*.309;
    const px=x+side*(.018+i*.009);
    makeBox(square,h,h,h,gifts[k],px,h*.5,z,.011);
    makeBox(square,h+.004,.024,h+.004,gold,px,h*.69,z,.004);
    makeBox(square,.021,h+.005,h+.005,gold,px,h*.5,z,.003);
    for(let a of [-1,1])ball(square,gold,px+a*.025,h+.012,z,.028,.017,.013);
  }
 }
 const mx=-2.21,mz=.686;
 ball(square,snow,mx,.147,mz,.159,.188,.161);
 ball(square,fur,mx,.357,mz,.138,.152,.134);
 ball(square,red,mx,.292,mz,.144,.034,.131);
 makeBox(square,.05,.148,.039,red,mx+.032,.21,mz-.127,.018).rotation.z=-.143;
 makeBox(square,.312,.034,.273,dark,mx,.467,mz,.016).rotation.z=.115;
 makeBox(square,.187,.163,.179,dark,mx-.012,.534,mz,.036).rotation.z=.115;
 ball(square,ember,mx,.381,mz-.134,.022,.021,.056);
 for(let a of [-1,1])ball(square,dark,mx+a*.043,.405,mz-.117,.013,.012,.014);
 const row=t=>[2.17*t,.843-.19*Math.sin(Math.PI*(t+1.01))**2,1.343+.66*(1-t*t)];
 line(square,Array.from({length:25},(_,i)=>row(i/12-1)),.005,navy,36);
 for(let k=0;k<32;k++){
   let [x,y,z]=row((k+.5)/16-1);
   ball(lights,bulbs[k%4],x,y-.025,z,.018,.033,.018);
 }
 batch(lights);batch(square);
 const crescent=new T.Shape();
 crescent.moveTo(-.108,.068);crescent.bezierCurveTo(-.066,-.15,.122,-.057,.114,.046);
 crescent.bezierCurveTo(.152,-.128,-.115,-.216,-.108,.068);
 const moon=new T.Mesh(new T.ShapeGeometry(crescent),new T.MeshBasicMaterial({color:0xfff1cc,side:T.DoubleSide}));
 moon.position.set(-2.01,1.435,1.774);backdrop.add(moon);
 const pts=[];
 for(let i=0;i<130;i++)pts.push(2.84*Math.sin(i*12.193),.861+1.34*((i*.17954)%1),1.986+.341*Math.cos(i));
 const g=new T.BufferGeometry();g.setAttribute('position',new T.Float32BufferAttribute(pts,3));
 const stars=new T.Points(g,new T.PointsMaterial({color:0xb5c9e6,opacity:.64,transparent:true,depthWrite:false,size:.012}));
 backdrop.add(stars);
 return (angle,pitch,t,pace)=>{
   backdrop.rotation.y=-angle;
   backdrop.visible=pitch<.843;
   moon.position.y=1.874-1.785*Math.tan(pitch);
   stars.position.y=-1.875*Math.tan(pitch);
   square.visible=lights.visible=pace<.992;
   square.position.y=lights.position.y=-1.361*pace;
   bulbs.forEach((b,j)=>b.emissiveIntensity=.68+.251*Math.sin(t*2.877+j*2));
 };
}

export function boost(sled,brass){
 const jets=[];
 const beam=new T.MeshBasicMaterial({color:0x98f1ff,transparent:true,opacity:.33,blending:T.AdditiveBlending,depthWrite:false});
 const core=beam.clone();core.color.set(0xddfeff);
 for(let s of [-1,1])for(let f of [.398,1.742]){
    const x=s*.367;
    const bell=new T.Mesh(new T.CylinderGeometry(.062,.102,.107,16),brass);
    bell.position.set(x,.299,f);sled.add(bell);
    const jet=new T.Group();jet.position.set(x,.256,f);sled.add(jet);
    for(let i of [1,2]){
       const cone=new T.Mesh(new T.ConeGeometry(.049*i,.293+i*.042,16),i===1?core:beam);
       cone.rotation.x=Math.PI;cone.position.y=-.144-i*.021;jet.add(cone);
    }
    jets.push(jet);
 }
 return (t,p)=>{
    beam.opacity=.372*p;core.opacity=.552*p;
    jets.forEach((jet,i)=>{
      jet.visible=p>.058;
      jet.scale.y=p*(1.145+.133*Math.sin(29*t+i*1.52));
      jet.rotation.x=-.285*p;
    });
 };
}
