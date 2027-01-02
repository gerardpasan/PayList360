-- PayList360 v22 · Quien organiza, los gestores y los ayudantes también suben justificantes. Va después de pl360-v21.sql. No crea tablas.
-- El justificante que ha subido un participante no lo puede sustituir nadie más que él
create or replace function public.pl360_int_subir(p_token text,p_pago uuid,p_bytes int,p_ext text,p_ip text) returns text language plpgsql security definer set search_path='' as $$
declare z public.pl360_personas; a record; v uuid; g boolean:=false; t text; h text:=public.pl360_h(p_token); begin
 select * into z from public.pl360_personas where hash=h; v:=z.ev;
 if v is null then select * into a from public.pl360_acceso(p_token,1); v:=a.ev; g:=true; end if;
 if p_bytes is null or p_bytes not between 1 and 5242880 or p_ext is null or p_ext not in('jpg','png','webp','pdf') then raise exception 'El justificante tiene que ser una foto o un PDF de hasta 5 MB.'; end if;
 if g then perform 1 from public.pl360_pagos where id=p_pago and ev=v and estado in('p','c') and (por='o' or just is null) for update;
 else perform 1 from public.pl360_pagos where id=p_pago and ev=v and per=z.per and por='p' and estado='p' for update; end if;
 if not found then raise exception 'Ese pago ya no admite justificante.'; end if;
 perform public.pl360_cupo('subidas',1,60,coalesce(p_ip,'?')); perform public.pl360_cupo('bytes',p_bytes,31457280,coalesce(p_ip,'?'));
 perform public.pl360_cupo('enlace',1,case when g then 60 else 15 end,h);
 if (select coalesce(sum(jbytes),0) from public.pl360_pagos where ev=v)+p_bytes>62914560 then raise exception 'Este evento ya no tiene espacio para más justificantes.'; end if;
 if (select coalesce(sum(jbytes),0) from public.pl360_pagos)+p_bytes>734003200 then raise exception 'Ahora mismo no se pueden guardar justificantes. El pago sí queda apuntado.'; end if;
 t:=v||'/'||gen_random_uuid()||'.'||p_ext;
 update public.pl360_pagos set just=t,jbytes=p_bytes where id=p_pago;
 if g then perform public.pl360_anota(v,a.nombre,'añadió el justificante de un pago de '||public.pl360_de(v,(select per from public.pl360_pagos where id=p_pago))); end if;
 return t; end$$;
