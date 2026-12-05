-- WILLAKUY: esquema de Supabase
-- Ejecutar en Supabase > SQL Editor (una sola vez).

create extension if not exists unaccent;

-- Configuración de búsqueda en español sin tildes
do $$ begin
  if not exists (select 1 from pg_ts_config where cfgname = 'es_unaccent') then
    create text search configuration es_unaccent (copy = spanish);
    alter text search configuration es_unaccent
      alter mapping for hword, hword_part, word with unaccent, spanish_stem;
  end if;
end $$;

-- ---------------------------------------------------------------
-- Convocatorias (procesos: contrata docente, CAS, D.L. 276, etc.)
-- ---------------------------------------------------------------
create table if not exists convocatorias (
  id           uuid primary key default gen_random_uuid(),
  titulo       text not null,
  entidad      text not null,              -- DREA, UGEL Huamanga, ...
  tipo         text not null default 'otro', -- contrata_docente | cas | dl276 | otro
  estado       text not null default 'abierta' check (estado in ('abierta','en_proceso','cerrada')),
  fuente_url   text,
  creado_en    timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

-- ---------------------------------------------------------------
-- Documentos oficiales (comunicados, resoluciones, cronogramas...)
-- ---------------------------------------------------------------
create table if not exists documentos (
  id              uuid primary key default gen_random_uuid(),
  convocatoria_id uuid references convocatorias(id) on delete set null,
  titulo          text not null,
  tipo            text not null default 'comunicado', -- comunicado | resolucion | cronograma | resultados | fe_erratas | otro
  numero          text,                     -- p. ej. "RVM N.° 175-2026-MINEDU"
  entidad         text not null default 'DREA',
  fecha_publicacion timestamptz,
  fuente_url      text,                     -- página oficial
  archivo_path    text,                     -- ruta en Storage (bucket "documentos")
  mime            text,
  estado_ingesta  text not null default 'pendiente' check (estado_ingesta in ('pendiente','procesando','listo','error')),
  origen_texto    text check (origen_texto in ('texto','ocr')),
  resumen         text,
  datos           jsonb,                    -- datos estructurados extraídos por Gemini
  reemplaza_id    uuid references documentos(id), -- p. ej. reprogramación de cronograma
  creado_en       timestamptz not null default now()
);

-- ---------------------------------------------------------------
-- Fragmentos de texto por página (para búsqueda y citas)
-- ---------------------------------------------------------------
create table if not exists fragmentos (
  id           bigserial primary key,
  documento_id uuid not null references documentos(id) on delete cascade,
  pagina       int not null,
  texto        text not null,
  tsv          tsvector generated always as (to_tsvector('es_unaccent', texto)) stored
);
create index if not exists fragmentos_tsv_idx on fragmentos using gin (tsv);
create index if not exists fragmentos_doc_idx on fragmentos (documento_id, pagina);

-- ---------------------------------------------------------------
-- Cronograma (filas extraídas de los documentos)
-- ---------------------------------------------------------------
create table if not exists cronograma (
  id              bigserial primary key,
  documento_id    uuid not null references documentos(id) on delete cascade,
  convocatoria_id uuid references convocatorias(id) on delete cascade,
  orden           int,
  actividad       text not null,
  responsable     text,
  inicio          date,
  termino         date
);


-- ---------------------------------------------------------------
-- Perfiles y roles (usuario | admin)
-- Para hacer admin a alguien:
--   update perfiles set rol = 'admin' where id = (select id from auth.users where email = 'correo@ejemplo.com');
-- ---------------------------------------------------------------
create table if not exists perfiles (
  id        uuid primary key references auth.users(id) on delete cascade,
  nombre    text,
  rol       text not null default 'usuario' check (rol in ('usuario','admin')),
  creado_en timestamptz not null default now()
);

create or replace function es_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from perfiles where id = auth.uid() and rol = 'admin');
$$;

-- Crea el perfil al registrarse (también para invitados anónimos)
create or replace function crear_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into perfiles (id, nombre)
  values (new.id, coalesce(new.raw_user_meta_data->>'nombre', split_part(coalesce(new.email, ''), '@', 1)))
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists auth_crear_perfil on auth.users;
create trigger auth_crear_perfil after insert on auth.users
for each row execute function crear_perfil();

-- Si un invitado se convierte en cuenta, actualizar su nombre
create or replace function actualizar_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.raw_user_meta_data->>'nombre' is distinct from old.raw_user_meta_data->>'nombre' then
    update perfiles set nombre = new.raw_user_meta_data->>'nombre' where id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists auth_actualizar_perfil on auth.users;
create trigger auth_actualizar_perfil after update on auth.users
for each row execute function actualizar_perfil();

-- ---------------------------------------------------------------
-- Seguimientos y avisos (usuario anónimo de Supabase Auth)
-- ---------------------------------------------------------------
create table if not exists seguimientos (
  id              bigserial primary key,
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  convocatoria_id uuid not null references convocatorias(id) on delete cascade,
  creado_en       timestamptz not null default now(),
  unique (user_id, convocatoria_id)
);

create table if not exists avisos (
  id              bigserial primary key,
  user_id         uuid not null references auth.users(id) on delete cascade,
  documento_id    uuid not null references documentos(id) on delete cascade,
  mensaje         text not null,
  leido           boolean not null default false,
  creado_en       timestamptz not null default now(),
  unique (user_id, documento_id)            -- sin duplicados
);

-- Avisar a quienes siguen la convocatoria cuando un documento queda "listo"
-- o cuando a un documento ya publicado se le asigna (o cambia) la convocatoria.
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
    insert into avisos (user_id, documento_id, mensaje)
    select s.user_id, new.id, 'Nuevo documento: ' || new.titulo
    from seguimientos s
    where s.convocatoria_id = new.convocatoria_id
    on conflict do nothing;
    update convocatorias set actualizado_en = now() where id = new.convocatoria_id;
  end if;
  return new;
end $$;

drop trigger if exists documentos_avisos on documentos;
create trigger documentos_avisos after insert or update of estado_ingesta, convocatoria_id on documentos
for each row execute function crear_avisos();

-- ---------------------------------------------------------------
-- Búsqueda: devuelve fragmentos ordenados por relevancia
-- ---------------------------------------------------------------
drop function if exists buscar_fragmentos(text, int);
create or replace function buscar_fragmentos(q text, limite int default 8)
returns table (
  fragmento_id bigint, documento_id uuid, titulo text, numero text,
  tipo text, entidad text, fecha_publicacion timestamptz,
  pagina int, texto text, fuente_url text, archivo_path text, rank real
)
language sql stable as $$
  select f.id, d.id, d.titulo, d.numero, d.tipo, d.entidad, d.fecha_publicacion, f.pagina, f.texto, d.fuente_url, d.archivo_path,
         ts_rank(f.tsv, websearch_to_tsquery('es_unaccent', q)) as rank
  from fragmentos f join documentos d on d.id = f.documento_id
  where d.estado_ingesta = 'listo'
    and (f.tsv @@ websearch_to_tsquery('es_unaccent', q)
         or d.numero ilike '%' || q || '%')
  order by rank desc
  limit limite;
$$;

-- ---------------------------------------------------------------
-- Seguridad (RLS): lectura pública, escritura solo desde el servidor
-- ---------------------------------------------------------------
alter table convocatorias enable row level security;
alter table documentos    enable row level security;
alter table fragmentos    enable row level security;
alter table cronograma    enable row level security;
alter table seguimientos  enable row level security;
alter table avisos        enable row level security;
alter table perfiles      enable row level security;

drop policy if exists lectura_publica on convocatorias;
create policy lectura_publica on convocatorias for select using (true);
drop policy if exists lectura_publica on documentos;
create policy lectura_publica on documentos for select using (estado_ingesta = 'listo' or es_admin());
drop policy if exists lectura_publica on fragmentos;
create policy lectura_publica on fragmentos for select using (true);
drop policy if exists lectura_publica on cronograma;
create policy lectura_publica on cronograma for select using (true);

drop policy if exists propios on seguimientos;
create policy propios on seguimientos for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists propios_leer on avisos;
create policy propios_leer on avisos for select using (user_id = auth.uid());
drop policy if exists propios_marcar on avisos;
create policy propios_marcar on avisos for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Perfiles: cada uno ve el suyo (el rol solo se cambia por SQL)
drop policy if exists perfil_propio on perfiles;
create policy perfil_propio on perfiles for select using (id = auth.uid() or es_admin());

-- Administradores: gestión completa del contenido
drop policy if exists admin_todo on convocatorias;
create policy admin_todo on convocatorias for all using (es_admin()) with check (es_admin());
drop policy if exists admin_todo on documentos;
create policy admin_todo on documentos for all using (es_admin()) with check (es_admin());
drop policy if exists admin_todo on cronograma;
create policy admin_todo on cronograma for all using (es_admin()) with check (es_admin());
drop policy if exists admin_todo on fragmentos;
create policy admin_todo on fragmentos for all using (es_admin()) with check (es_admin());

-- Bucket público para los archivos originales
insert into storage.buckets (id, name, public)
values ('documentos', 'documentos', true)
on conflict (id) do nothing;

-- Solo administradores suben, cambian o borran archivos
drop policy if exists admin_sube on storage.objects;
create policy admin_sube on storage.objects for insert to authenticated
  with check (bucket_id = 'documentos' and public.es_admin());
drop policy if exists admin_cambia on storage.objects;
create policy admin_cambia on storage.objects for update to authenticated
  using (bucket_id = 'documentos' and public.es_admin());
drop policy if exists admin_borra on storage.objects;
create policy admin_borra on storage.objects for delete to authenticated
  using (bucket_id = 'documentos' and public.es_admin());
