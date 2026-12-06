-- 005: importación automática de los avisos de la DREA (dreayacucho.gob.pe/avisos).
-- Cada hora, Supabase llama a /api/importar-drea, que descarga los avisos nuevos,
-- los procesa con IA (texto/OCR, cronograma y convocatoria) y los publica.
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).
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
