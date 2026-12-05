-- Migración 002: avisos y cronograma al editar la convocatoria de un documento.
-- Ejecutar una vez en Supabase > SQL Editor (ya incluida en schema.sql).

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
