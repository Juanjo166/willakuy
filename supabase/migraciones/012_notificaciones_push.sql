-- 012: notificaciones push (Firebase Cloud Messaging, plan gratuito Spark).
-- Cada dispositivo que acepta notificaciones guarda su token. Cuando nacen avisos, un disparador llama
-- a /api/notificar (con pg_net), que agrupa los avisos de cada usuario y los envía por FCM a sus
-- dispositivos. La tarea de cada 10 minutos también envía los que hubieran quedado pendientes.
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

-- Dispositivos (un token de FCM por app instalada o navegador)
create table if not exists dispositivos (
  token          text primary key,
  user_id        uuid not null references auth.users(id) on delete cascade,
  plataforma     text not null check (plataforma in ('android', 'web')),
  actualizado_en timestamptz not null default now()
);
create index if not exists dispositivos_usuario_idx on dispositivos (user_id);

alter table dispositivos enable row level security;
-- Cada usuario ve sus dispositivos; las altas y bajas pasan por las funciones de abajo.
drop policy if exists dueno_lee on dispositivos;
create policy dueno_lee on dispositivos for select using (user_id = auth.uid());

-- Registra (o pasa al usuario actual) el token de este dispositivo
create or replace function registrar_dispositivo(p_token text, p_plataforma text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sin sesión'; end if;
  insert into dispositivos (token, user_id, plataforma, actualizado_en)
  values (p_token, auth.uid(), p_plataforma, now())
  on conflict (token) do update set user_id = auth.uid(), plataforma = excluded.plataforma, actualizado_en = now();
end $$;

create or replace function quitar_dispositivo(p_token text) returns void
language sql security definer set search_path = public as $$
  delete from dispositivos where token = p_token and user_id = auth.uid();
$$;

-- Cuándo se envió (o se descartó) el push de cada aviso
alter table avisos add column if not exists push_en timestamptz;
create index if not exists avisos_push_pendiente_idx on avisos (creado_en) where push_en is null;
-- Los avisos que ya existían no se envían
update avisos set push_en = now() where push_en is null;

-- Al insertar avisos, pide el envío enseguida (una llamada por sentencia, no por fila)
create or replace function avisar_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from nuevos) then
    perform net.http_post(
      url := 'https://willakuy.lat/api/notificar',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'notificar_token')
      ),
      body := '{"solo": "push"}'::jsonb,
      timeout_milliseconds := 30000
    );
  end if;
  return null;
end $$;

drop trigger if exists avisos_push on avisos;
create trigger avisos_push after insert on avisos
  referencing new table as nuevos
  for each statement execute function avisar_push();
