-- ===== v8 · Gestión compartida del evento. Se ejecuta después de pl360.sql =====
-- Niveles: 0 solo ver, 1 ayudante, 2 gestor, 3 quien organiza.
create table public.pl360_gestores(
  id uuid primary key default gen_random_uuid(),
  ev uuid not null references public.pl360_eventos(id) on delete cascade,
  nombre text not null, rol int not null check(rol in(0,1,2)),
  inv_hash text not null unique, inv_cad timestamptz not null default now()+interval '7 days',
  key_hash text unique, creado timestamptz not null default now());
create index on public.pl360_gestores(ev);
create table public.pl360_hist(
  id bigint generated always as identity primary key,
  ev uuid not null references public.pl360_eventos(id) on delete cascade,
  quien text not null, texto text not null, creado timestamptz not null default now());
create index on public.pl360_hist(ev,id);
alter table public.pl360_gestores enable row level security;
alter table public.pl360_hist enable row level security;
revoke all on public.pl360_gestores,public.pl360_hist from anon,authenticated;
-- boveda: móviles cifrados en el dispositivo. La llave va en el enlace de invitación, detrás de #, y nunca llega aquí
alter table public.pl360_eventos add column boveda text not null default '', add column bv int not null default 0;
alter table public.pl360_pagos add column quien text not null default '';
alter table public.pl360_subs add column gestor uuid references public.pl360_gestores(id) on delete cascade;
create index on public.pl360_subs(gestor);

create function public.pl360_acceso(p_key text,p_min int,out ev uuid,out nivel int,out nombre text,out gid uuid) language plpgsql stable security definer set search_path='' as $$
declare h text:=public.pl360_h(p_key); begin
 select e.id,3,e.doc->>'o' into ev,nivel,nombre from public.pl360_eventos e where e.key_hash=h;
 if ev is null then select g.ev,g.rol,g.nombre,g.id into ev,nivel,nombre,gid from public.pl360_gestores g where g.key_hash=h; end if;
 if ev is null then raise exception 'NO_EXISTE'; end if;
 if nivel<p_min then raise exception 'No tienes permiso para hacer esto. Habla con quien organiza.'; end if; end$$;

create function public.pl360_anota(p_ev uuid,p_quien text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
begin insert into public.pl360_hist(ev,quien,texto) values(p_ev,p_quien,left(p_texto,300));
 delete from public.pl360_hist where ev=p_ev and id<=(select id from public.pl360_hist where ev=p_ev order by id desc offset 300 limit 1); end$$;
create function public.pl360_de(p_ev uuid,p_per text) returns text language sql stable security definer set search_path='' as
$$select coalesce((select x->>'n' from public.pl360_eventos e,jsonb_array_elements(e.doc->'per') x where e.id=p_ev and x->>'i'=p_per),'alguien')$$;

-- huella del estado: cambia cuando alguien toca algo, para que los demás lo recojan
create function public.pl360_huella(p_ev uuid) returns text language sql stable security definer set search_path='' as
$$select md5(concat_ws('|',e.rev,e.bv,e.cerrado_at,
  (select count(*)||':'||coalesce(sum(hashtext(id::text||estado||motivo||nota||coalesce(just,''))::bigint),0) from public.pl360_pagos where ev=p_ev),
  (select coalesce(sum(hashtext(per||resp::text)::bigint),0) from public.pl360_personas where ev=p_ev and resp is not null),
  (select coalesce(sum(hashtext(id::text||nombre||rol||(key_hash is null))::bigint),0) from public.pl360_gestores where ev=p_ev))) from public.pl360_eventos e where e.id=p_ev$$;
create function public.pl360_pulso(p_key text) returns text language sql stable security definer set search_path='' as
$$select public.pl360_huella((public.pl360_acceso(p_key,0)).ev)$$;

create or replace function public.pl360_guardar(p_key text,p_rev int,p_doc jsonb,p_acc jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos; a record; d jsonb; r int; b timestamptz; h text; t text; n int; begin
 if p_key is null or p_key!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 d:=public.pl360_limpia(p_doc); h:=public.pl360_h(p_key);
 if (d->>'f')::date>current_date+1100 then raise exception 'La fecha del evento está demasiado lejos.'; end if;
 if jsonb_typeof(p_acc) is distinct from 'object' or exists(select 1 from jsonb_each_text(p_acc) where value is null or value!~'^[0-9a-f]{64}$') then raise exception 'Datos no válidos.'; end if;
 b:=greatest((d->>'f')::date,current_date)+interval '150 days';
 if exists(select 1 from public.pl360_eventos where key_hash=h) or exists(select 1 from public.pl360_gestores where key_hash=h) then
  select * into a from public.pl360_acceso(p_key,2);
  select * into e from public.pl360_eventos where id=a.ev for update; end if;
 if e.id is null then
  if p_rev is distinct from 0 then return jsonb_build_object('falta',true); end if;
  perform public.pl360_cupo('evento',1,10);
  if (select count(*) from public.pl360_eventos where creado>now()-interval '1 day')>=1000 then raise exception 'Hoy se han creado demasiados eventos. Prueba mañana.'; end if;
  insert into public.pl360_eventos(key_hash,doc,fecha,borra_at) values(h,d,(d->>'f')::date,b) returning * into e; r:=1;
  perform public.pl360_anota(e.id,d->>'o','creó el evento');
 else
  if e.rev is distinct from p_rev then return jsonb_build_object('conflicto',true); end if;
  if e.cerrado_at is not null then raise exception 'El evento está archivado. Reábrelo para cambiarlo.'; end if;
  update public.pl360_eventos set doc=d,fecha=(d->>'f')::date,rev=rev+1,cambiado=now(),borra_at=b where id=e.id returning rev into r;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(d->'per') x where not exists(select 1 from jsonb_array_elements(e.doc->'per') y where y->>'i'=x->>'i');
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'añadió a '||case when n>4 then n||' personas' else t end); end if;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(e.doc->'per') x where not exists(select 1 from jsonb_array_elements(d->'per') y where y->>'i'=x->>'i');
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'quitó a '||case when n>4 then n||' personas' else t end); end if;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(d->'per') x join jsonb_array_elements(e.doc->'per') y on y->>'i'=x->>'i' where x<>y;
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'cambió la ficha de '||case when n>4 then n||' personas' else t end); end if;
  if (d->'con',d->'tip',d->'pla') is distinct from (e.doc->'con',e.doc->'tip',e.doc->'pla') then perform public.pl360_anota(e.id,a.nombre,'cambió los importes o los plazos'); end if;
  if coalesce(d->>'b','') is distinct from coalesce(e.doc->>'b','') then perform public.pl360_anota(e.id,a.nombre,'cambió los datos para el ingreso'); end if;
  if (d->>'n',d->>'f',d->>'o',coalesce(d->>'d','')) is distinct from (e.doc->>'n',e.doc->>'f',e.doc->>'o',coalesce(e.doc->>'d','')) then perform public.pl360_anota(e.id,a.nombre,'cambió los datos del evento'); end if;
 end if;
 delete from public.pl360_personas z where z.ev=e.id and not exists(select 1 from jsonb_array_elements(d->'per') x where x->>'i'=z.per);
 begin
  insert into public.pl360_personas(ev,per,hash) select e.id,x->>'i',p_acc->>(x->>'i') from jsonb_array_elements(d->'per') x where p_acc?(x->>'i')
   on conflict(ev,per) do update set hash=excluded.hash;
 exception when unique_violation then raise exception 'Datos no válidos.'; end;
 if exists(select 1 from jsonb_array_elements(d->'per') x where not exists(select 1 from public.pl360_personas z where z.ev=e.id and z.per=x->>'i')) then raise exception 'Datos no válidos.'; end if;
 return jsonb_build_object('rev',r); end$$;

create or replace function public.pl360_abrir(p_key text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a record; e public.pl360_eventos; begin
 select * into a from public.pl360_acceso(p_key,0); select * into e from public.pl360_eventos where id=a.ev;
 return jsonb_build_object('doc',e.doc,'rev',e.rev,'cerrado',e.cerrado_at is not null,'borra',case when e.cerrado_at is not null then e.borra_at::date end,
  'rol',a.nivel,'yo',a.nombre,'bv',e.bv,'pu',public.pl360_huella(e.id),
  'gest',(select coalesce(jsonb_agg(jsonb_build_object('i',case when a.nivel=3 then id end,'n',nombre,'r',rol,'yo',id is not distinct from a.gid,'e',case when key_hash is not null then 'ok' when inv_cad>now() then 'inv' else 'cad' end,'c',inv_cad::date) order by creado),'[]') from public.pl360_gestores where ev=e.id),
  'resp',(select coalesce(jsonb_object_agg(per,resp),'{}') from public.pl360_personas where ev=e.id and resp is not null),
  'pagos',(select coalesce(jsonb_agg(jsonb_build_object('i',id,'q',per,'c',c,'f',f,'w',forma,'e',estado,'m',motivo,'n',nota,'o',por='o','u',quien,'j',case when just is null then '' else substring(just from '\.([a-z]+)$') end) order by f desc,creado desc),'[]') from public.pl360_pagos where ev=e.id)); end$$;

create or replace function public.pl360_apuntar(p_key text,p_pago jsonb) returns void language plpgsql security definer set search_path='' as $$
declare a record; begin
 select * into a from public.pl360_acceso(p_key,1); perform public.pl360_pago_ok(p_pago);
 if not exists(select 1 from public.pl360_personas where ev=a.ev and per=p_pago->>'q') then raise exception 'Esa persona ya no está en el evento.'; end if;
 if (select count(*) from public.pl360_pagos where ev=a.ev)>=2000 then raise exception 'Este evento ya tiene demasiados pagos.'; end if;
 insert into public.pl360_pagos(id,ev,per,c,f,forma,estado,por,nota,quien) values((p_pago->>'i')::uuid,a.ev,p_pago->>'q',(p_pago->>'c')::int,(p_pago->>'f')::date,p_pago->>'w','c','o',public.pl360_txt(p_pago->'n',200,true),a.nombre) on conflict(id) do nothing;
 if found then perform public.pl360_anota(a.ev,a.nombre,'apuntó un pago de '||public.pl360_eur((p_pago->>'c')::int)||' de '||public.pl360_de(a.ev,p_pago->>'q')); end if; end$$;

create or replace function public.pl360_resolver(p_key text,p_id uuid,p_estado text,p_motivo text) returns void language plpgsql security definer set search_path='' as $$
declare a record; x public.pl360_pagos; begin
 select * into a from public.pl360_acceso(p_key,1);
 if p_estado is null or p_estado not in('p','c','r') then raise exception 'Datos no válidos.'; end if;
 if p_estado='r' and coalesce(trim(p_motivo),'')='' then raise exception 'Escribe por qué lo rechazas.'; end if;
 update public.pl360_pagos set estado=p_estado,motivo=case when p_estado='r' then left(trim(p_motivo),200) else '' end,quien=case when p_estado='p' then '' else a.nombre end where id=p_id and ev=a.ev and por='p' returning * into x;
 if x.id is null then raise exception 'Ese pago ya no existe: puede que lo haya quitado quien lo apuntó.'; end if;
 perform public.pl360_anota(a.ev,a.nombre,case p_estado when 'c' then 'confirmó' when 'r' then 'rechazó' else 'devolvió a «Por confirmar»' end||' un pago de '||public.pl360_eur(x.c)||' de '||public.pl360_de(a.ev,x.per)); end$$;

create or replace function public.pl360_quitar(p_key text,p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare a record; x public.pl360_pagos; begin
 select * into a from public.pl360_acceso(p_key,1);
 delete from public.pl360_pagos where id=p_id and ev=a.ev and por='o' returning * into x;
 if x.id is not null then perform public.pl360_anota(a.ev,a.nombre,'quitó un pago de '||public.pl360_eur(x.c)||' de '||public.pl360_de(a.ev,x.per)); end if; end$$;

create or replace function public.pl360_cerrar(p_key text,p_cerrar boolean) returns void language plpgsql security definer set search_path='' as $$
declare a record; e public.pl360_eventos; begin
 select * into a from public.pl360_acceso(p_key,3); select * into e from public.pl360_eventos where id=a.ev for update;
 if p_cerrar and e.cerrado_at is null then update public.pl360_eventos set cerrado_at=now(),borra_at=now()+interval '90 days' where id=e.id; perform public.pl360_anota(e.id,a.nombre,'cerró la lista');
 elsif not p_cerrar and e.cerrado_at is not null then update public.pl360_eventos set cerrado_at=null,cambiado=now(),borra_at=greatest(fecha,current_date)+interval '150 days' where id=e.id; perform public.pl360_anota(e.id,a.nombre,'reabrió la lista'); end if; end$$;

create or replace function public.pl360_responder(p_key text,p_per text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
declare a record; begin select * into a from public.pl360_acceso(p_key,1);
 update public.pl360_personas set resp=resp||jsonb_build_object('e','c','a',left(trim(coalesce(p_texto,'')),300)) where ev=a.ev and per=p_per and resp is not null;
 if found then perform public.pl360_anota(a.ev,a.nombre,'revisó lo que dijo '||public.pl360_de(a.ev,p_per)); end if; end$$;

create or replace function public.pl360_avisos(p_key text,p_sub jsonb,p_si boolean) returns void language plpgsql security definer set search_path='' as $$
declare a record; ep text:=p_sub->>'endpoint'; h text; begin
 select * into a from public.pl360_acceso(p_key,0);
 if not coalesce(p_si,false) then delete from public.pl360_subs where ev=a.ev and endpoint=ep; return; end if;
 h:=lower(substring(ep from '^https://([A-Za-z0-9.-]+)/'));
 if h is null or length(ep)>1000 or not(h in('fcm.googleapis.com','updates.push.services.mozilla.com','web.push.apple.com') or h like '%.push.services.mozilla.com' or h like '%.push.apple.com' or h like '%.notify.windows.com')
  or coalesce(p_sub->'keys'->>'p256dh','')!~'^[A-Za-z0-9_-]{80,100}$' or coalesce(p_sub->'keys'->>'auth','')!~'^[A-Za-z0-9_-]{16,30}$' then raise exception 'Este navegador no admite avisos.'; end if;
 insert into public.pl360_subs(ev,endpoint,p256dh,auth,gestor) values(a.ev,ep,p_sub->'keys'->>'p256dh',p_sub->'keys'->>'auth',a.gid) on conflict(ev,endpoint) do update set p256dh=excluded.p256dh,auth=excluded.auth,gestor=excluded.gestor;
 if (select count(*) from public.pl360_subs where ev=a.ev)>15 then raise exception 'Este evento ya avisa a 15 dispositivos.'; end if; end$$;

create or replace function public.pl360_int_ver(p_clave text,p_pago uuid) returns text language sql stable security definer set search_path='' as
$$select p.just from public.pl360_pagos p where p.id=p_pago and p.just is not null and (
  exists(select 1 from public.pl360_eventos e where e.id=p.ev and e.key_hash=public.pl360_h(p_clave)) or
  exists(select 1 from public.pl360_gestores g where g.ev=p.ev and g.key_hash=public.pl360_h(p_clave)) or
  exists(select 1 from public.pl360_personas z where z.ev=p.ev and z.per=p.per and z.hash=public.pl360_h(p_clave)))$$;

-- invitaciones: el servidor guarda solo la huella; valen para un dispositivo y caducan a los 7 días
create function public.pl360_rol(r int) returns text language sql immutable set search_path='' as $$select (array['solo ver','ayudante','gestor'])[r+1]$$;
create function public.pl360_invitar(p_key text,p_nombre text,p_rol int,p_hash text) returns uuid language plpgsql security definer set search_path='' as $$
declare a record; i uuid; n text:=public.pl360_txt(to_jsonb(p_nombre),30,false); begin
 select * into a from public.pl360_acceso(p_key,3);
 if p_rol is null or p_rol not in(0,1,2) or coalesce(p_hash,'')!~'^[0-9a-f]{64}$' then raise exception 'Datos no válidos.'; end if;
 if (select count(*) from public.pl360_gestores where ev=a.ev)>=10 then raise exception 'Puedes compartir la gestión con 10 personas como máximo.'; end if;
 perform public.pl360_cupo('invita',1,40);
 insert into public.pl360_gestores(ev,nombre,rol,inv_hash) values(a.ev,n,p_rol,p_hash) returning id into i;
 perform public.pl360_anota(a.ev,a.nombre,'invitó a '||n||' ('||public.pl360_rol(p_rol)||')'); return i; end$$;
create function public.pl360_inv(p_inv text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r jsonb; begin
 select jsonb_build_object('n',e.doc->>'n','f',e.doc->>'f','o',e.doc->>'o','yo',g.nombre,'r',g.rol,'usada',g.key_hash is not null) into r from public.pl360_gestores g join public.pl360_eventos e on e.id=g.ev where g.inv_hash=public.pl360_h(p_inv) and (g.inv_cad>now() or g.key_hash is not null);
 if r is null then raise exception 'NO_EXISTE'; end if; return r; end$$;
create function public.pl360_aceptar(p_inv text,p_nueva text) returns void language plpgsql security definer set search_path='' as $$
declare g public.pl360_gestores; begin
 if p_nueva is null or p_nueva!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 select * into g from public.pl360_gestores where inv_hash=public.pl360_h(p_inv) for update;
 if g.id is null then raise exception 'NO_EXISTE'; end if;
 if g.key_hash=public.pl360_h(p_nueva) then return; end if;
 if g.key_hash is not null then raise exception 'Esta invitación ya se ha usado en otro dispositivo. Pide una nueva.'; end if;
 if g.inv_cad<now() then raise exception 'NO_EXISTE'; end if;
 update public.pl360_gestores set key_hash=public.pl360_h(p_nueva) where id=g.id;
 perform public.pl360_anota(g.ev,g.nombre,'se unió a la gestión'); end$$;
create function public.pl360_gestor(p_key text,p_id uuid,p_rol int) returns void language plpgsql security definer set search_path='' as $$
declare a record; g public.pl360_gestores; begin select * into a from public.pl360_acceso(p_key,3);
 select * into g from public.pl360_gestores where id=p_id and ev=a.ev;
 if g.id is null then return; end if;
 if p_rol is null then delete from public.pl360_gestores where id=g.id; perform public.pl360_anota(a.ev,a.nombre,'quitó el acceso a '||g.nombre);
 elsif p_rol in(1,2) and g.rol in(1,2) then update public.pl360_gestores set rol=p_rol where id=g.id; perform public.pl360_anota(a.ev,a.nombre,'cambió el permiso de '||g.nombre||' a '||public.pl360_rol(p_rol));
 else raise exception 'Datos no válidos.'; end if; end$$;
create function public.pl360_salir(p_key text) returns void language plpgsql security definer set search_path='' as $$
declare a record; begin select * into a from public.pl360_acceso(p_key,0);
 if a.gid is null then raise exception 'Datos no válidos.'; end if;
 delete from public.pl360_gestores where id=a.gid; perform public.pl360_anota(a.ev,a.nombre,'dejó la gestión'); end$$;
create function public.pl360_historial(p_key text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a record; begin select * into a from public.pl360_acceso(p_key,0);
 return (select coalesce(jsonb_agg(jsonb_build_object('q',quien,'t',texto,'f',creado) order by id desc),'[]') from (select * from public.pl360_hist where ev=a.ev order by id desc limit 100) h); end$$;

create function public.pl360_boveda_leer(p_key text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a record; begin select * into a from public.pl360_acceso(p_key,1);
 return (select jsonb_build_object('bv',bv,'d',boveda) from public.pl360_eventos where id=a.ev); end$$;
create function public.pl360_boveda(p_key text,p_rev int,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare a record; n int; begin select * into a from public.pl360_acceso(p_key,2);
 if p_d is null or length(p_d)>60000 or p_d!~'^[A-Za-z0-9_-]+$' then raise exception 'Datos no válidos.'; end if;
 update public.pl360_eventos set boveda=p_d,bv=bv+1 where id=a.ev and bv=p_rev returning bv into n;
 return case when n is null then jsonb_build_object('conflicto',true) else jsonb_build_object('bv',n) end; end$$;

drop function public.pl360_ev(text);
revoke execute on function public.pl360_acceso(text,int),public.pl360_anota(uuid,text,text),public.pl360_de(uuid,text),public.pl360_huella(uuid),public.pl360_rol(int) from public,anon,authenticated;
revoke execute on function public.pl360_pulso(text),public.pl360_invitar(text,text,int,text),public.pl360_inv(text),public.pl360_aceptar(text,text),public.pl360_gestor(text,uuid,int),public.pl360_salir(text),public.pl360_historial(text),public.pl360_boveda_leer(text),public.pl360_boveda(text,int,text) from public,authenticated;
grant execute on function public.pl360_pulso(text),public.pl360_invitar(text,text,int,text),public.pl360_inv(text),public.pl360_aceptar(text,text),public.pl360_gestor(text,uuid,int),public.pl360_salir(text),public.pl360_historial(text),public.pl360_boveda_leer(text),public.pl360_boveda(text,int,text) to anon;
