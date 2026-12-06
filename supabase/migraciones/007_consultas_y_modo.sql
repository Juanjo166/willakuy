-- 007: registro de consultas del asistente (R-14) y modo "solo búsqueda documental".
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

-- ---------------------------------------------------------------
-- Consultas al asistente: para medir uso, tiempos y casos sin respuesta
-- No se guarda quién preguntó: "usuario" es un hash del id (solo para contar personas distintas).
-- ---------------------------------------------------------------
create table if not exists consultas (
  id          bigserial primary key,
  creado_en   timestamptz not null default now(),
  usuario     text,                 -- hash del id del usuario (anónimo)
  pregunta    text not null,
  estado      text not null,        -- respondida | conversacion | sin_evidencia | busqueda | error
  busqueda    text,                 -- palabras clave usadas
  fuentes     jsonb not null default '[]', -- documentos citados [{documento_id, titulo, pagina}]
  recuperados int not null default 0,      -- fragmentos recuperados
  ms          int,                  -- tiempo de respuesta
  modo        text not null default 'asistente', -- asistente | busqueda
  valoracion  smallint check (valoracion in (-1, 1)), -- 👍 1 / 👎 -1
  valorado_en timestamptz
);
create index if not exists consultas_fecha_idx on consultas (creado_en desc);

alter table consultas enable row level security;
drop policy if exists admin_lee on consultas;
create policy admin_lee on consultas for select using (es_admin());
-- Las escrituras las hace solo el servidor (service_role).

-- Resumen para el panel de administración
create or replace function resumen_consultas(dias int default 30)
returns table (
  total bigint, usuarios bigint, respondidas bigint, sin_evidencia bigint, conversacion bigint,
  busqueda bigint, errores bigint, utiles bigint, no_utiles bigint, ms_p50 int, ms_p95 int
)
language sql stable security definer set search_path = public as $$
  select count(*), count(distinct usuario),
         count(*) filter (where estado = 'respondida'),
         count(*) filter (where estado = 'sin_evidencia'),
         count(*) filter (where estado = 'conversacion'),
         count(*) filter (where estado = 'busqueda'),
         count(*) filter (where estado = 'error'),
         count(*) filter (where valoracion = 1),
         count(*) filter (where valoracion = -1),
         (percentile_cont(0.5) within group (order by ms))::int,
         (percentile_cont(0.95) within group (order by ms))::int
  from consultas
  where es_admin() and creado_en >= now() - make_interval(days => dias);
$$;

-- ---------------------------------------------------------------
-- Ajustes del sistema que cambia el admin desde la app
-- modo_busqueda = true: el asistente no genera respuestas, solo lista los documentos
-- (hito de la semana 10 del plan y operación sin costo de IA).
-- ---------------------------------------------------------------
create table if not exists ajustes (
  clave          text primary key,
  valor          jsonb not null,
  actualizado_en timestamptz not null default now()
);
insert into ajustes (clave, valor) values ('modo_busqueda', 'false') on conflict do nothing;

alter table ajustes enable row level security;
drop policy if exists lectura_publica on ajustes;
create policy lectura_publica on ajustes for select using (true);
drop policy if exists admin_todo on ajustes;
create policy admin_todo on ajustes for all using (es_admin()) with check (es_admin());
