import assert from "node:assert/strict";
import {readFileSync as read} from "node:fs";
import {runInNewContext} from "node:vm";
const code=read(new URL('../VoltLane/Renderer/Report.js',import.meta.url),'utf8');
const kind="drives",history="software-update-history",today="2026-03-26";
const page=(path,text,rows,opts={})=>{
  const cells=words=>words.map(innerText=>({innerText}));
  const document={
    body:{innerText:text},querySelector:()=>opts.login?{}:null,
    querySelectorAll:query=>query==='table tr'?rows.map(row=>({querySelectorAll:()=>cells(row)})):cells([opts.name??'Aurora'])
  };
  const location={origin:opts.origin||'https://www.notateslaapp.com',pathname:'/vehicles/'+(opts.number??1)+'/'+path};
  const get=runInNewContext('('+code+')',{document,location},{timeout:2000});
  return JSON.parse(JSON.stringify(get(path,today,opts.profile??'Aurora',opts.slot??1)));
};
const heading='Aurora • 2026 Highlights Distance Traveled 13,641 km Annual Projection 30,213 km';
const rows=[['Mar 26, 2026','43 km','121,690 km'],['Mar 25, 2026','0 km','121,647 km']];
const obj=page(kind,heading,rows);
assert.equal(obj.yearKm,13641);assert.equal(obj.forecast,30213);
assert.equal(obj.odometer,121690);assert.equal(obj.daily[0].km,43);
assert.equal(obj.daily[1].km,0);assert.equal(obj.date,today);
assert.equal(page(kind,heading,rows,{name:'Other'}).error,'car');
assert.equal(page(kind,heading,rows,{login:true}).error,'login');
assert.equal(page(kind,heading,rows,{origin:'https://other.invalid'}).error,'url');
assert.equal(page(kind,heading,[rows[0],rows[0]]).error,'drives');
assert.equal(page(kind,heading,[]).error,'empty');
assert.equal(page(kind,heading.replace('2026','2023'),rows).error,'drives');
assert.equal(page(kind,heading,[['Mar 26, 2026','14 mi','100,000 mi']]).daily[0].km,22.5);
const updates=[['March 2026'],['2026.4.10','','Mar 20 — 13:15'],['2026.4.8','FSD v14.3 Lite','Mar 6'],['December 2025'],['v2025.44.7','FSD (Supervised) v13.4','Dec 23']];
const sw=page(history,'',updates);
assert.equal(sw.firmware,'2026.4.10');assert.equal(sw.fsd,'');
assert.equal(sw.releases[1].fsd,'14.3 Lite');assert.equal(sw.releases[2].date,'2025-12-23');
assert.equal(page(history,'',[['2026.4.10','','Mar 19']]).error,'date');
assert.equal(page(history,'',[['March 2026'],['2026.4.10','FSD v14.4','Mar 30']]).error,'date');
assert.equal(page(history,'',updates,{name:'Else'}).error,'car');
const alt={name:"  SeñoRa  \u200bLuz  ",profile:"sen\u0303ora luz",slot:2,number:2};
assert.equal(page(kind,heading,rows,alt).forecast,30213);
assert.equal(page(history,'',updates,alt).firmware,'2026.4.10');
assert.equal(page(history,'',updates,{...alt,slot:1}).error,'url');
assert.equal(page(kind,heading,rows,{...alt,number:3}).error,'url');
assert.equal(page(kind,heading,rows,{...alt,profile:""}).error,'car');
assert.equal(page(kind,heading,rows,{...alt,profile:"Luz"}).error,'car');
assert.equal(page(kind,heading,rows,{slot:0,number:0}).error,'url');
assert.equal(page(kind,heading,rows,{slot:1.5,number:1.5}).error,'url');
assert.equal(page(kind,heading,rows,{slot:10000,number:10000}).error,'url');
assert.equal(page(kind,heading,rows,{slot:"1/../2"}).error,'url');
console.log('Report checks: 30 passed');

// More than four weeks from the one already loaded table, no extra requests.
const pastDays=Array.from({length:380},(_,i)=>{
 const d=new Date(Date.UTC(2026,2,26-i));
 return [d.toLocaleDateString('en-US',{timeZone:'UTC',month:'short',year:'numeric',day:'numeric'}),i===40?'0 km':'8 km',(123000-8*i)+' km'];
});
const yearReport=page(kind,heading,pastDays);
assert.equal(yearReport.daily.length,366);
assert.equal(yearReport.daily[40].km,0);
assert.equal(yearReport.daily[365].date,'2025-03-26');
console.log('Weekly history · one table, 366-day cap, old zero and year boundary passed.');
