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
