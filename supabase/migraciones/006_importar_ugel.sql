-- 006: importación automática de las UGEL con web WordPress (Huamanga, Huanca Sancos, Lucanas).
-- Cada hora, al minuto 35 (la DREA va al minuto 5), Supabase llama a /api/importar-ugel,
-- que lee las publicaciones nuevas, deja las que interesan a docentes, las procesa con IA y las publica.
-- Ejecutar una vez en Supabase > SQL Editor (también está incluido en schema.sql).
-- Usa el mismo secreto de Vault que los correos (notificar_token).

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
