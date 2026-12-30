-- PayList360 v21 · Seguridad: topes de escritura y de espacio, y aviso si un gestor cambia los datos para el ingreso. Va después de pl360-v20.sql. No crea tablas.
-- Tope de espacio por tabla, en MB: así nadie puede llenar la base de datos, que comparten todas las apps 360
create function public.pl360_sitio(p_tabla text,p_mb int) returns void language plpgsql stable security definer set search_path='' as $$
begin if pg_catalog.pg_total_relation_size(p_tabla::regclass)>p_mb::bigint*1048576 then raise exception 'Ahora mismo no queda sitio en el servicio. Prueba más tarde.'; end if; end$$;
revoke execute on function public.pl360_sitio(text,int) from public,anon,authenticated;

create or replace function public.pl360_avisa(p_ev uuid,p_per text,p_texto text) returns void language plpgsql security definer set search_path='' as $$
declare e public.pl360_eventos; begin
 if not exists(select 1 from public.pl360_subs where ev=p_ev) then return; end if;
 select * into e from public.pl360_eventos where id=p_ev;
 insert into public.pl360_cola(ev,titulo,cuerpo) values(p_ev,e.doc->>'n',case when p_per is null then '' else coalesce((select value->>'n' from jsonb_array_elements(e.doc->'per') where value->>'i'=p_per),'Alguien')||' ' end||p_texto);
 perform net.http_post(url:='https://tvfcohlmputcscmqyllw.supabase.co/functions/v1/pl360-aviso',body:=jsonb_build_object('clave',(select v from public.pl360_cfg where k='tarea')));
end$$;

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
  perform public.pl360_cupo('evento',1,10); perform public.pl360_sitio('public.pl360_eventos',150);
  if (select count(*) from public.pl360_eventos where creado>now()-interval '1 day')>=1000 then raise exception 'Hoy se han creado demasiados eventos. Prueba mañana.'; end if;
  insert into public.pl360_eventos(key_hash,doc,fecha,borra_at) values(h,d,(d->>'f')::date,b) returning * into e; r:=1;
  perform public.pl360_anota(e.id,d->>'o','creó el evento');
 else
  if e.rev is distinct from p_rev then return jsonb_build_object('conflicto',true); end if;
  if e.cerrado_at is not null then raise exception 'El evento está archivado. Reábrelo para cambiarlo.'; end if;
  perform public.pl360_cupo('guardar',1,2000,e.id::text);
  if length(d::text)>greatest(4000,length(e.doc::text)) then perform public.pl360_sitio('public.pl360_eventos',220); end if;
  update public.pl360_eventos set doc=d,fecha=(d->>'f')::date,rev=rev+1,cambiado=now(),borra_at=b where id=e.id returning rev into r;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(d->'per') x where not exists(select 1 from jsonb_array_elements(e.doc->'per') y where y->>'i'=x->>'i');
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'añadió a '||case when n>4 then n||' personas' else t end); end if;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(e.doc->'per') x where not exists(select 1 from jsonb_array_elements(d->'per') y where y->>'i'=x->>'i');
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'quitó a '||case when n>4 then n||' personas' else t end); end if;
  select count(*),string_agg(x->>'n',', ') into n,t from jsonb_array_elements(d->'per') x join jsonb_array_elements(e.doc->'per') y on y->>'i'=x->>'i' where x<>y;
  if n>0 then perform public.pl360_anota(e.id,a.nombre,'cambió la ficha de '||case when n>4 then n||' personas' else t end); end if;
  if (d->'con',d->'tip',d->'pla') is distinct from (e.doc->'con',e.doc->'tip',e.doc->'pla') then perform public.pl360_anota(e.id,a.nombre,'cambió los importes o los plazos'); end if;
  if coalesce(d->>'b','') is distinct from coalesce(e.doc->>'b','') then perform public.pl360_anota(e.id,a.nombre,'cambió los datos para el ingreso');
   if a.nivel<3 then perform public.pl360_avisa(e.id,null,a.nombre||' ha cambiado los datos para el ingreso. Compruébalos.'); end if; end if;
  if (d->>'n',d->>'f',d->>'o',coalesce(d->>'d','')) is distinct from (e.doc->>'n',e.doc->>'f',e.doc->>'o',coalesce(e.doc->>'d','')) then perform public.pl360_anota(e.id,a.nombre,'cambió los datos del evento'); end if;
 end if;
 delete from public.pl360_personas z where z.ev=e.id and not exists(select 1 from jsonb_array_elements(d->'per') x where x->>'i'=z.per);
 begin
  insert into public.pl360_personas(ev,per,hash) select e.id,x->>'i',p_acc->>(x->>'i') from jsonb_array_elements(d->'per') x where p_acc?(x->>'i')
   on conflict(ev,per) do update set hash=excluded.hash;
 exception when unique_violation then raise exception 'Datos no válidos.'; end;
 if exists(select 1 from jsonb_array_elements(d->'per') x where not exists(select 1 from public.pl360_personas z where z.ev=e.id and z.per=x->>'i')) then raise exception 'Datos no válidos.'; end if;
 return jsonb_build_object('rev',r); end$$;

create or replace function public.pl360_boveda(p_key text,p_rev int,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare a record; n int; begin select * into a from public.pl360_acceso(p_key,2);
 if p_d is null or length(p_d)>60000 or p_d!~'^[A-Za-z0-9_-]+$' then raise exception 'Datos no válidos.'; end if;
 perform public.pl360_cupo('boveda',1,2000,a.ev::text);
 if length(p_d)>greatest(4000,(select length(boveda) from public.pl360_eventos where id=a.ev)) then perform public.pl360_sitio('public.pl360_eventos',220); end if;
 update public.pl360_eventos set boveda=p_d,bv=bv+1 where id=a.ev and bv=p_rev returning bv into n;
 return case when n is null then jsonb_build_object('conflicto',true) else jsonb_build_object('bv',n) end; end$$;

create or replace function public.pl360_esp_crear(p_nueva text,p_nombre text,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare e uuid; n text:=public.pl360_txt(to_jsonb(p_nombre),30,false); begin
 if p_nueva is null or p_nueva!~'^[A-Za-z0-9_-]{43}$' then raise exception 'Clave no válida.'; end if;
 perform public.pl360_blob_ok(p_d,400000);
 if exists(select 1 from public.pl360_disp where key_hash=public.pl360_h(p_nueva)) then raise exception 'Clave no válida.'; end if;
 perform public.pl360_cupo('espacio',1,10); perform public.pl360_sitio('public.pl360_esp',60);
 if (select count(*) from public.pl360_esp where creado>now()-interval '1 day')>=1000 then raise exception 'Hoy no se pueden unir más dispositivos. Prueba mañana.'; end if;
 insert into public.pl360_esp(d) values(p_d) returning id into e;
 insert into public.pl360_disp(esp,nombre,key_hash) values(e,n,public.pl360_h(p_nueva));
 return jsonb_build_object('v',1); end$$;

create or replace function public.pl360_esp_guardar(p_key text,p_v int,p_d text) returns jsonb language plpgsql security definer set search_path='' as $$
declare a record; n int; begin
 select * into a from public.pl360_disp_de(p_key); perform public.pl360_blob_ok(p_d,400000);
 perform public.pl360_cupo('lista',1,1000,a.esp::text);
 if length(p_d)>greatest(4000,(select length(d) from public.pl360_esp where id=a.esp)) then perform public.pl360_sitio('public.pl360_esp',100); end if;
 update public.pl360_esp set d=p_d,v=v+1,visto=now() where id=a.esp and v=p_v returning v into n;
 return case when n is null then jsonb_build_object('conflicto',true) else jsonb_build_object('v',n) end; end$$;
