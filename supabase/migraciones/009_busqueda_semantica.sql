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
