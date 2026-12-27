-- PayList360 v20 · Mis dispositivos. Ejecutar después de pl360-v8.sql
-- El servidor guarda la lista de eventos de cada persona cifrada en su dispositivo: no puede leerla.
create table public.pl360_esp(
  id uuid primary key default gen_random_uuid(), d text not null, v int not null default 1,
  creado timestamptz not null default now(), visto timestamptz not null default now());
create table public.pl360_disp(
  id uuid primary key default gen_random_uuid(),
  esp uuid not null references public.pl360_esp(id) on delete cascade,
  nombre text not null default '', key_hash text unique,
  inv_hash text unique, inv_cad timestamptz, inv_d text not null default '',
  quitado boolean not null default false, creado timestamptz not null default now(), visto timestamptz not null default now());
create index on public.pl360_disp(esp);
alter table public.pl360_esp enable row level security;
alter table public.pl360_disp enable row level security;
revoke all on public.pl360_esp,public.pl360_disp from anon,authenticated;

-- QUITADO: lo han quitado desde otro dispositivo. NO_EXISTE: ya no hay nada guardado
create function public.pl360_disp_de(p_key text,out id uuid,out esp uuid) language plpgsql stable security definer set search_path='' as $$
declare q boolean; begin
 select x.id,x.esp,x.quitado into id,esp,q from public.pl360_disp x where x.key_hash=public.pl360_h(p_key);
 if id is null then raise exception 'NO_EXISTE'; end if;
 if q then raise exception 'QUITADO'; end if; end$$;
create function public.pl360_blob_ok(p_d text,p_max int) returns void language plpgsql immutable set search_path='' as $$
begin if p_d is null or length(p_d)>p_max or p_d!~'^[A-Za-z0-9_-]+$' then raise exception 'Datos no válidos.'; end if; end$$;

create function public.pl360_esp_crear(p_nueva text,p_nombre text,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare e uuid; n text:=public.pl360_txt(to_jsonb(p_nombre),30,false); begin
 if p_nueva is null or p_nueva!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 perform public.pl360_blob_ok(p_d,400000);
 if exists(select 1 from public.pl360_disp where key_hash=public.pl360_h(p_nueva)) then raise exception 'Clave no válida.'; end if;
 perform public.pl360_cupo('espacio',1,10);
 if (select count(*) from public.pl360_esp where creado>now()-interval '1 day')>=1000 then raise exception 'Hoy no se pueden unir más dispositivos. Prueba mañana.'; end if;
 insert into public.pl360_esp(d) values(p_d) returning id into e;
 insert into public.pl360_disp(esp,nombre,key_hash) values(e,n,public.pl360_h(p_nueva));
 return jsonb_build_object('v',1); end$$;

create function public.pl360_esp(p_key text,p_v int) returns jsonb language plpgsql security definer set search_path='' as $$
declare a record; e public.pl360_esp; begin
 select * into a from public.pl360_disp_de(p_key); select * into e from public.pl360_esp where id=a.esp;
 update public.pl360_disp set visto=now(),inv_d='' where id=a.id and (visto<now()-interval '1 hour' or inv_d<>'');
 update public.pl360_esp set visto=now() where id=e.id and visto<now()-interval '1 day';
 return jsonb_build_object('v',e.v,'d',case when e.v is distinct from p_v then e.d end,
  'disp',(select coalesce(jsonb_agg(jsonb_build_object('i',x.id,'n',x.nombre,'yo',x.id=a.id,'p',x.key_hash is null,'f',x.visto) order by x.creado),'[]') from public.pl360_disp x where x.esp=e.id and not x.quitado and (x.key_hash is not null or x.inv_cad>now()))); end$$;
create function public.pl360_esp_guardar(p_key text,p_v int,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare a record; n int; begin
 select * into a from public.pl360_disp_de(p_key); perform public.pl360_blob_ok(p_d,400000);
 update public.pl360_esp set d=p_d,v=v+1,visto=now() where id=a.esp and v=p_v returning v into n;
 return case when n is null then jsonb_build_object('conflicto',true) else jsonb_build_object('v',n) end; end$$;

-- El código para unir un dispositivo vale una vez y 10 minutos. inv_d: la llave, cifrada con ese código
create function public.pl360_disp_invitar(p_key text,p_hash text,p_d text) returns uuid language plpgsql security definer set search_path='' as $$
declare a record; i uuid; begin
 select * into a from public.pl360_disp_de(p_key);
 if coalesce(p_hash,'')!~'^[0-9a-f]{64}$' then raise exception 'Datos no válidos.'; end if; perform public.pl360_blob_ok(p_d,400);
 perform 1 from public.pl360_esp where id=a.esp for update;
 delete from public.pl360_disp where esp=a.esp and key_hash is null;
 if (select count(*) from public.pl360_disp where esp=a.esp and not quitado)>=8 then raise exception 'Puedes unir 8 dispositivos como máximo. Quita antes alguno.'; end if;
 perform public.pl360_cupo('dispositivo',1,60);
 insert into public.pl360_disp(esp,inv_hash,inv_cad,inv_d) values(a.esp,p_hash,now()+interval '10 minutes',p_d) returning id into i; return i; end$$;
create function public.pl360_disp_unir(p_inv text,p_nueva text,p_nombre text) returns jsonb language plpgsql security definer set search_path='' as $$
declare x public.pl360_disp; n text:=public.pl360_txt(to_jsonb(p_nombre),30,false); begin
 if p_nueva is null or p_nueva!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 select * into x from public.pl360_disp where inv_hash=public.pl360_h(p_inv) for update;
 if x.id is null or x.quitado or x.inv_cad<now() then raise exception 'NO_EXISTE'; end if;
 if x.key_hash=public.pl360_h(p_nueva) and x.inv_d<>'' then return jsonb_build_object('d',x.inv_d); end if;
 if x.key_hash is not null then raise exception 'NO_EXISTE'; end if;
 if exists(select 1 from public.pl360_disp where key_hash=public.pl360_h(p_nueva)) then raise exception 'Clave no válida.'; end if;
 update public.pl360_disp set key_hash=public.pl360_h(p_nueva),nombre=n,visto=now() where id=x.id;
 return jsonb_build_object('d',x.inv_d); end$$;
create function public.pl360_disp_quitar(p_key text,p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare a record; begin
 select * into a from public.pl360_disp_de(p_key);
 delete from public.pl360_disp where id=p_id and esp=a.esp and key_hash is null;
 update public.pl360_disp set quitado=true,inv_d='' where id=p_id and esp=a.esp;
 if not exists(select 1 from public.pl360_disp where esp=a.esp and not quitado and key_hash is not null) then delete from public.pl360_esp where id=a.esp; end if; end$$;

-- Cambia la llave de un evento: la anterior deja de abrirlo. Los avisos de los demás dispositivos se dan de alta otra vez solos
create function public.pl360_llave(p_key text,p_nueva text,p_ep text) returns void language plpgsql security definer set search_path='' as $$
declare a record; h text:=public.pl360_h(p_nueva); begin
 if p_nueva is null or p_nueva!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 if exists(select 1 from public.pl360_eventos where key_hash=h) or exists(select 1 from public.pl360_gestores where key_hash=h) then return; end if;
 select * into a from public.pl360_acceso(p_key,0);
 if a.gid is null then update public.pl360_eventos set key_hash=h where id=a.ev; else update public.pl360_gestores set key_hash=h where id=a.gid; end if;
 delete from public.pl360_subs where ev=a.ev and gestor is not distinct from a.gid and endpoint is distinct from p_ep; end$$;

-- La limpieza diaria borra también lo que nadie abre en 12 meses y los códigos caducados
create or replace function public.pl360_diario() returns void language plpgsql security definer set search_path='' as $$
begin
 update public.pl360_eventos set cerrado_at=now(),borra_at=now()+interval '90 days' where cerrado_at is null and fecha<current_date-60 and cambiado<now()-interval '60 days';
 delete from public.pl360_eventos where borra_at<now();
 delete from public.pl360_esp where visto<now()-interval '12 months';
 delete from public.pl360_disp where key_hash is null and inv_cad<now()-interval '1 day';
 delete from public.pl360_limites where dia<current_date; delete from public.pl360_sal where dia<current_date; end$$;

revoke execute on function public.pl360_disp_de(text),public.pl360_blob_ok(text,int) from public,anon,authenticated;
revoke execute on function public.pl360_esp_crear(text,text,text),public.pl360_esp(text,int),public.pl360_esp_guardar(text,int,text),public.pl360_disp_invitar(text,text,text),public.pl360_disp_unir(text,text,text),public.pl360_disp_quitar(text,uuid),public.pl360_llave(text,text,text) from public,authenticated;
grant execute on function public.pl360_esp_crear(text,text,text),public.pl360_esp(text,int),public.pl360_esp_guardar(text,int,text),public.pl360_disp_invitar(text,text,text),public.pl360_disp_unir(text,text,text),public.pl360_disp_quitar(text,uuid),public.pl360_llave(text,text,text) to anon;
