import * as T from 'three';

// A sweep, ceiling silk, flags and strip lights in linear radiance. Capture
// them once in a filtered environment, not with extra per-frame lights.
export function studio(renderer) {
 const set=new T.Scene();
 const geometry=new T.BoxGeometry(8,8,8);
 const material=new T.ShaderMaterial({
  side:T.BackSide,depthWrite:false,
  vertexShader:'varying vec3 ray; void main(){ray=position; gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.0);}',
  fragmentShader:
 'varying vec3 ray;\n'+
 'float band(float x, float lo,float hi,float d){return smoothstep(lo-d,lo,x)*(1.0-smoothstep(hi,hi+d,x));}\n'+
 'float silk(vec2 p,vec2 size,float feather){vec2 q=abs(p)/size;return 1.0-smoothstep(1.-feather,1.+feather,max(q.x,q.y));}\n'+
 'void main(){\n'+
 ' vec3 n=normalize(ray);float y=n.y;float rho=length(n.xz);\n'+
 ' vec3 c=mix(vec3(.026,.028,.034),vec3(.039,.052,.082),smoothstep(-.4,.15,y));\n'+
 ' vec3 white=vec3(.98,.99,1.0),cool=vec3(.71,.828,1.),warm=vec3(1.,.876,.782);\n'+
 ' c+=vec3(.046,.051,.068)*band(y,-1.,-.47,.42);\n'+
 ' c+=cool*(.136+.09*n.z)*band(y,-.25,-.195,.078);\n'+
 ' c+=cool*.062*band(y,.007,.13,.06);\n'+
 ' vec2 uv=vec2(n.x,n.z)/max(y,.05);\n'+
 ' if(y>0.){\n'+
 ' c+=white*silk(uv-vec2(.34,-.16),vec2(1.11,2.29),.493)*1.48;\n'+
 ' c+=cool*silk(uv-vec2(.71,.12),vec2(.41,2.19),.162)*1.33;\n'+
 ' c+=white*silk(uv-vec2(-1.06,.1),vec2(.03,2.37),.34)*3.2;\n'+
 ' c+=white*silk(uv-vec2(1.38,.1),vec2(.039,2.81),.25)*3.7;\n'+
 ' }\n'+
 ' float s=y-n.z*.097;\n'+
 ' c+=cool*band(s,.18,.21,.019)*pow(abs(n.x),1.8)*2.84;\n'+
 ' c+=(n.x>0.?cool:warm)*band(s,.263,.527,.12)*pow(abs(n.x),3.7)*.97;\n'+
 ' c+=warm*band(y,.35,.5,.18)*smoothstep(.2,.8,-n.z)*.98;\n'+
 ' c+=cool*band(y,.085,.185,.025)*smoothstep(.3,.83,n.z)*5.27;\n'+
 ' c+=white*band(y,.038,.063,.015)*smoothstep(.35,.91,-n.z)*3.58;\n'+
 ' c+=vec3(.026,.039,.066)*smoothstep(.83,1.,rho);\n'+
 ' gl_FragColor=vec4(c,1.);\n'+
 '}'
 });
 set.add(new T.Mesh(geometry,material));
 const gen=new T.PMREMGenerator(renderer);
 const target=gen.fromScene(set,.006,.1,15);
 gen.dispose();geometry.dispose();material.dispose();
 return target;
}

// Reference wheel contact patches measured in the coordinate system of
// each body. A sheet of black beneath the tyres would kill the reflection.
export function makeShadow(){
 const s=document.createElement('canvas');s.width=448;s.height=832;const g=s.getContext('2d');
 function smear(x,y,w,h,opacity,blur,r){
   g.save();g.fillStyle='rgba(0,0,0,'+opacity+')';g.shadowColor='rgba(0,0,0,'+opacity+')';g.shadowBlur=blur;g.shadowOffsetX=650;
   g.beginPath();g.roundRect(x-650,y,w,h,Math.min(w,h)*r);g.fill();g.restore();
 }
 const mat=new T.MeshBasicMaterial({map:new T.CanvasTexture(s),transparent:true,opacity:.99,depthWrite:false});
 const sh=new T.Mesh(new T.PlaneGeometry(3.5,6.5),mat);sh.rotation.x=-Math.PI/2;sh.position.y=.003;sh.renderOrder=-2;
 let last;
 sh.fit=shape=>{
   if(last===shape.id)return;
   last=shape.id;
   const length=shape.truck?5.56:shape.S||shape.X?5:4.7*shape.stretch;
   const width=shape.truck||shape.S||shape.X?2.02:1.855;
   const w=width*128,h=length*128;
   g.clearRect(0,0,448,832);
   smear(224-w*.51,416-h*.48,w*1.02,h*.98,.62,47,.42);
   smear(224-w*.47,416-h*.476,w*.94,h*.952,.79,22,.39);
   smear(224-w*.44,416-h*.45,w*.88,h*.90,.91,9,.35);
   for(const [x,,z] of shape.wheels||[[.82,0,-1.559],[.82,0,1.301]]){
      for(const a of [-1,1]){
        const mid=224+a*x*128,row=416+z*shape.stretch*128;
        smear(mid-21,row-35,42,70,.71,13,.44);
        smear(mid-16,row-14,32,28,1,3.8,.29);
      }
   }
   mat.map.needsUpdate=true;
 };
 return sh;
}
