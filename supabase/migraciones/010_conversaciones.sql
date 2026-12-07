-- 010: conversaciones del asistente guardadas para los usuarios con cuenta (no para invitados).
-- Cada usuario ve, crea, actualiza y borra solo las suyas (RLS). El panel de administración no las lee:
-- para medir el uso están las consultas anónimas (tabla consultas).
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

create table if not exists conversaciones (
  id             uuid primary key default gen_random_uuid(),
  usuario        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  titulo         text not null check (char_length(titulo) <= 200),
  -- [{texto}] del usuario, [{respuesta}] del asistente o [{error}], en orden
  mensajes       jsonb not null default '[]' check (jsonb_typeof(mensajes) = 'array' and octet_length(mensajes::text) < 500000),
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index if not exists conversaciones_usuario_idx on conversaciones (usuario, actualizado_en desc);

alter table conversaciones enable row level security;
-- Solo cuentas registradas: un invitado (sesión anónima) no guarda conversaciones.
drop policy if exists dueno on conversaciones;
create policy dueno on conversaciones for all
  using (usuario = auth.uid() and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false)
  with check (usuario = auth.uid() and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false);
