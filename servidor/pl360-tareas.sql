-- Espacio privado de justificantes, contador y tareas programadas
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('pl360-justificantes','pl360-justificantes',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf']);
insert into public.uso360_apps(app) values('paylist360') on conflict do nothing;
select cron.schedule('pl360-diario','17 3 * * *','select public.pl360_diario()');
select cron.schedule('pl360-basura','*/30 * * * *',$c$select net.http_post(url:='https://tvfcohlmputcscmqyllw.supabase.co/functions/v1/pl360-justificante',body:=jsonb_build_object('accion','limpiar','clave',(select v from public.pl360_cfg where k='tarea'))) where exists(select 1 from public.pl360_basura)$c$);
