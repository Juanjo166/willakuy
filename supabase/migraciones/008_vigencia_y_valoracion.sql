-- 008: control de vigencia de documentos (objetivo específico del plan) y valoración de 1 a 5 (indicador 9).
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

-- ---------------------------------------------------------------
-- Vigencia: si una resolución posterior modifica, deja sin efecto o deroga a otra
-- ---------------------------------------------------------------
alter table documentos add column if not exists vigencia text not null default 'vigente';
alter table documentos add column if not exists vigencia_por uuid references documentos(id) on delete set null;
alter table documentos add column if not exists vigencia_nota text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'documentos_vigencia_check') then
    alter table documentos add constraint documentos_vigencia_check
      check (vigencia in ('vigente', 'modificado', 'sin_efecto', 'derogado'));
  end if;
end $$;

-- ---------------------------------------------------------------
-- Valoración de la respuesta: de 1 a 5 estrellas (antes 👍 1 / 👎 -1)
-- ---------------------------------------------------------------
-- Solo la primera vez (si sigue la regla antigua): 👍 pasa a 5 y 👎 a 1
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'consultas_valoracion_check'
             and pg_get_constraintdef(oid) like '%-1%') then
    alter table consultas drop constraint consultas_valoracion_check;
    update consultas set valoracion = case valoracion when 1 then 5 else 1 end where valoracion is not null;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'consultas_valoracion_check') then
    alter table consultas add constraint consultas_valoracion_check check (valoracion between 1 and 5);
  end if;
end $$;

drop function if exists resumen_consultas(int);
create or replace function resumen_consultas(dias int default 30)
returns table (
  total bigint, usuarios bigint, respondidas bigint, sin_evidencia bigint, conversacion bigint,
  busqueda bigint, errores bigint, valoraciones bigint, valoracion_promedio numeric, ms_p50 int, ms_p95 int
)
language sql stable security definer set search_path = public as $$
  select count(*), count(distinct usuario),
         count(*) filter (where estado = 'respondida'),
         count(*) filter (where estado = 'sin_evidencia'),
         count(*) filter (where estado = 'conversacion'),
         count(*) filter (where estado = 'busqueda'),
         count(*) filter (where estado = 'error'),
         count(valoracion),
         round(avg(valoracion), 2),
         (percentile_cont(0.5) within group (order by ms))::int,
         (percentile_cont(0.95) within group (order by ms))::int
  from consultas
  where es_admin() and creado_en >= now() - make_interval(days => dias);
$$;
