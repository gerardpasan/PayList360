-- PayList360 · Tablas pl360_ sin acceso directo. La app solo llama a funciones que comprueban la clave.
-- Claves guardadas solo como huella: la del evento (organizador) y la de cada participante (su enlace).
-- Los móviles no llegan aquí: se quedan en el dispositivo de quien organiza.
create table public.pl360_eventos(
  id uuid primary key default gen_random_uuid(), key_hash text not null unique,
  doc jsonb not null, fecha date not null, rev int not null default 1,
  cerrado_at timestamptz, borra_at timestamptz not null,
  creado timestamptz not null default now(), cambiado timestamptz not null default now());
create index on public.pl360_eventos(borra_at);
create index on public.pl360_eventos(creado);
create table public.pl360_personas(
  ev uuid not null references public.pl360_eventos(id) on delete cascade,
  per text not null, hash text not null unique,
  resp jsonb, -- contestación: {t: ya|no, m: comentario, f: fecha, e: p|c (revisada), a: respuesta de quien organiza}
  primary key(ev,per));
create table public.pl360_pagos(
  id uuid primary key, ev uuid not null, per text not null,
  c int not null check(c between 1 and 10000000), f date not null,
  forma text not null check(forma in('bizum','transferencia','efectivo','otra')),
  estado text not null check(estado in('p','c','r')), -- por confirmar, confirmado, rechazado
  motivo text not null default '' check(length(motivo)<=200),
  por text not null check(por in('p','o')), -- lo apuntó el participante o el organizador
  nota text not null default '' check(length(nota)<=200), -- la ven quien organiza y esa persona
  just text, jbytes int not null default 0, creado timestamptz not null default now(),
  foreign key(ev,per) references public.pl360_personas(ev,per) on delete cascade);
create index on public.pl360_pagos(ev,per);
create table public.pl360_basura(path text primary key, creado timestamptz not null default now()); -- justificantes por borrar
create table public.pl360_sal(dia date primary key, sal text not null default gen_random_uuid()::text);
create table public.pl360_limites(dia date not null, h text not null, n bigint not null default 0, primary key(dia,h));
create table public.pl360_cfg(k text primary key, v text not null);
insert into public.pl360_cfg values('tarea',replace(gen_random_uuid()::text||gen_random_uuid()::text,'-',''));

alter table public.pl360_eventos enable row level security;
alter table public.pl360_personas enable row level security;
alter table public.pl360_pagos enable row level security;
alter table public.pl360_basura enable row level security;
alter table public.pl360_sal enable row level security;
alter table public.pl360_limites enable row level security;
alter table public.pl360_cfg enable row level security;
revoke all on public.pl360_eventos,public.pl360_personas,public.pl360_pagos,public.pl360_basura,public.pl360_sal,public.pl360_limites,public.pl360_cfg from anon,authenticated;

create function public.pl360_h(t text) returns text language sql immutable set search_path='' as
$$select encode(sha256(convert_to(coalesce(t,''),'UTF8')),'hex')$$;

-- al borrar un pago o cambiar su justificante, el archivo pasa a la cola de borrado
create function public.pl360_al_borrar() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.just is not null and (tg_op='DELETE' or new.just is distinct from old.just) then
  insert into public.pl360_basura(path) values(old.just) on conflict do nothing; end if;
 return null; end$$;
create trigger pl360_pagos_basura after delete or update of just on public.pl360_pagos for each row execute function public.pl360_al_borrar();

-- límite diario por conexión: huella con sal que cambia cada día, nunca la IP
create function public.pl360_cupo(p_tipo text,p_suma bigint,p_max bigint,p_ip text default null) returns void language plpgsql security definer set search_path='' as $$
declare j json; ip text:=p_ip; x bigint; begin
 if ip is null then
  begin j:=nullif(current_setting('request.headers',true),'')::json; exception when others then j:=null; end;
  ip:=coalesce(j->>'cf-connecting-ip',trim(split_part(j->>'x-forwarded-for',',',1)),'?'); end if;
 insert into public.pl360_sal(dia) values(current_date) on conflict do nothing;
 insert into public.pl360_limites as l(dia,h,n) select current_date,public.pl360_h(sal||p_tipo||ip),p_suma from public.pl360_sal where dia=current_date
  on conflict(dia,h) do update set n=l.n+excluded.n returning n into x;
 if x>p_max then raise exception 'Has llegado al límite de hoy desde esta conexión. Prueba mañana.'; end if; end$$;

create function public.pl360_ent(v jsonb,p_max int) returns int language plpgsql immutable set search_path='' as $$
begin
 if jsonb_typeof(v) is distinct from 'number' or v::text!~'^\d{1,9}$' or v::text::int>p_max then raise exception 'Hay un importe que no es válido.'; end if;
 return v::text::int; end$$;
create function public.pl360_txt(v jsonb,p_max int,p_vacio boolean) returns text language plpgsql immutable set search_path='' as $$
declare t text; begin
 if v is null or v='null'::jsonb then t:=''; elsif jsonb_typeof(v)<>'string' then raise exception 'Datos no válidos.'; else t:=trim(v#>>'{}'); end if;
 if length(t)>p_max then raise exception 'Hay un texto demasiado largo.'; end if;
 if t='' and not p_vacio then raise exception 'Falta un nombre.'; end if;
 return t; end$$;
create function public.pl360_dia(v jsonb) returns text language plpgsql immutable set search_path='' as $$
declare t text:=v#>>'{}'; begin
 if t is null or t!~'^20\d\d-\d\d-\d\d$' then raise exception 'Hay una fecha que no es válida.'; end if;
 begin perform make_date(substr(t,1,4)::int,substr(t,6,2)::int,substr(t,9,2)::int); exception when others then raise exception 'Hay una fecha que no es válida.'; end;
 return t; end$$;

-- rehace el documento con solo lo permitido: lo que no se conoce, no se guarda
create function public.pl360_limpia(d jsonb) returns jsonb language plpgsql immutable set search_path='' as $$
declare x jsonb; k text; v jsonb; con jsonb:='[]'; tip jsonb:='[]'; pla jsonb:='[]'; per jsonb:='[]'; m jsonb; ids text[]:='{}'; tids text[]:='{}'; pids text[]:='{}'; s numeric:=0; p numeric; begin
 if jsonb_typeof(d) is distinct from 'object' or octet_length(d::text)>100000 then raise exception 'El evento es demasiado grande.'; end if;
 if jsonb_typeof(d->'con') is distinct from 'array' or jsonb_typeof(d->'tip') is distinct from 'array' or jsonb_typeof(d->'pla') is distinct from 'array' or jsonb_typeof(d->'per') is distinct from 'array' then raise exception 'Datos no válidos.'; end if;
 if jsonb_array_length(d->'con') not between 1 and 12 then raise exception 'Pon entre 1 y 12 conceptos.'; end if;
 if jsonb_array_length(d->'tip')>8 then raise exception 'Como máximo, 8 tipos de persona.'; end if;
 if jsonb_array_length(d->'pla') not between 1 and 8 then raise exception 'Pon entre 1 y 8 plazos.'; end if;
 if jsonb_array_length(d->'per')>150 then raise exception 'Caben 150 personas por evento.'; end if;
 for x in select value from jsonb_array_elements(d->'con') loop
  k:=x->>'i'; if k is null or k!~'^[a-z0-9]{1,12}$' or k=any(ids) then raise exception 'Datos no válidos.'; end if; ids:=ids||k;
  con:=con||jsonb_build_object('i',k,'n',public.pl360_txt(x->'n',40,false),'c',public.pl360_ent(x->'c',1000000)); end loop;
 for x in select value from jsonb_array_elements(d->'tip') loop
  k:=x->>'i'; if k is null or k!~'^[a-z0-9]{1,12}$' or k=any(tids) then raise exception 'Datos no válidos.'; end if; tids:=tids||k; m:='{}';
  if jsonb_typeof(x->'m') is distinct from 'object' then raise exception 'Datos no válidos.'; end if;
  for k,v in select key,value from jsonb_each(x->'m') loop if k=any(ids) then m:=m||jsonb_build_object(k,public.pl360_ent(v,1000000)); end if; end loop;
  tip:=tip||jsonb_build_object('i',x->>'i','n',public.pl360_txt(x->'n',30,false),'m',m); end loop;
 for x in select value from jsonb_array_elements(d->'pla') loop
  if jsonb_typeof(x->'p') is distinct from 'number' then raise exception 'Los plazos tienen que sumar 100 %%.'; end if;
  p:=round((x->>'p')::numeric,2); if p<=0 or p>100 then raise exception 'Los plazos tienen que sumar 100 %%.'; end if; s:=s+p;
  pla:=pla||(jsonb_build_object('f',public.pl360_dia(x->'f'),'p',p)||case when coalesce(x->'c','null')<>'null' then jsonb_build_object('c',public.pl360_ent(x->'c',12000000)) else '{}' end); end loop;
 if s<>100 then raise exception 'Los plazos tienen que sumar 100 %%.'; end if;
 for x in select value from jsonb_array_elements(d->'per') loop
  k:=x->>'i'; if k is null or k!~'^[a-z0-9]{1,12}$' or k=any(pids) then raise exception 'Datos no válidos.'; end if; pids:=pids||k;
  per:=per||jsonb_build_object('i',k,'n',public.pl360_txt(x->'n',40,false),
   't',case when x->>'t'=any(tids) then x->>'t' end,
   'c',case when coalesce(x->'c','null')<>'null' then public.pl360_ent(x->'c',10000000) end,
   'm',public.pl360_txt(x->'m',200,true),'v',coalesce(x->'v'='true'::jsonb,false),'k',coalesce(public.pl360_ent(coalesce(x->'k','0'),9999),0)); end loop;
 return jsonb_build_object('n',public.pl360_txt(d->'n',60,false),'f',public.pl360_dia(d->'f'),'o',public.pl360_txt(d->'o',30,false),'d',public.pl360_txt(d->'d',500,true),'b',public.pl360_txt(d->'b',400,true),'con',con,'tip',tip,'pla',pla,'per',per); end$$;

create function public.pl360_ev(p_key text) returns public.pl360_eventos language plpgsql stable security definer set search_path='' as $$
declare e public.pl360_eventos; begin
 select * into e from public.pl360_eventos where key_hash=public.pl360_h(p_key);
 if e.id is null then raise exception 'NO_EXISTE'; end if;
 return e; end$$;

-- crea o guarda el evento. p_acc: huella del enlace de cada persona {persona: huella}
create function public.pl360_guardar(p_key text,p_rev int,p_doc jsonb,p_acc jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos; d jsonb; r int; b timestamptz; begin
 if p_key is null or p_key!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 d:=public.pl360_limpia(p_doc);
 if (d->>'f')::date>current_date+1100 then raise exception 'La fecha del evento está demasiado lejos.'; end if;
 if jsonb_typeof(p_acc) is distinct from 'object' or exists(select 1 from jsonb_each_text(p_acc) where value is null or value!~'^[0-9a-f]{64}$')
  or exists(select 1 from jsonb_array_elements(d->'per') x where not p_acc?(x->>'i')) then raise exception 'Datos no válidos.'; end if;
 b:=greatest((d->>'f')::date,current_date)+interval '150 days';
 select * into e from public.pl360_eventos where key_hash=public.pl360_h(p_key) for update;
 if e.id is null then
  if p_rev is distinct from 0 then return jsonb_build_object('falta',true); end if;
  perform public.pl360_cupo('evento',1,10);
  if (select count(*) from public.pl360_eventos where creado>now()-interval '1 day')>=1000 then raise exception 'Hoy se han creado demasiados eventos. Prueba mañana.'; end if;
  insert into public.pl360_eventos(key_hash,doc,fecha,borra_at) values(public.pl360_h(p_key),d,(d->>'f')::date,b) returning * into e; r:=1;
 else
  if e.rev is distinct from p_rev then return jsonb_build_object('conflicto',true); end if;
  if e.cerrado_at is not null then raise exception 'El evento está archivado. Reábrelo para cambiarlo.'; end if;
  update public.pl360_eventos set doc=d,fecha=(d->>'f')::date,rev=rev+1,cambiado=now(),borra_at=b where id=e.id returning rev into r;
 end if;
 delete from public.pl360_personas z where z.ev=e.id and not exists(select 1 from jsonb_array_elements(d->'per') x where x->>'i'=z.per);
 begin
  insert into public.pl360_personas(ev,per,hash) select e.id,x->>'i',p_acc->>(x->>'i') from jsonb_array_elements(d->'per') x
   on conflict(ev,per) do update set hash=excluded.hash;
 exception when unique_violation then raise exception 'Datos no válidos.'; end;
 return jsonb_build_object('rev',r); end$$;

create function public.pl360_abrir(p_key text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 return jsonb_build_object('doc',e.doc,'rev',e.rev,'cerrado',e.cerrado_at is not null,'borra',case when e.cerrado_at is not null then e.borra_at::date end,
  'resp',(select coalesce(jsonb_object_agg(per,resp),'{}') from public.pl360_personas where ev=e.id and resp is not null),
  'pagos',(select coalesce(jsonb_agg(jsonb_build_object('i',id,'q',per,'c',c,'f',f,'w',forma,'e',estado,'m',motivo,'n',nota,'o',por='o','j',case when just is null then '' else substring(just from '\.([a-z]+)$') end) order by f desc,creado desc),'[]') from public.pl360_pagos where ev=e.id)); end$$;

create function public.pl360_pago_ok(p jsonb) returns void language plpgsql stable set search_path='' as $$
begin
 if coalesce(p->>'i','')!~'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Datos no válidos.'; end if;
 if public.pl360_ent(p->'c',10000000)<1 then raise exception 'Escribe un importe mayor que cero.'; end if;
 if public.pl360_dia(p->'f')::date>current_date+1 then raise exception 'La fecha del pago no puede ser futura.'; end if;
 perform public.pl360_txt(p->'n',200,true);
 if p->>'w' is null or p->>'w' not in('bizum','transferencia','efectivo','otra') then raise exception 'Elige cómo se ha pagado.'; end if; end$$;

-- pago que apunta quien organiza: confirmado directamente
create function public.pl360_apuntar(p_key text,p_pago jsonb) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 perform public.pl360_pago_ok(p_pago);
 if not exists(select 1 from public.pl360_personas where ev=e.id and per=p_pago->>'q') then raise exception 'Esa persona ya no está en el evento.'; end if;
 if (select count(*) from public.pl360_pagos where ev=e.id)>=2000 then raise exception 'Este evento ya tiene demasiados pagos.'; end if;
 insert into public.pl360_pagos(id,ev,per,c,f,forma,estado,por,nota) values((p_pago->>'i')::uuid,e.id,p_pago->>'q',(p_pago->>'c')::int,(p_pago->>'f')::date,p_pago->>'w','c','o',public.pl360_txt(p_pago->'n',200,true)) on conflict(id) do nothing; end$$;

create function public.pl360_resolver(p_key text,p_id uuid,p_estado text,p_motivo text) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 if p_estado is null or p_estado not in('p','c','r') then raise exception 'Datos no válidos.'; end if;
 if p_estado='r' and coalesce(trim(p_motivo),'')='' then raise exception 'Escribe por qué lo rechazas.'; end if;
 update public.pl360_pagos set estado=p_estado,motivo=case when p_estado='r' then left(trim(p_motivo),200) else '' end where id=p_id and ev=e.id and por='p';
 if not found then raise exception 'Ese pago ya no existe: puede que lo haya quitado quien lo apuntó.'; end if; end$$;

create function public.pl360_quitar(p_key text,p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 delete from public.pl360_pagos where id=p_id and ev=e.id and por='o'; end$$;

create function public.pl360_cerrar(p_key text,p_cerrar boolean) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 if p_cerrar and e.cerrado_at is null then update public.pl360_eventos set cerrado_at=now(),borra_at=now()+interval '90 days' where id=e.id;
 elsif not p_cerrar and e.cerrado_at is not null then update public.pl360_eventos set cerrado_at=null,cambiado=now(),borra_at=greatest(fecha,current_date)+interval '150 days' where id=e.id; end if; end$$;

create function public.pl360_borrar(p_key text) returns void language plpgsql security definer set search_path='' as $$
begin delete from public.pl360_eventos where key_hash=public.pl360_h(p_key); end$$;

-- participante: solo sus datos
create function public.pl360_mi(p_token text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare z public.pl360_personas; e public.pl360_eventos; x jsonb; begin
 select * into z from public.pl360_personas where hash=public.pl360_h(p_token);
 if z.ev is null then raise exception 'NO_EXISTE'; end if;
 select * into e from public.pl360_eventos where id=z.ev;
 select value into x from jsonb_array_elements(e.doc->'per') where value->>'i'=z.per;
 return jsonb_build_object('n',e.doc->'n','f',e.doc->'f','o',e.doc->'o','d',coalesce(e.doc->>'d',''),'b',coalesce(e.doc->>'b',''),'con',e.doc->'con','pla',e.doc->'pla','cerrado',e.cerrado_at is not null,'resp',z.resp,
  'tip',(select coalesce(jsonb_agg(value),'[]') from jsonb_array_elements(e.doc->'tip') where value->>'i'=x->>'t'),
  'yo',jsonb_build_object('i',z.per,'n',x->'n','t',x->'t','c',x->'c','m',case when x->'v'='true'::jsonb then x->>'m' else '' end),
  'pagos',(select coalesce(jsonb_agg(jsonb_build_object('i',id,'q',per,'c',c,'f',f,'w',forma,'e',estado,'m',motivo,'n',nota,'o',por='o','j',case when just is null then '' else substring(just from '\.([a-z]+)$') end) order by f desc,creado desc),'[]') from public.pl360_pagos where ev=z.ev and per=z.per)); end$$;

create function public.pl360_mi_pago(p_token text,p_pago jsonb) returns void language plpgsql security definer set search_path='' as $$
declare z public.pl360_personas; begin
 select * into z from public.pl360_personas where hash=public.pl360_h(p_token) for update;
 if z.ev is null then raise exception 'NO_EXISTE'; end if;
 if exists(select 1 from public.pl360_eventos where id=z.ev and cerrado_at is not null) then raise exception 'Este evento está cerrado. Habla con quien lo organiza.'; end if;
 perform public.pl360_pago_ok(p_pago);
 if exists(select 1 from public.pl360_pagos where id=(p_pago->>'i')::uuid and ev=z.ev and per=z.per) then return; end if;
 if (select count(*) from public.pl360_pagos where ev=z.ev and per=z.per and estado='p')>=5 then raise exception 'Ya tienes 5 pagos por confirmar. Espera a que los revisen.'; end if;
 if (select count(*) from public.pl360_pagos where ev=z.ev and per=z.per)>=40 then raise exception 'Has apuntado demasiados pagos en este evento.'; end if;
 perform public.pl360_cupo('pago',1,60);
 insert into public.pl360_pagos(id,ev,per,c,f,forma,estado,por,nota) values((p_pago->>'i')::uuid,z.ev,z.per,(p_pago->>'c')::int,(p_pago->>'f')::date,p_pago->>'w','p','p',public.pl360_txt(p_pago->'n',200,true)) on conflict(id) do nothing;
 if not found then raise exception 'Datos no válidos.'; end if;
 update public.pl360_personas set resp=null where ev=z.ev and per=z.per and resp->>'e'='p';
 perform public.pl360_avisa(z.ev,z.per,'ha apuntado un pago de '||public.pl360_eur((p_pago->>'c')::int)||'. Revísalo.'); end$$;

create function public.pl360_mi_quitar(p_token text,p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 delete from public.pl360_pagos p using public.pl360_personas z where z.hash=public.pl360_h(p_token) and p.ev=z.ev and p.per=z.per and p.id=p_id and p.por='p' and p.estado in('p','r');
 if not found then raise exception 'Ese pago ya no se puede quitar.'; end if; end$$;

-- internas: solo las llama la función de justificantes (service_role)
create function public.pl360_int_subir(p_token text,p_pago uuid,p_bytes int,p_ext text,p_ip text) returns text language plpgsql security definer set search_path='' as $$
declare z public.pl360_personas; t text; begin
 select * into z from public.pl360_personas where hash=public.pl360_h(p_token);
 if z.ev is null then raise exception 'NO_EXISTE'; end if;
 if p_bytes is null or p_bytes not between 1 and 5242880 or p_ext is null or p_ext not in('jpg','png','webp','pdf') then raise exception 'El justificante tiene que ser una foto o un PDF de hasta 5 MB.'; end if;
 perform 1 from public.pl360_pagos where id=p_pago and ev=z.ev and per=z.per and por='p' and estado='p' for update;
 if not found then raise exception 'Ese pago ya no admite justificante.'; end if;
 perform public.pl360_cupo('subidas',1,60,coalesce(p_ip,'?')); perform public.pl360_cupo('bytes',p_bytes,31457280,coalesce(p_ip,'?'));
 perform public.pl360_cupo('enlace',1,15,z.hash);
 if (select coalesce(sum(jbytes),0) from public.pl360_pagos where ev=z.ev)+p_bytes>62914560 then raise exception 'Este evento ya no tiene espacio para más justificantes.'; end if;
 if (select coalesce(sum(jbytes),0) from public.pl360_pagos)+p_bytes>734003200 then raise exception 'Ahora mismo no se pueden guardar justificantes. El pago sí queda apuntado.'; end if;
 t:=z.ev||'/'||gen_random_uuid()||'.'||p_ext;
 update public.pl360_pagos set just=t,jbytes=p_bytes where id=p_pago;
 return t; end$$;
create function public.pl360_int_fallo(p_path text) returns void language sql security definer set search_path='' as
$$update public.pl360_pagos set just=null,jbytes=0 where just=p_path$$;
create function public.pl360_int_ver(p_clave text,p_pago uuid) returns text language sql stable security definer set search_path='' as
$$select p.just from public.pl360_pagos p where p.id=p_pago and p.just is not null and (
  exists(select 1 from public.pl360_eventos e where e.id=p.ev and e.key_hash=public.pl360_h(p_clave)) or
  exists(select 1 from public.pl360_personas z where z.ev=p.ev and z.per=p.per and z.hash=public.pl360_h(p_clave)))$$;
create function public.pl360_int_cola(p_tarea text) returns text[] language sql stable security definer set search_path='' as
$$select array(select path from public.pl360_basura where exists(select 1 from public.pl360_cfg where k='tarea' and v=p_tarea) order by creado limit 200)$$;
create function public.pl360_int_hecho(p_paths text[]) returns void language sql security definer set search_path='' as
$$delete from public.pl360_basura where path=any(p_paths)$$;

-- cada día: archiva lo acabado hace 60 días, borra lo caducado y limpia los límites
create function public.pl360_diario() returns void language plpgsql security definer set search_path='' as $$
begin
 update public.pl360_eventos set cerrado_at=now(),borra_at=now()+interval '90 days' where cerrado_at is null and fecha<current_date-60 and cambiado<now()-interval '60 days';
 delete from public.pl360_eventos where borra_at<now();
 delete from public.pl360_limites where dia<current_date; delete from public.pl360_sal where dia<current_date; end$$;

revoke execute on function public.pl360_h(text),public.pl360_al_borrar(),public.pl360_cupo(text,bigint,bigint,text),public.pl360_ent(jsonb,int),public.pl360_txt(jsonb,int,boolean),public.pl360_dia(jsonb),public.pl360_limpia(jsonb),public.pl360_ev(text),public.pl360_pago_ok(jsonb),public.pl360_diario(),
 public.pl360_int_subir(text,uuid,int,text,text),public.pl360_int_fallo(text),public.pl360_int_ver(text,uuid),public.pl360_int_cola(text),public.pl360_int_hecho(text[]) from public,anon,authenticated;
grant execute on function public.pl360_int_subir(text,uuid,int,text,text),public.pl360_int_fallo(text),public.pl360_int_ver(text,uuid),public.pl360_int_cola(text),public.pl360_int_hecho(text[]) to service_role;
revoke execute on function public.pl360_guardar(text,int,jsonb,jsonb),public.pl360_abrir(text),public.pl360_apuntar(text,jsonb),public.pl360_resolver(text,uuid,text,text),public.pl360_quitar(text,uuid),public.pl360_cerrar(text,boolean),public.pl360_borrar(text),public.pl360_mi(text),public.pl360_mi_pago(text,jsonb),public.pl360_mi_quitar(text,uuid) from public,authenticated;
grant execute on function public.pl360_guardar(text,int,jsonb,jsonb),public.pl360_abrir(text),public.pl360_apuntar(text,jsonb),public.pl360_resolver(text,uuid,text,text),public.pl360_quitar(text,uuid),public.pl360_cerrar(text,boolean),public.pl360_borrar(text),public.pl360_mi(text),public.pl360_mi_pago(text,jsonb),public.pl360_mi_quitar(text,uuid) to anon;

-- ===== v5 · Contestaciones de los participantes y avisos al móvil de quien organiza =====
create table public.pl360_subs(
  ev uuid not null references public.pl360_eventos(id) on delete cascade,
  endpoint text not null, p256dh text not null, auth text not null, primary key(ev,endpoint));
create table public.pl360_cola(
  id bigint generated always as identity primary key,
  ev uuid not null references public.pl360_eventos(id) on delete cascade, titulo text not null, cuerpo text not null, creado timestamptz not null default now());
create index on public.pl360_cola(ev);
alter table public.pl360_subs enable row level security;
alter table public.pl360_cola enable row level security;
revoke all on public.pl360_subs,public.pl360_cola from anon,authenticated;

create function public.pl360_eur(c int) returns text language sql immutable set search_path='' as
$$select (c/100)||case when c%100>0 then ','||lpad((c%100)::text,2,'0') else '' end||' €'$$;

create function public.pl360_avisa(p_ev uuid,p_per text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos; begin
 if not exists(select 1 from public.pl360_subs where ev=p_ev) then return; end if;
 select * into e from public.pl360_eventos where id=p_ev;
 insert into public.pl360_cola(ev,titulo,cuerpo) values(p_ev,e.doc->>'n',coalesce((select value->>'n' from jsonb_array_elements(e.doc->'per') where value->>'i'=p_per),'Alguien')||' '||p_texto);
 perform net.http_post(url:='https://tvfcohlmputcscmqyllw.supabase.co/functions/v1/pl360-aviso',body:=jsonb_build_object('clave',(select v from public.pl360_cfg where k='tarea')));
end$$;

-- el participante contesta: ya pagué (ya) o no voy a pagar (no), siempre con comentario. Sin tipo, la retira
create function public.pl360_mi_responder(p_token text,p_tipo text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
declare z public.pl360_personas; t text; begin
 select * into z from public.pl360_personas where hash=public.pl360_h(p_token) for update;
 if z.ev is null then raise exception 'NO_EXISTE'; end if;
 if p_tipo is null then update public.pl360_personas set resp=null where ev=z.ev and per=z.per; return; end if;
 if exists(select 1 from public.pl360_eventos where id=z.ev and cerrado_at is not null) then raise exception 'Este evento está cerrado. Habla con quien lo organiza.'; end if;
 if p_tipo not in('ya','no') then raise exception 'Datos no válidos.'; end if;
 t:=trim(coalesce(p_texto,'')); if t='' then raise exception 'Escribe un comentario para explicarlo.'; end if;
 if length(t)>300 then raise exception 'El comentario es demasiado largo.'; end if;
 perform public.pl360_cupo('pago',1,60); perform public.pl360_cupo('resp',1,10,z.hash);
 update public.pl360_personas set resp=jsonb_build_object('t',p_tipo,'m',t,'f',(now() at time zone 'Europe/Madrid')::date,'e','p','a','') where ev=z.ev and per=z.per;
 perform public.pl360_avisa(z.ev,z.per,case p_tipo when 'ya' then 'dice que ya ha pagado: ' else 'dice que no va a pagar: ' end||left(t,120)); end$$;

create function public.pl360_responder(p_key text,p_per text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); begin
 update public.pl360_personas set resp=resp||jsonb_build_object('e','c','a',left(trim(coalesce(p_texto,'')),300)) where ev=e.id and per=p_per and resp is not null; end$$;

-- alta y baja de avisos: solo servicios oficiales, para que nadie use el servidor contra otras webs
create function public.pl360_avisos(p_key text,p_sub jsonb,p_si boolean) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos:=public.pl360_ev(p_key); ep text:=p_sub->>'endpoint'; h text; begin
 if not coalesce(p_si,false) then delete from public.pl360_subs where ev=e.id and endpoint=ep; return; end if;
 h:=lower(substring(ep from '^https://([A-Za-z0-9.-]+)/'));
 if h is null or length(ep)>1000 or not(h in('fcm.googleapis.com','updates.push.services.mozilla.com','web.push.apple.com') or h like '%.push.services.mozilla.com' or h like '%.push.apple.com' or h like '%.notify.windows.com')
  or coalesce(p_sub->'keys'->>'p256dh','')!~'^[A-Za-z0-9_-]{80,100}$' or coalesce(p_sub->'keys'->>'auth','')!~'^[A-Za-z0-9_-]{16,30}$' then raise exception 'Este navegador no admite avisos.'; end if;
 insert into public.pl360_subs values(e.id,ep,p_sub->'keys'->>'p256dh',p_sub->'keys'->>'auth') on conflict(ev,endpoint) do update set p256dh=excluded.p256dh,auth=excluded.auth;
 if (select count(*) from public.pl360_subs where ev=e.id)>5 then raise exception 'Este evento ya avisa a 5 dispositivos.'; end if; end$$;
create function public.pl360_vapid() returns text language sql stable security definer set search_path='' as
$$select v::jsonb->>'pub' from public.pl360_cfg where k='vapid'$$;

create function public.pl360_tarea_ok(p_tarea text) returns void language plpgsql stable security definer set search_path='' as $$
begin if not exists(select 1 from public.pl360_cfg where k='tarea' and v=p_tarea) then raise exception 'no autorizado'; end if; end$$;
create function public.pl360_int_vapid(p_tarea text,p_v jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
begin perform public.pl360_tarea_ok(p_tarea);
 if p_v is not null then insert into public.pl360_cfg values('vapid',p_v::text) on conflict(k) do nothing; end if;
 return (select v::jsonb from public.pl360_cfg where k='vapid'); end$$;
create function public.pl360_int_avisos(p_tarea text) returns jsonb language plpgsql security definer set search_path='' as $$
declare r jsonb; begin perform public.pl360_tarea_ok(p_tarea);
 with q as(delete from public.pl360_cola where id>0 returning *)
 select coalesce(jsonb_agg(jsonb_build_object('endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth,'title',q.titulo,'body',q.cuerpo)),'[]') into r from q join public.pl360_subs s on s.ev=q.ev where q.creado>now()-interval '1 day';
 return r; end$$;
create function public.pl360_int_caducadas(p_tarea text,p_eps text[]) returns void language plpgsql security definer set search_path='' as $$
begin perform public.pl360_tarea_ok(p_tarea); delete from public.pl360_subs where endpoint=any(p_eps); end$$;

revoke execute on function public.pl360_eur(int),public.pl360_avisa(uuid,text,text),public.pl360_tarea_ok(text),public.pl360_int_vapid(text,jsonb),public.pl360_int_avisos(text),public.pl360_int_caducadas(text,text[]) from public,anon,authenticated;
grant execute on function public.pl360_int_vapid(text,jsonb),public.pl360_int_avisos(text),public.pl360_int_caducadas(text,text[]) to service_role;
revoke execute on function public.pl360_mi_responder(text,text,text),public.pl360_responder(text,text,text),public.pl360_avisos(text,jsonb,boolean),public.pl360_vapid() from public,authenticated;
grant execute on function public.pl360_mi_responder(text,text,text),public.pl360_responder(text,text,text),public.pl360_avisos(text,jsonb,boolean),public.pl360_vapid() to anon;
