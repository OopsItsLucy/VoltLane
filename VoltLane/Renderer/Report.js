// Executed in WebKit's isolated client world on exactly the two report pages.
// Do not access web storage, account settings, forms or cookies.
(kind,today,profile,slot)=>{
  if(!Number.isInteger(slot)||slot<1||slot>9999)return {error:'url'};
  const drives=kind==='drives';
  const wanted=drives?'drives':'software-update-history';
  if(kind!==wanted||location.origin!=='https://www.notateslaapp.com'||location.pathname.replace(/\/$/,'')!=='/vehicles/'+slot+'/'+wanted)return {error:'url'};
  if(document.querySelector('input[type=password]'))return {error:'login'};
  const tidy=s=>(s||'').replace(/\u200b/g,'').replace(/\s+/g,' ').trim();
  const txt=node=>tidy(node.innerText||node.textContent);
  const items=s=>Array.from(document.querySelectorAll(s));
  if(typeof profile!=='string'||profile.length>80||!tidy(profile))return {error:'car'};
  const canonical=s=>tidy(s).normalize('NFC').toLowerCase();
  if(!items('h1,h2,h3,h4,h5,h6').some(h=>canonical(txt(h))===canonical(profile)))return {error:'car'};
  const pad=n=>String(n).padStart(2,'0');
  const months='jan feb mar apr may jun jul aug sep oct nov dec'.split(' ');
  function parseDate(s,year){
    const m=/\b([A-Za-z]{3})[A-Za-z]*\s+(\d{1,2})(?:,?\s+(20\d\d))?\b/.exec(s);
    if(!m)return;
    const month=months.indexOf(m[1].toLowerCase())+1,y=m[3]||year;
    if(!month||!y)return;
    const iso=y+'-'+pad(month)+'-'+pad(+m[2]);
    const d=new Date(iso+'T00:00:00Z');
    if(!Number.isFinite(d.getTime()) || d.toISOString().slice(0,10)!==iso||iso>today)return;
    return iso;
  }
  const rows=items('table tr').slice(0,1500);
  if(drives){
    const re=/(\d[\d.,\s]{0,14})\s*(km|mi|miles|kilometers|kilometres)\b/i;
    function distance(s,exact=true){
      const m=(exact?new RegExp('^'+re.source+'$','i'):re).exec(s);
      if(!m)return;
      let raw=m[1].replace(/\s/g,'');
      if(/^\d{1,3}(?:[.,]\d{3})+$/.test(raw))raw=raw.replace(/[.,]/g,'');
      else if(raw.includes('.')&&raw.includes(','))raw=raw.replace(raw.lastIndexOf('.')>raw.lastIndexOf(',')?/,/g:/\./g,'');
      raw=raw.replace(',','.');
      if(!/^\d{1,7}(?:\.\d{1,3})?$/.test(raw))return;
      return Math.round(+raw*(/^mi/i.test(m[2])?1.609344:1)*10)/10;
    }
    const body=tidy(document.body.innerText);
    const h=/\b(20\d\d)\s+highlights?\b/i.exec(body);
    if(!h)return {error:'format'};
    const details=body.substring(h.index+h[0].length,h.index+h[0].length+360);
    function summary(rx){const m=rx.exec(details);return m?distance(details.slice(m.index+m[0].length),false):undefined}
    const yearKm=summary(/distance travel(?:l)?ed\s*[:–-]?\s*/i);
    const forecast=summary(/annual projection\s*[:–-]?\s*/i);
    if(!Number.isFinite(yearKm)||!Number.isFinite(forecast))return {error:'format'};
    const days=new Map();
    for(const tr of rows){
      const cols=Array.from(tr.querySelectorAll('td'),txt);
      if(cols.length<3)continue;
      const date=parseDate(cols[0]);
      if(!date)continue;
      const km=distance(cols[1]),odo=distance(cols[2]);
      if(days.has(date)||!(km>=0&&km<=5000&&odo>=km&&odo>0))return {error:'drives'};
      days.set(date,{date,km,odo});
    }
    const sorted=Array.from(days.values()).sort((a,b)=>b.date.localeCompare(a.date)).slice(0,366);
    if(!sorted.length)return {error:'empty'};
    const date=sorted[0].date,odometer=sorted[0].odo;
    if(!date.startsWith(h[1])||yearKm>odometer||forecast>1000000||sorted.some(x=>x.odo>odometer+1))return {error:'drives'};
    return {date,odometer,yearKm,forecast,daily:sorted.map(({date,km})=>({date,km}))};
  }
  let year;const releases=[];
  for(const row of rows){
    const cells=Array.from(row.querySelectorAll('th,td'),txt);
    if(cells.length===1){const y=cells[0].match(/\b20\d\d\b/);if(y)year=y[0];continue}
    if(cells.length<3)continue;
    const fw=cells[0].replace(/^v/,'');
    if(!/^20\d\d(?:\.\d{1,4}){2,4}$/.test(fw))continue;
    const date=parseDate(cells.at(-1),year);
    if(!date)return {error:'date'};
    const v=cells[1].match(/^(?:FSD(?: \(Supervised\))?\s*)?v?(\d{1,2}(?:\.\d{1,4}){1,4}(?: Lite| Supervised)?)$/i);
    releases.push({date,firmware:fw,fsd:v?v[1]:''});
    if(releases.length>=10)break;
  }
  if(!releases.length)return {error:'format'};
  releases.sort((a,b)=>b.date.localeCompare(a.date));
  return {firmware:releases[0].firmware,fsd:releases[0].fsd,releases};
}
