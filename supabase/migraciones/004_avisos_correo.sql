-- 004: avisos por correo.
-- Cada 10 minutos, Supabase llama a /api/notificar, que junta los avisos nuevos de
-- cada usuario con cuenta y le envía un solo correo (Resend). Cada mañana se generan
-- los recordatorios de fechas para todos, aunque no abran la app.
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

-- Preferencia del usuario (por defecto, sí recibe correos)
alter table perfiles add column if not exists avisos_correo boolean not null default true;

-- Cuándo se envió (o se descartó) el correo de cada aviso
alter table avisos add column if not exists correo_en timestamptz;
create index if not exists avisos_correo_pendiente_idx on avisos (creado_en) where correo_en is null;

-- El usuario cambia solo su preferencia (no puede tocar su rol)
create or replace function cambiar_avisos_correo(activar boolean) returns void
language sql security definer set search_path = public as $$
  update perfiles set avisos_correo = activar where id = auth.uid();
$$;

-- Recordatorios de fechas (hoy a 2 días) para todos los que siguen la convocatoria
create or replace function generar_recordatorios_todos() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into avisos (user_id, convocatoria_id, tipo, mensaje, clave)
  select s.user_id, c.convocatoria_id, 'fecha',
         'Se acerca el ' || to_char(c.inicio, 'DD/MM') || ': ' || c.actividad || ' — ' || v.titulo,
         'fecha:' || c.id
  from cronograma c
  join seguimientos s on s.convocatoria_id = c.convocatoria_id
  join convocatorias v on v.id = c.convocatoria_id
  cross join (select (now() at time zone 'America/Lima')::date as hoy) h
  where c.inicio between h.hoy and h.hoy + 2
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function generar_recordatorios_todos() from public, anon, authenticated;

-- Tareas programadas (el nombre evita duplicarlas si se vuelve a ejecutar)
-- 07:00 hora de Lima = 12:00 UTC
select cron.schedule('willakuy-recordatorios', '0 12 * * *', $$ select public.generar_recordatorios_todos() $$);

-- La clave se guarda en Vault (ver README): select vault.create_secret('<NOTIFICAR_TOKEN>', 'notificar_token');
select cron.schedule('willakuy-correos', '*/10 * * * *', $$
  select net.http_post(
    url := 'https://willakuy.vercel.app/api/notificar',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'notificar_token')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  )
$$);
