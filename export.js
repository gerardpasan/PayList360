/* PayList360 · Listado en PDF y Excel, hechos en el propio dispositivo y sin librerías. */
'use strict';
const ESTADO={ok:'Al día',pc:'Por confirmar',ve:'Vencido',pe:'Pendiente'};
function filas(ev){const d=ev.doc,r=resumen(d,ev.pagos);return{d,r,c:conceptos(d)}}
// ---------- PDF ----------
function pdf(ev){const{d,r,c}=filas(ev),W=595,H=842,M=40,pags=[];let o='',y=0;
 const WIN={'€':128,'…':133,'–':150,'—':151,'‘':145,'’':146,'“':147,'”':148,'•':149};
 const cod=t=>[...String(t)].map(ch=>{const n=WIN[ch]||ch.codePointAt(0);return n>255||n<32?'?':'()\\'.includes(ch)?'\\'+ch:n>126?'\\'+n.toString(8).padStart(3,'0'):ch}).join('');
 const an=t=>[...String(t)].reduce((s,ch)=>s+(/[\d€]/.test(ch)?.556:/[.,;:|!'ilj ]/.test(ch)?.278:/[A-ZÁÉÍÓÚÑ]/.test(ch)?.69:/[mw]/.test(ch)?.78:.54),0);
 const corta=(t,w,z)=>{t=String(t);if(an(t)*z<=w)return t;while(t&&an(t+'…')*z>w)t=t.slice(0,-1);return t+'…'};
 const tx=(t,x,yy,z=10,b=0,col='0.13 0.10 0.16',der=0)=>{const s=String(t);o+=`BT /F${b?2:1} ${z} Tf ${col} rg ${(der?x-an(s)*z:x).toFixed(1)} ${yy.toFixed(1)} Td (${cod(s)}) Tj ET\n`};
 const raya=(yy,g='0.86')=>{o+=`${g} G 0.7 w ${M} ${yy.toFixed(1)} m ${W-M} ${yy.toFixed(1)} l S\n`};
 const X=[M,300,372,444,W-M];
 const cab=()=>{o+=`0.357 0.173 0.435 rg ${M} ${y-6} ${W-2*M} 20 re f\n`;['Persona','Total','Confirmado','Por conf.','Pendiente'].forEach((t,i)=>tx(t,i?X[i]:X[0]+6,y,9,1,'1 1 1',i>0));y-=22};
 const nueva=()=>{if(o)pags.push(o);o='';y=H-50;tx('PayList360',W-M,y,9,1,'0.357 0.173 0.435',1)};
 const cabe=n=>{if(y-n<55){nueva();y-=26;return 1}return 0};
 nueva();tx(corta(d.n,400,18),M,y,18,1);y-=18;tx(`${dia(d.f)} · organiza ${d.o} · listado del ${dia(hoy())}`,M,y,10,0,'0.38 0.34 0.42');y-=30;
 [['Previsto',r.tot],['Confirmado',r.conf],['Por confirmar',r.pend],['Pendiente',r.falta]].forEach(([t,v],i)=>{tx(t,M+i*130,y,9,0,'0.38 0.34 0.42');tx(eur(v),M+i*130,y-17,15,1)});y-=48;
 cab();for(const x of r.l){if(cabe(30))cab();tx(corta(x.p.n,190,10.5),X[0]+6,y,10.5,1);const t=d.tip.find(z=>z.i===x.p.t);tx(corta([t&&t.n,ESTADO[x.e],x.p.m].filter(Boolean).join(' · '),200,8.5),X[0]+6,y-11,8.5,0,'0.38 0.34 0.42');[x.tot,x.conf,x.pend,Math.max(0,x.tot-x.conf-x.pend)].forEach((v,i)=>tx(eur(v),X[i+1],y,10,0,undefined,1));raya(y-17);y-=30}
 cabe(60+c.l.length*16);y-=14;tx('Previsto por concepto',M,y,12,1);y-=18;for(const x of c.l){cabe(16);tx(corta(x.n,300,10),M+6,y,10);tx(eur(x.c),X[2],y,10,0,undefined,1);y-=16}
 if(c.aj){tx('Importes individuales (descuentos y ajustes)',M+6,y,10);tx((c.aj<0?'-':'+')+eur(Math.abs(c.aj)),X[2],y,10,0,undefined,1);y-=16}tx('Total',M+6,y,10,1);tx(eur(r.tot),X[2],y,10,1,undefined,1);y-=30;
 if(ev.pagos.length){cabe(50);tx('Pagos',M,y,12,1);y-=18;for(const x of[...ev.pagos].sort((a,b)=>a.f<b.f?-1:1)){cabe(16);const p=d.per.find(z=>z.i===x.q);tx(corta(`${dia(x.f)} · ${p?p.n:'—'} · ${FORMA[x.w]} · ${{c:'Confirmado',p:'Por confirmar',r:'Rechazado'}[x.e]}`,400,9.5),M+6,y,9.5);tx(eur(x.c),W-M,y,9.5,1,undefined,1);y-=15}}
 pags.push(o);
 const ob=['<</Type/Catalog/Pages 2 0 R>>',`<</Type/Pages/Kids[${pags.map((_,i)=>5+i*2+' 0 R').join(' ')}]/Count ${pags.length}>>`,'<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>','<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold/Encoding/WinAnsiEncoding>>'];
 pags.forEach((s,i)=>{s+=`BT /F1 8 Tf 0.38 0.34 0.42 rg ${M} 28 Td (${cod('Hecho con PayList360 · appsis360.com')}) Tj ET BT /F1 8 Tf ${W-M-30} 28 Td (${i+1} de ${pags.length}) Tj ET\n`;ob.push(`<</Type/Page/Parent 2 0 R/MediaBox[0 0 ${W} ${H}]/Resources<</Font<</F1 3 0 R/F2 4 0 R>>>>/Contents ${6+i*2} 0 R>>`,`<</Length ${s.length}>>stream\n${s}\nendstream`)});
 let f='%PDF-1.4\n';const pos=ob.map((x,i)=>{const n=f.length;f+=`${i+1} 0 obj\n${x}\nendobj\n`;return n}),q=f.length;
 f+=`xref\n0 ${ob.length+1}\n0000000000 65535 f \n${pos.map(n=>String(n).padStart(10,'0')+' 00000 n \n').join('')}trailer\n<</Size ${ob.length+1}/Root 1 0 R>>\nstartxref\n${q}\n%%EOF`;
 return new Blob([f],{type:'application/pdf'})}
// ---------- Excel ----------
const CRC=Array.from({length:256},(_,n)=>{for(let k=0;k<8;k++)n=n&1?0xEDB88320^(n>>>1):n>>>1;return n>>>0});
function zip(arch){const E=new TextEncoder(),p=[],dir=[];let off=0;const u=(...a)=>{const b=new Uint8Array(a.reduce((s,x)=>s+x[1],0)),v=new DataView(b.buffer);let i=0;for(const[n,t]of a){t===2?v.setUint16(i,n,true):v.setUint32(i,n,true);i+=t}return b};
 for(const[n,t]of arch){const nb=E.encode(n),d=E.encode(t);let c=~0;for(const x of d)c=CRC[(c^x)&255]^(c>>>8);c=~c>>>0;const com=[[20,2],[0x800,2],[0,2],[0,2],[0x5921,2],[c,4],[d.length,4],[d.length,4],[nb.length,2],[0,2]];
  p.push(u([0x04034b50,4],...com),nb,d);dir.push(u([0x02014b50,4],[20,2],...com,[0,2],[0,2],[0,2],[0,4],[off,4]),nb);off+=30+nb.length+d.length}
 const l=dir.reduce((s,x)=>s+x.length,0);return new Blob([...p,...dir,u([0x06054b50,4],[0,2],[0,2],[arch.length,2],[arch.length,2],[l,4],[off,4],[0,2])],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'})}
function excel(ev){const{d,r,c}=filas(ev),x=t=>String(t).replace(/[\x00-\x08\x0b\x0c\x0e-\x1f]/g,'').replace(/[&<>"]/g,s=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[s]));
 const col=i=>String.fromCharCode(65+i),D=v=>({f:Math.round((Date.UTC(...v.split('-').map((n,i)=>i===1?n-1:+n))-Date.UTC(1899,11,30))/864e5)});
 const cel=(v,i,n,b)=>v===''||v==null?'':typeof v==='string'?`<c r="${col(i)+n}" t="inlineStr" s="${b?1:0}"><is><t xml:space="preserve">${x(v)}</t></is></c>`:v.s?`<c r="${col(i)+n}" s="${b?3:2}"><f>${v.s}</f><v>${v.v/100}</v></c>`:v.f?`<c r="${col(i)+n}" s="4"><v>${v.f}</v></c>`:`<c r="${col(i)+n}" s="${b?3:2}"><v>${v/100}</v></c>`;
 const hoja=(w,f,neg)=>`<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>${w.map((a,i)=>`<col min="${i+1}" max="${i+1}" width="${a}" customWidth="1"/>`).join('')}</cols><sheetData>${f.map((l,j)=>`<row r="${j+1}">${l.map((v,i)=>cel(v,i,j+1,j===0||neg.includes(j))).join('')}</row>`).join('')}</sheetData></worksheet>`;
 const n=r.l.length,sum=(L,v)=>n?{s:`SUM(${L}2:${L}${n+1})`,v}:0;
 const h1=[['Persona','Tipo','Estado','Total','Confirmado','Por confirmar','Pendiente','Nota'],...r.l.map((z,i)=>[z.p.n,(d.tip.find(t=>t.i===z.p.t)||{}).n||'',ESTADO[z.e],z.tot,z.conf,z.pend,{s:`MAX(0,D${i+2}-E${i+2}-F${i+2})`,v:Math.max(0,z.tot-z.conf-z.pend)},z.p.m||'']),['Total','','',sum('D',r.tot),sum('E',r.conf),sum('F',r.pend),sum('G',r.falta)]];
 const h2=[['Concepto','Previsto'],...c.l.map(z=>[z.n,z.c]),['Importes individuales',c.aj],['Total',{s:`SUM(B2:B${c.l.length+2})`,v:r.tot}]];
 const h3=[['Fecha','Persona','Forma de pago','Importe','Estado','Apuntado por','Motivo'],...[...ev.pagos].sort((a,b)=>a.f<b.f?-1:1).map(z=>[D(z.f),(d.per.find(p=>p.i===z.q)||{}).n||'',FORMA[z.w],z.c,{c:'Confirmado',p:'Por confirmar',r:'Rechazado'}[z.e],z.o?'Organizador':'Participante',z.m||''])];
 const ns='http://schemas.openxmlformats.org/',R=ns+'officeDocument/2006/relationships',hj=['Personas','Conceptos','Pagos'],X='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
 return zip([['[Content_Types].xml',`${X}<Types xmlns="${ns}package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${hj.map((_,i)=>`<Override PartName="/xl/worksheets/sheet${i+1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}</Types>`],
 ['_rels/.rels',`${X}<Relationships xmlns="${ns}package/2006/relationships"><Relationship Id="rId1" Type="${R}/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
 ['xl/workbook.xml',`${X}<workbook xmlns="${ns}spreadsheetml/2006/main" xmlns:r="${R}"><sheets>${hj.map((z,i)=>`<sheet name="${z}" sheetId="${i+1}" r:id="rId${i+1}"/>`).join('')}</sheets></workbook>`],
 ['xl/_rels/workbook.xml.rels',`${X}<Relationships xmlns="${ns}package/2006/relationships">${hj.map((_,i)=>`<Relationship Id="rId${i+1}" Type="${R}/worksheet" Target="worksheets/sheet${i+1}.xml"/>`).join('')}<Relationship Id="rId4" Type="${R}/styles" Target="styles.xml"/></Relationships>`],
 ['xl/styles.xml',`${X}<styleSheet xmlns="${ns}spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0.00\\ &quot;€&quot;"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="5"><xf/><xf fontId="1" applyFont="1"/><xf numFmtId="164" applyNumberFormat="1"/><xf numFmtId="164" fontId="1" applyNumberFormat="1" applyFont="1"/><xf numFmtId="14" applyNumberFormat="1"/></cellXfs></styleSheet>`],
 ['xl/worksheets/sheet1.xml',hoja([28,16,15,12,13,14,12,30],h1,[n+1])],['xl/worksheets/sheet2.xml',hoja([34,14],h2,[c.l.length+2])],['xl/worksheets/sheet3.xml',hoja([12,28,16,12,15,15,34],h3,[])]])}
