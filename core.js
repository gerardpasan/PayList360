/* PayList360 · Cálculo: importes en céntimos, plazos y estados. Sin acceso a la pantalla ni a la red. */
'use strict';
const eur=c=>{const n=Math.round(c)/100;return n.toLocaleString('es-ES',{minimumFractionDigits:c%100?2:0,maximumFractionDigits:2,useGrouping:'always'})+' €'};
// "1.234,50", "1234.5", "80 €" → céntimos; null si no es un importe
const cent=t=>{let s=String(t??'').replace(/[€\s]/g,'');if(!s)return null;
 if(/,/.test(s))s=s.replace(/\./g,'').replace(',','.');else if(/^\d{1,3}(\.\d{3})+$/.test(s))s=s.replace(/\./g,'');
 return /^\d{1,7}(\.\d{1,2})?$/.test(s)?Math.round(parseFloat(s)*100):null};
const inp=c=>c==null?'':(c/100).toFixed(c%100?2:0).replace('.',',');
const pct=p=>String(p).replace('.',',');
const hoy=()=>{const d=new Date();return iso(d)};
const iso=d=>d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+String(d.getDate()).padStart(2,'0');
const MES='ene feb mar abr may jun jul ago sep oct nov dic'.split(' ');
const dia=f=>{const[a,m,d]=String(f).split('-').map(Number);return d+' '+MES[m-1]+' '+a};
const dias=(f,n)=>{const[a,m,d]=f.split('-').map(Number);return iso(new Date(a,m-1,d+n))};
const base=doc=>doc.con.reduce((s,x)=>s+x.c,0);
const tipoTotal=(doc,t)=>doc.con.reduce((s,x)=>s+(t.m[x.i]??x.c),0);
const total=(doc,p)=>{if(p.c!=null)return p.c;const t=p.t&&doc.tip.find(x=>x.i===p.t);return t?tipoTotal(doc,t):base(doc)};
// Los plazos van en % o en euros. En euros, cada uno pide su cantidad y el último se ajusta al total de la persona
const enEuros=doc=>doc.pla.length>1&&doc.pla.every(x=>x.c!=null);
// Reparte el total en plazos; el último se queda el resto. k: número de plazo
function partes(doc,tot){let hecho=0,s=0;const u=enEuros(doc),l=doc.pla.map((x,k)=>{s+=u?x.c:x.p;const ac=k===doc.pla.length-1?tot:u?Math.min(tot,s):Math.round(tot*s/100),c=ac-hecho;hecho=ac;return{k,f:x.f,c,ac}});return tot>0?l.filter(x=>x.c>0):l}
// En euros: el último plazo es lo que queda, y se apunta también el % aproximado
function cuadra(doc){if(!enEuros(doc))return;const l=doc.pla,b=base(doc),u=l[l.length-1];let s=0,q=0;l.forEach(x=>{if(x!==u){s+=x.c;x.p=b?Math.max(.01,Math.round(x.c/b*1e4)/100):1;q+=x.p}});u.c=b-s;u.p=Math.round((100-q)*100)/100}
// Todo lo que se sabe de una persona. Estados: ok al día, pc por confirmar, ve vencido, pe pendiente
function cuenta(doc,p,pagos,h){h=h||hoy();
 const tot=total(doc,p),mios=pagos.filter(x=>x.q===p.i),sum=e=>mios.filter(x=>x.e===e).reduce((s,x)=>s+x.c,0),conf=sum('c'),pend=sum('p');
 const pla=partes(doc,tot).map(x=>({...x,e:conf>=x.ac?'ok':conf+pend>=x.ac?'pc':x.f<h?'ve':'pe',falta:Math.max(0,Math.min(x.c,x.ac-conf-pend))}));
 const i=pla.findIndex(x=>x.e!=='ok');
 const e=i<0?'ok':pla.some(x=>x.e==='ve')?'ve':pend>0?'pc':i>0&&pla[i-1].c>0?'ok':'pe';
 // lo que toca reclamar ahora: lo vencido o, si no hay, el siguiente plazo
 const ven=pla.filter(x=>x.e==='ve'),sig=pla.find(x=>x.e==='pe'),ult=ven.length?ven[ven.length-1]:sig;
 return{tot,conf,pend,falta:Math.max(0,tot-conf),e,pla,debe:ult?Math.max(0,ult.ac-conf-pend):0,vence:ult?ult.f:null,vencido:ven.length>0,n:ult?ult.k:-1}}
function resumen(doc,pagos,h){const l=doc.per.map(p=>({p,...cuenta(doc,p,pagos,h)})),s=k=>l.reduce((a,x)=>a+x[k],0);
 const tot=s('tot'),conf=s('conf'),pend=s('pend');
 return{l,tot,conf,pend,falta:Math.max(0,l.reduce((a,x)=>a+Math.max(0,x.tot-x.conf-x.pend),0)),porConf:pagos.filter(x=>x.e==='p').length,ve:l.filter(x=>x.e==='ve').length,ok:l.filter(x=>x.e==='ok').length,todo:l.length>0&&l.every(x=>x.conf>=x.tot)&&!pend}}
// Lo previsto por concepto, con los importes individuales aparte
function conceptos(doc){let aj=0;const m=Object.fromEntries(doc.con.map(x=>[x.i,0]));
 for(const p of doc.per){const t=p.t&&doc.tip.find(x=>x.i===p.t);let s=0;for(const x of doc.con){const c=t?(t.m[x.i]??x.c):x.c;m[x.i]+=c;s+=c}if(p.c!=null)aj+=p.c-s}
 return{l:doc.con.map(x=>({n:x.n,c:m[x.i]})),aj}}
// Móvil → cifras con prefijo, o '' si no lo es
const movil=t=>{let s=String(t||'').replace(/[^\d+]/g,'');if(s.startsWith('00'))s='+'+s.slice(2);if(s.startsWith('+'))return /^\+\d{8,15}$/.test(s)?s.slice(1):'';return /^[6-9]\d{8}$/.test(s)?'34'+s:/^34[6-9]\d{8}$/.test(s)?s:''};
// "Ana López 612 345 678" → {n,t}
function lineas(txt){return String(txt).split(/\r?\n/).map(l=>{const m=l.match(/^(.*?)[\s,;:\t]*((?:\+|00)?\d[\d\s.\-()]{7,})\s*$/);const t=m?movil(m[2]):'';return{n:(t?m[1]:l).replace(/[\t;]+/g,' ').replace(/^[\s\-•*]+|[\s,;:]+$/g,'').slice(0,40).trim(),t}}).filter(x=>x.n)}
const canon=o=>JSON.stringify(o,(k,v)=>v&&typeof v==='object'&&!Array.isArray(v)?Object.fromEntries(Object.entries(v).sort(([a],[b])=>a<b?-1:1)):v);
// Junta dos cambios hechos a la vez sobre la misma base: b base, l lo mío, r lo de los demás.
// Si los dos tocan lo mismo, se queda lo mío. Devuelve null si el reparto en plazos no encaja
function mezcla(b,l,r){const ig=(x,y)=>canon(x)===canon(y),cp=x=>JSON.parse(JSON.stringify(x)),val=(x,y,z)=>ig(y??null,x??null)?z:y;
 const lista=(B,L,R)=>{const m=a=>new Map(a.map(x=>[x.i,x])),bm=m(B),lm=m(L),rm=m(R),o=[];
  for(const x of R){const lx=lm.get(x.i),bx=bm.get(x.i);if(!lx){if(!bx)o.push(cp(x));continue}if(!bx){o.push(cp(lx));continue}const y={};for(const k of new Set([...Object.keys(x),...Object.keys(lx)]))y[k]=val(bx[k],lx[k],x[k]);o.push(cp(y))}
  for(const x of L)if(!rm.has(x.i)&&!bm.has(x.i))o.push(cp(x));return o};
 const d={};for(const k of['n','f','o','d','b'])d[k]=val(b[k],l[k],r[k])??'';
 for(const k of['con','tip','per'])d[k]=lista(b[k],l[k],r[k]);d.pla=cp(val(b.pla,l.pla,r.pla));
 const ci=new Set(d.con.map(x=>x.i)),ti=new Set(d.tip.map(x=>x.i));d.tip.forEach(t=>Object.keys(t.m).forEach(k=>{if(!ci.has(k))delete t.m[k]}));d.per.forEach(p=>{if(p.t&&!ti.has(p.t))p.t=null});
 if(!d.con.length||d.per.length>150)return null;
 if(enEuros(d)&&d.pla.reduce((s,x)=>s+x.c,0)!==base(d)){cuadra(d);if(d.pla.some(x=>!(x.c>0)||!(x.p>0)))return null}return d}
if(typeof module!=='undefined')module.exports={mezcla,enEuros,cuadra,eur,cent,inp,hoy,iso,dia,dias,base,total,partes,cuenta,resumen,conceptos,movil,lineas,canon};
