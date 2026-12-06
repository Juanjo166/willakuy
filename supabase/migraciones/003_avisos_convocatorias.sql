-- 003: avisos de convocatorias nuevas (según intereses), cambios de estado
-- y fechas próximas del cronograma; avisos en tiempo real.
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

-- Intereses: qué convocatorias nuevas quiere recibir cada usuario.
-- Listas vacías (o sin fila) = recibe todas.
create table if not exists intereses (
  user_id        uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  entidades      text[] not null default '{}',   -- 'DREA', 'UGEL Huamanga', ...
  tipos          text[] not null default '{}',   -- contrata_docente | cas | dl276 | otro
  actualizado_en timestamptz not null default now()
);
alter table intereses enable row level security;
drop policy if exists propios on intereses;
create policy propios on intereses for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Avisos de varios tipos
alter table avisos alter column documento_id drop not null;
alter table avisos add column if not exists convocatoria_id uuid references convocatorias(id) on delete cascade;
alter table avisos add column if not exists tipo text not null default 'documento';
alter table avisos add column if not exists clave text;   -- evita repetir el mismo aviso
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'avisos_tipo_check') then
    alter table avisos add constraint avisos_tipo_check
      check (tipo in ('documento', 'nueva', 'estado', 'fecha'));
  end if;
end $$;
create unique index if not exists avisos_clave_idx on avisos (user_id, clave);
update avisos a set convocatoria_id = d.convocatoria_id
  from documentos d where a.documento_id = d.id and a.convocatoria_id is null;

-- Documento publicado en una convocatoria seguida (reemplaza la versión anterior)
create or replace function crear_avisos() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- El cronograma extraído acompaña al documento si cambia de convocatoria
  if tg_op = 'UPDATE' and new.convocatoria_id is distinct from old.convocatoria_id then
    update cronograma set convocatoria_id = new.convocatoria_id where documento_id = new.id;
  end if;

  if new.estado_ingesta = 'listo' and new.convocatoria_id is not null
     and (tg_op = 'INSERT'
          or old.estado_ingesta is distinct from 'listo'
          or old.convocatoria_id is distinct from new.convocatoria_id) then
    insert into avisos (user_id, documento_id, convocatoria_id, tipo, mensaje)
    select s.user_id, new.id, new.convocatoria_id, 'documento', 'Nuevo documento: ' || new.titulo
    from seguimientos s
    where s.convocatoria_id = new.convocatoria_id
    on conflict do nothing;
    update convocatorias set actualizado_en = now() where id = new.convocatoria_id;
  end if;
  return new;
end $$;

-- Convocatoria nueva (a quienes les interesa) y cambio de estado (a quienes la siguen)
create or replace function avisar_convocatoria() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into avisos (user_id, convocatoria_id, tipo, mensaje, clave)
    select p.id, new.id, 'nueva',
           'Nueva convocatoria: ' || new.titulo || ' (' || new.entidad || ')',
           'nueva:' || new.id
    from perfiles p
    left join intereses i on i.user_id = p.id
    where (i.user_id is null or cardinality(i.entidades) = 0 or new.entidad = any(i.entidades))
      and (i.user_id is null or cardinality(i.tipos) = 0 or new.tipo = any(i.tipos))
    on conflict do nothing;
  elsif new.estado is distinct from old.estado then
    insert into avisos (user_id, convocatoria_id, tipo, mensaje)
    select s.user_id, new.id, 'estado',
           new.titulo || case new.estado
             when 'abierta' then ': está abierta'
             when 'en_proceso' then ': pasó a «En proceso»'
             else ': se cerró' end
    from seguimientos s
    where s.convocatoria_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists convocatorias_avisos on convocatorias;
create trigger convocatorias_avisos after insert or update of estado on convocatorias
for each row execute function avisar_convocatoria();

-- Recordatorios: fechas del cronograma de hoy a 2 días, de las convocatorias que sigue
-- el usuario. La app lo llama al abrir; la clave evita repetirlos.
create or replace function generar_recordatorios() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null then return 0; end if;
  insert into avisos (user_id, convocatoria_id, tipo, mensaje, clave)
  select auth.uid(), c.convocatoria_id, 'fecha',
         'Se acerca el ' || to_char(c.inicio, 'DD/MM') || ': ' || c.actividad || ' — ' || v.titulo,
         'fecha:' || c.id
  from cronograma c
  join seguimientos s on s.convocatoria_id = c.convocatoria_id and s.user_id = auth.uid()
  join convocatorias v on v.id = c.convocatoria_id
  cross join (select (now() at time zone 'America/Lima')::date as hoy) h
  where c.inicio between h.hoy and h.hoy + 2
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- Tiempo real: la app recibe los avisos nuevos al instante
do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'avisos') then
    alter publication supabase_realtime add table avisos;
  end if;
end $$;
