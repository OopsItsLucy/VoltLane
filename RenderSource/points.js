import {Vector3} from 'three';
// Screen buttons only navigate. The vehicle itself is never a service target of this layer.
export function makePoints(host,model){
 const layer=host.parentElement.querySelector('.points');
 let enabled=false,was='';
 const spot=(key,x,y,z,nodeName)=>{
   const point=new Vector3(x,y,z),node=nodeName?model.getObjectByName(nodeName):null;
   if(node)node.worldToLocal(point);
   return {key,point,node,button:layer.querySelector('[data-open="pin-'+key+'"]'),q:new Vector3()};
 };
 const points=[
   spot('charge',-.91,.96,1.95),
   spot('frunk',0,.78,-1.69,'bonnet_dummy'),
   spot('trunk',0,1.055,2.06,'boot_dummy'),
   spot('climate',0,1.36,-.09),
   spot('guard',-.925,.80,-.075)
 ];
 function project(camera,angle,near,width,height,lift){
   if(!enabled)return;
   const values=[angle,near,width,height,lift,camera.position.y,camera.fov].join('/');
   if(values===was)return;
   was=values;
   const side=Math.sin(angle),forward=Math.cos(angle),occupied=[];
   for(const {point,q,node,key,button} of points){
    let hide=near>.36||(key==='charge'&&side>-.21&&near<.55)||
     key==='frunk'&&forward<-.39||key==='trunk'&&forward>.39||key==='guard'&&Math.abs(side)<.54;
    if(hide){button.hidden=true;continue}
    q.copy(point);if(node)q.applyMatrix4(node.matrixWorld);
    if(key==='guard'&&side>0)q.x=-q.x;
    q.project(camera);
    let x=(1+q.x)*width/2,y=(1-q.y)*height/2;
    if(key==='charge'){x+=Math.min(17,width*.023);y-=Math.min(33,height*.103)}
    if(key==='climate')y-=Math.min(8,height*.024);
    if(key==='guard')y+=Math.min(14,height*.04);
    if(key==='trunk')y-=8;
    const distance=width<480?41:48;
    if(x<8||x>width-8||y<-12||y>height-2){button.hidden=true;continue}
    x=Math.max(22,Math.min(width-22,x));y=Math.max(24,Math.min(height-20,y));
    if(occupied.some(([u,v])=>Math.hypot(u-x,v-y)<distance)){button.hidden=true;continue}
    button.hidden=false;
    button.style.transform='translate3d('+Math.round(x)+'px,'+Math.round(y)+'px,0) translate(-50%,-50%)';
    occupied.push([x,y]);
   }
 }
 return {project,toggle(show){enabled=show;was='';layer.hidden=!show}};
}

// Live TPMS annotations follow each wheel through the orbit. Unknown readings
// stay empty and only a warning reported by the vehicle is highlighted.
export function makeTireLabels(host) {
 const layer=document.createElement('div');layer.className='wheel-readings';host.parentElement.append(layer);
 const locations=[[-.95,-1.56],[.95,-1.56],[-.95,1.30],[.95,1.30]];
 const all=locations.map(([x,z],i)=>{
    const node=document.createElement('span');node.className='wheel-tag';
    const line=document.createElement('i');line.className='wheel-line';
    const point=new Vector3(x,.33,z),at=new Vector3();
    const prefix=['VL','VR','HL','HR'][i];
    layer.append(line,node);return {node,line,point,at,prefix};
 });
 return (data,camera,width,height,elevation)=>{
   const open=Array.isArray(data.pressure)&&data.pressure.length===4&&elevation>1.17;
   if(!open){layer.hidden=true;return}
   layer.hidden=false;
   for (let i=0;i<all.length;i++) {
      const {node,line,point,at,prefix}=all[i],entry=data.pressure[i];
      at.copy(point).project(camera);
      const x=(1+at.x)*width/2,y=(1-at.y)*height/2;
      const sign=x>=width/2?1:-1;
      const tx=Math.max(52,Math.min(width-52,x+sign*Math.min(93,width*.20)));
      const ty=Math.max(19,Math.min(height-19,y));
      const value=entry?.bar;
      const label=data.wheelNames?.[i]||prefix;
    const valid=Number.isFinite(value)&&value>=0&&value<=10;
    const num=valid?value.toFixed(2).replace('.',data.decimal||','):'';
    const text=label+' · '+(valid?num+' bar':'–');
      if(node.textContent!==text)node.textContent=text;
      node.classList.toggle('alert',entry?.warn===true);
      node.style.transform='translate3d('+Math.round(tx)+'px,'+Math.round(ty)+'px,0) translate(-50%,-50%)';
      line.style.width=Math.max(0,Math.abs(tx-x)-43)+'px';
      line.style.transform='translate3d('+Math.round(Math.min(tx,x)+(sign===1?0:43))+'px,'+Math.round(ty)+'px,0)';
   }
 };
}
