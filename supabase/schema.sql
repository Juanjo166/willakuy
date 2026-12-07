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

-- ---------------------------------------------------------------
-- Avisos de convocatorias nuevas, cambios de estado y fechas (migración 003)
-- ---------------------------------------------------------------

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

-- ---------------------------------------------------------------
-- Avisos por correo (migración 004)
-- ---------------------------------------------------------------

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
    url := 'https://willakuy.lat/api/notificar',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'notificar_token')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  )
$$);

-- ---------------------------------------------------------------
-- Importación automática de avisos de la DREA (migración 005)
-- ---------------------------------------------------------------
-- Usa el mismo secreto de Vault que los correos (notificar_token).

-- URL original del archivo en la web de la DREA: evita importarlo dos veces
alter table documentos add column if not exists archivo_origen text;
create unique index if not exists documentos_archivo_origen_idx on documentos (archivo_origen);

-- Cada hora, al minuto 5
select cron.schedule('willakuy-drea', '5 * * * *', $$
  select net.http_post(
    url := 'https://willakuy.lat/api/importar-drea',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'notificar_token')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  )
$$);

-- ---------------------------------------------------------------
-- Importación automática de las UGEL con WordPress (migración 006)
-- ---------------------------------------------------------------
-- Cada hora, al minuto 35
select cron.schedule('willakuy-ugel', '35 * * * *', $$
  select net.http_post(
    url := 'https://willakuy.lat/api/importar-ugel',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'notificar_token')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  )
$$);

-- ---------------------------------------------------------------
-- 007: consultas al asistente y ajustes (modo solo búsqueda)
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

-- ===============================================================
-- 008: vigencia de documentos y valoración de 1 a 5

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

-- ---------------------------------------------------------------
-- 009: búsqueda semántica (R-07). Cada fragmento guarda un vector (embedding de Gemini, 768 dimensiones)
-- y el asistente combina esta búsqueda con la de texto completo (búsqueda híbrida).
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).
-- Después: node scripts/vectorizar.mjs  (calcula los vectores de los fragmentos que ya existen).

create extension if not exists vector with schema extensions;

alter table fragmentos add column if not exists embedding extensions.vector(768);

-- Índice aproximado por distancia coseno (rápido aunque crezca el acervo)
create index if not exists fragmentos_embedding_idx on fragmentos
  using hnsw (embedding extensions.vector_cosine_ops);

-- Fragmentos más parecidos en significado a la pregunta (mismas columnas que buscar_fragmentos)
drop function if exists buscar_fragmentos_vector(extensions.vector, int);
create or replace function buscar_fragmentos_vector(q_emb extensions.vector(768), limite int default 12)
returns table (
  fragmento_id bigint, documento_id uuid, titulo text, numero text,
  tipo text, entidad text, fecha_publicacion timestamptz,
  pagina int, texto text, fuente_url text, archivo_path text, rank real
)
language sql stable
set search_path = public, extensions
as $$
  select f.id, d.id, d.titulo, d.numero, d.tipo, d.entidad, d.fecha_publicacion, f.pagina, f.texto, d.fuente_url, d.archivo_path,
         (1 - (f.embedding <=> q_emb))::real as rank
  from fragmentos f join documentos d on d.id = f.documento_id
  where d.estado_ingesta = 'listo' and f.embedding is not null
  order by f.embedding <=> q_emb
  limit limite;
$$;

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

-- 011: la portada se actualiza sola. La app escucha los cambios de documentos y convocatorias
-- (Supabase Realtime) y vuelve a leer las cifras y la convocatoria destacada.
-- Realtime respeta RLS: cada visitante solo recibe avisos de las filas que puede leer
-- (por ejemplo, un documento recién cuando pasa a estado "listo").
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).

do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'documentos') then
    alter publication supabase_realtime add table documentos;
  end if;
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'convocatorias') then
    alter publication supabase_realtime add table convocatorias;
  end if;
end $$;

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
