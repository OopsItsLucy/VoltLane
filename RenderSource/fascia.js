import * as T from 'three';
import {metal} from './signature.js';

// Cross sections measured on the two bumper skins, in mm.
// Inlet = [height, inside x, outside x, depth at 0, 1/2, 1].
// Chin = [x, bottom y, top y, depth at the two edges].
const highland=[
 [480,839,840,1994,1993,1993],
 [471,772,843,2066,2030,1989],
 [460,687,843,2136,2072,1990],
 [454,659,842,2156,2085,1991],
 [448,721,842,2110,2056,1992],
 [440,781,842,2058,2027,1993],
 [432,806,841,2035,2015,1995],
 [422,811,840,2032,2014,1997],
 [403,810,839,2033,2015,1998],
 [375,804,835,2039,2020,2003],
 [345,795,829,2046,2028,2008],
 [310,783,819,2055,2037,2017],
 [277,768,806,2068,2049,2029],
 [260,757,797,2077,2058,2038],
 [250,746,783,2089,2072,2054],
 [244,737,764,2102,2089,2077],
 [240,717,742,2123,2112,2101],
 [237,690,710,2148,2140,2132],
 [234,657,659,2175,2175,2174],
];
const juniper=[
 [534,879,880,2083,2082,2082],
 [516,847,881,2082,2061,2082],
 [495,808,881,2125,2086,2083],
 [470,771,880,2159,2105,2084],
 [445,738,877,2186,2122,2086],
 [423,719,873,2200,2133,2089],
 [409,722,871,2197,2132,2090],
 [394,733,868,2187,2127,2091],
 [375,750,865,2191,2146,2092],
 [354,777,860,2169,2132,2093],
 [348,792,850,2156,2130,2102],
 [346,808,831,2141,2130,2120],
];
const splitter=[
 [0,192,232,2254,2353],
 [220,192,232,2240,2339],
 [385,191,232,2204,2306],
 [472,190,231,2172,2278],
 [528,188,230,2150,2256],
 [560,185,225,2138,2240],
 [586,183,212,2139,2211],
 [615,182,201,2126,2175],
 [650,181,196,2101,2144],
 [700,179,194,2058,2105],
 [773,180,195,2013,2043],
 [808,181,194,1981,2002],
 [836,184,192,1943,1955],
 [840,188,190,1942,1946],
];

function strip(parent,rows,material){
 const width=rows[0].length,indices=[];
 for(let y=1;y<rows.length;y++)for(let x=1;x<width;x++){
   const j=y*width+x;
   indices.push(j-width-1,j-width,j,j-width-1,j,j-1);
 }
 const mesh=new T.BufferGeometry();
 mesh.setAttribute('position',new T.Float32BufferAttribute(rows.flat(2),3));
 mesh.setIndex(indices);mesh.computeVertexNormals();
 parent.add(new T.Mesh(mesh,material));
}
export function fitFascia(c,attach){
 const sedan=c.asset==='HL';
 if(c.edition!=='performance'||(!sedan&&c.id!=='juniper'))return;
 const root=new T.Group();root.name='VoltLanePerformanceFascia';
 const duct=metal(0x080b10,.62,.06),vane=metal(0x252930,.41,.42),carbon=metal(0x141820,.385,.335);
 for(const side of [-1,1]){
   const rows=sedan?highland:juniper;
   function channel(profile,m){
     strip(root,rows.map(([y,x0,x1,z0,zm,z1])=>profile.map(([u,relief])=>{
        // Interpolate across the bend at the outer corner.
        const z=z0*(1-u)+z1*u+4*u*(1-u)*(zm-(z0+z1)/2);
        const x=x0+(x1-x0)*u;
        // The crossover has a moulded bumper ridge. Bridge the ridge
        // continuously so that the painted surface cannot pierce the vane.
        const skin=sedan?z:Math.max(z+2,2215-.739*(x-720)+Math.max(0,405-y)*.23);
        return [x*side,y,-skin-relief];
     })),m);
   }
   channel([[0,6],[.16,4],[.42,4],[.65,5],[.93,6],[1,8]],duct);
   channel([[.87,8],[.975,14],[1,8]],carbon);
   channel([[0,6],[.065,10],[.12,6]],vane);
   if(!sedan)channel([[.58,8],[.69,22],[.85,9]],vane);
   if(sedan){
      strip(root,[[0,2354,319],[196,2342,319],[376,2306,319],[440,2289,316],[486,2270,302],[530,2254,274],[564,2241,238]].map(([x,z,top])=>[
         [x*side,top,-z-9],[x*side,top-5,-z-6],[x*side,234,-z-14]
      ]),duct);
      strip(root,splitter.map(([x,low,high,z0,z1])=>[
         [x*side,high+9,-z1-14],[x*side,high-5,-z1-27],
         [x*side,low+4,-z1-13],[x*side,low,-z0+2]
      ]),carbon);
      strip(root,splitter.map(([x,low,high,,z])=>[
         [x*side,high-3,-z-26],[x*side,high-6,-z-29]
      ]),vane);
   }
 }
 root.scale.setScalar(.001);
 attach('nose',root);
}
