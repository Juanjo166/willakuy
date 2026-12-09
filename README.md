# Willakuy

Convocatorias y documentos oficiales de educación en Ayacucho, con su fuente y respuestas de IA con citas.
Web y Android con Flutter, datos en Supabase y funciones de IA en Vercel (Gemini).

```
Flutter (web + Android) ──> Supabase (PostgreSQL, Auth anónimo, Storage)
         │
         └──> Vercel /api/preguntar ──> Gemini        (respuestas con citas)
              Vercel /api/ingestar  ──> unpdf | Gemini (texto o OCR + cronograma)
```

| Carpeta | Contenido | Responsable |
|---|---|---|
| `supabase/` | `schema.sql` (tablas, búsqueda, avisos, seguridad) y `seed.sql` (datos sintéticos) | Dev 1 |
| `api/` | Funciones de Vercel `ingestar.js` y `preguntar.js` | Dev 1 |
| `app/lib/pantallas/documentos.dart`, `preguntar.dart`, `admin.dart`, `app/lib/admin_datos.dart`, `sesion.dart` | Documentos, IA, sesión y administración | Dev 1 |
| `app/lib/pantallas/convocatorias.dart`, `convocatoria_detalle.dart`, `avisos.dart`, `login.dart`, `perfil.dart`, `landing.dart`, `tema.dart` | Convocatorias, login, perfil, landing y estilo | Dev 2 |

Cada uno edita solo sus archivos. `datos.dart` y `main.dart` son compartidos: avisar antes de cambiarlos.

## 1. Supabase (una vez)
1. Crea el proyecto en supabase.com.
2. En **SQL Editor** ejecuta `supabase/schema.sql` y luego `supabase/seed.sql`.
3. En **Authentication > Sign In / Providers** activa **Allow anonymous sign-ins** (botón "Continuar como invitado"). Para el demo puedes desactivar **Confirm email** y así las cuentas nuevas entran de inmediato.
4. Crea tu cuenta desde la app y conviértete en administrador ejecutando en el SQL Editor:
   ```sql
   update perfiles set rol = 'admin' where id = (select id from auth.users where email = 'tu-correo@ejemplo.com');
   ```
5. Copia de **Project Settings > API**: la URL, la clave anon/publishable (para Flutter) y la `service_role` (solo para Vercel).

## 2. Claves
- `.env.example` → copia a `.env.local` con las claves de Supabase, `GEMINI_API_KEY` (aistudio.google.com) y un `ADMIN_TOKEN` aleatorio.
- `app/env.example.json` → copia a `app/env.json` con la URL y la clave anon de Supabase.
- Ninguno de los dos archivos se sube a git.

## 3. Correr en local
```powershell
npm install
```
```powershell
cd app; flutter run -d chrome --dart-define-from-file=env.json
```
Para probar la IA en local, en otra terminal ejecuta `vercel dev` (puerto 3000) y en `app/env.json` pon `"API_BASE": "http://localhost:3000"`.

## 4. Desplegar en Vercel
Producción: **https://willakuy.lat** (también responde https://willakuy.vercel.app). Vercel no tiene Flutter, así que la web se sube ya compilada.

### Automático (GitHub Actions)
Cuando un cambio llega a `main` y la revisión **Pruebas** pasa, `.github/workflows/desplegar.yml` compila la web y la sube a producción (unos 3 minutos). También se puede lanzar a mano en **Actions > Desplegar > Run workflow**.

Una vez, el dueño del repositorio guarda en **Settings > Secrets and variables > Actions** estos secretos:

| Secreto | De dónde sale |
|---|---|
| `VERCEL_TOKEN` | Vercel > Account Settings > Tokens (alcance: el equipo del proyecto) |
| `VERCEL_ORG_ID` | `orgId` en `.vercel/project.json` (después de `vercel link`) |
| `VERCEL_PROJECT_ID` | `projectId` en `.vercel/project.json` |
| `ENV_PROD_JSON` | el contenido completo de `app/env.prod.json` |

Con `ENV_PROD_JSON` también se genera `app/web/firebase-config.js` para las notificaciones web. Si falta algún secreto, el flujo no despliega: deja un aviso y termina sin error.

### A mano (desde la PC)

1. Una vez: `vercel link` y carga las variables de `.env.example` en **Settings > Environment Variables** (Production y Preview).
2. Una vez: copia `app/env.json` como `app/env.prod.json` (ignorado por git) y deja `"API_BASE": ""`.
3. Cada despliegue, desde la raíz:
```powershell
cd app; flutter build web --release --dart-define-from-file=env.prod.json; cd ..
```
```powershell
vercel pull --yes --environment=production
```
```powershell
vercel build --prod
```
```powershell
vercel deploy --prebuilt --prod
```
Vercel sirve `app/build/web` y las funciones `/api/*` en el mismo dominio.

## Avisos por correo (Resend + dominio propio)
Supabase llama a `/api/notificar` cada 10 minutos (pg_cron). La función junta los avisos nuevos de cada usuario con cuenta y le envía **un** correo. Los invitados no reciben correo. Cada usuario puede desactivarlos en **Perfil**.

1. Ejecuta `supabase/migraciones/004_avisos_correo.sql` en el SQL Editor.
2. En [resend.com](https://resend.com): crea la cuenta, agrega tu dominio en **Domains**, copia los registros DNS a tu proveedor del dominio y espera a que diga *Verified*. Luego crea una **API Key** (permiso *Sending access*).
3. En Vercel (Production y Preview) agrega:
   - `RESEND_API_KEY`: la clave de Resend.
   - `CORREO_REMITENTE`: p. ej. `Willakuy <avisos@tudominio.pe>` (debe ser del dominio verificado).
   - `NOTIFICAR_TOKEN`: el mismo valor que está en tu `.env.local`.
4. En el SQL Editor guarda ese mismo token en Vault (cámbialo por el valor real):
```sql
select vault.create_secret('VALOR_DE_NOTIFICAR_TOKEN', 'notificar_token');
```
5. Vuelve a desplegar. Para probar, como admin: `POST /api/notificar` con `{"prueba": "tu@correo.com"}`.

Ver ejecuciones: `select * from cron.job_run_details order by start_time desc limit 10;` y respuestas: `select * from net._http_response order by created desc limit 10;`

## Notificaciones push (Firebase Cloud Messaging, plan gratuito)
Android y web. Se usa el plan **Spark** de Firebase (gratis, sin tarjeta): no hay Cloud Functions, envía
`/api/notificar` desde Vercel con la API HTTP v1. Pasos (una vez):
1. En https://console.firebase.google.com crea un proyecto (sin Google Analytics) y en él:
   - una app **Android** con el paquete `pe.edu.unsch.willakuy` (no hace falta `google-services.json`);
   - una app **Web**;
   - en *Configuración del proyecto > Cloud Messaging > Certificados push web*, genera el par de claves (VAPID).
2. En `app/env.json` y `app/env.prod.json` completa `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`,
   `FIREBASE_API_KEY_WEB`, `FIREBASE_APP_ID_WEB`, `FIREBASE_API_KEY_ANDROID`, `FIREBASE_APP_ID_ANDROID` y
   `FIREBASE_VAPID_KEY` (datos públicos de *Configuración del proyecto > General*).
3. Copia `app/web/firebase-config.example.js` como `app/web/firebase-config.js` y completa los datos de la app web.
4. En *Configuración del proyecto > Cuentas de servicio*, genera una clave privada (JSON) y guárdala **completa**
   en Vercel como variable `FIREBASE_CUENTA_SERVICIO` (y en `.env.local` para probar). Es secreta: nunca en git.
5. Despliega y luego ejecuta `supabase/migraciones/012_notificaciones_push.sql` (tabla `dispositivos`, columna
   `avisos.push_en` y el disparador que llama a `/api/notificar` con `{"solo": "push"}` al nacer avisos).

La app pide permiso al seguir la primera convocatoria (una sola vez) y en Perfil hay un interruptor
«Notificaciones» por dispositivo. Al cerrar sesión, el dispositivo deja de recibir los avisos de esa cuenta.
Sin los datos de Firebase, la app funciona igual pero sin push.

## Recuperar contraseña (código por correo)
La app pide el correo, Supabase envía un **código de 6 dígitos** y el usuario lo escribe en la app (funciona igual en web y Android). En Supabase > Authentication > Email Templates > **Reset Password**, el correo debe incluir `{{ .Token }}` (el código). Puede dejar también el enlace `{{ .ConfirmationURL }}`. En modo demo el código es `123456`.

## 5. APK de Android
En `env.json` pon `"API_BASE": "https://TU-APP.vercel.app"` y luego:
```powershell
cd app; flutter build apk --release --dart-define-from-file=env.json
```

## Usuarios y roles
- **Invitado:** entra sin cuenta (usuario anónimo de Supabase). Puede ver todo y seguir convocatorias en ese dispositivo; si luego crea su cuenta, conserva sus seguimientos.
- **Usuario:** cuenta con correo y contraseña.
- **Administrador:** ve **Perfil > Panel de administración**, donde sube PDF o imágenes, los procesa con IA y gestiona convocatorias. El rol solo se asigna por SQL.
- En modo demo, cualquier correo que contenga `admin` entra como administrador.

## Cargar un documento real
Lo normal es usar el panel de administración. Para hacerlo por script:
1. Sube el PDF o la imagen a Storage, bucket `documentos`.
2. En la tabla `documentos` crea la fila con `titulo`, `convocatoria_id`, `archivo_path` (ruta en el bucket), `mime` y `fuente_url`.
3. Procésalo:
```powershell
curl.exe -X POST https://TU-APP.vercel.app/api/ingestar -H "Authorization: Bearer TU_ADMIN_TOKEN" -H "Content-Type: application/json" -d '{\"documento_id\":\"UUID\"}'
```
Si el PDF trae texto se extrae directo; si es escaneado o imagen, Gemini lo transcribe. Al quedar `listo`, se crean avisos para quienes siguen la convocatoria.

## Normas (leyes y reglamentos)
Para que el asistente responda preguntas sobre la carrera docente (escalas, cese, licencias...), las normas se cargan
como documentos de tipo `normativa` (aparecen en Documentos > Normas). Ya están la Ley N.° 29944 y su Reglamento
(D.S. N.° 004-2013-ED), textos actualizados del Congreso, y para las familias la norma de matrícula
(R.M. N.° 010-2026-MINEDU, que derogó la R.M. N.° 447-2020-MINEDU): matrícula, traslados, vacantes y gratuidad.
Revisa cada año si el MINEDU la modifica o reemplaza. Para sumar otra, descarga el PDF oficial y ejecuta:
```powershell
node scripts/cargar-norma.mjs ruta\norma.pdf https://url-oficial.pdf "Título" "Número" 2013-05-03 MINEDU
```

## Protección de datos y evaluación del asistente
- **DNI ocultos:** todo número suelto de 8 dígitos se guarda como `********` en el índice y nunca sale en una
  respuesta (`api/_lib/privacidad.js`). Para datos cargados antes: `node scripts/enmascarar-dni.mjs`.
  Los PDF originales no se modifican: no cargar expedientes de personal ni datos sensibles.
- **Registro de consultas** (migración 007): cada pregunta guarda estado, fuentes, tiempo y la valoración de
  1 a 5 estrellas (migración 008; indicador 9 del plan), sin identificar a la persona (hash).
  Se ve en **Panel de administración > Asistente**, con el promedio de utilidad (meta 4 de 5).
- **Modo solo búsqueda documental:** interruptor en el mismo panel (o `MODO_BUSQUEDA=1` en Vercel). El asistente
  deja de usar IA y solo lista documentos. Si la IA falla, la respuesta cae sola a este modo.
- **Evaluación (plan, 9.2):** arma el conjunto aprobado como `evaluacion/preguntas.csv` (ver `preguntas-ejemplo.csv`) y:
```powershell
node scripts/evaluar.mjs evaluacion/preguntas.csv
```
  Calcula los indicadores 1, 2, 4, 6, 7 y 8 y deja en `evaluacion/resultados/` un CSV para los evaluadores A y B.
- **Prueba de inyección de instrucciones:** `node scripts/probar-inyeccion.mjs` (4 casos con un documento trampa).

## Acervo documentario de la DREA (resoluciones, directivas y oficios)
Se importa lo que la DREA publica en https://dreayacucho.gob.pe/documentos (Resoluciones, Directivas y
Documentos de interés). Aparecen en **Documentos** con sus filtros y el asistente las usa como fuente.
Al leer cada documento, la IA decide su alcance:
- **General** (aprueba directivas, cronogramas, convocatorias, requisitos, comités...): se indexa completo,
  con un título claro (p. ej. "RDRS N° 01147-2026 — Aprueba el cronograma de adjudicación...").
- **Sobre una persona** (licencia, cese, reasignación, pago...): solo se guarda número, fecha y asunto sin
  nombres; el texto no se indexa y el PDF se abre en la web de la DREA.

Solo se une a una convocatoria que ya existe (nunca crea una). La revisión diaria va en la llamada de las
7 a. m. (hora de Lima) de `/api/importar-drea` (últimos 7 días). Carga inicial o de otros años, desde la PC:
```powershell
node scripts/importar-acervo.mjs 2025-01-01 0 --ver   # solo muestra qué importaría
node scripts/importar-acervo.mjs 2025-01-01           # importa
node scripts/importar-acervo.mjs 2024-01-01 0 --cat=3   # una categoría: 2 resoluciones, 3 directivas, 1 de interés
```
Si Gemini se niega a copiar un escaneo (bloqueo *RECITATION*: el texto ya circula en la web), guarda por página
una **ficha** con sus datos (fechas, artículos, requisitos...) en lugar del texto literal (`datos.texto_parafraseado`).
Desde la PC, los escaneos largos se leen hasta la página 48 (en Vercel, solo las 12 primeras). Para corregir:
```powershell
node scripts/reprocesar-acervo.mjs --sin-texto          # los generales que quedaron sin texto
node scripts/reprocesar-acervo.mjs ID --general         # uno que la IA tomó como "sobre una persona"
```

### Vigencia y número de documento (migración 008)
Cada documento tiene **vigencia**: vigente, modificado, sin efecto o derogado. Al procesar uno nuevo, la IA lista
qué documentos anteriores **modifica, deja sin efecto o deroga** en su parte resolutiva; se buscan por número
(misma entidad) y se marcan con la nota "Modificado por ...". La app lo muestra en la tarjeta del documento y el
asistente avisa si cita uno que ya no está vigente. El admin puede corregirlo en **Editar documento**.
La IA también separa el número propio del documento de los que cita; si no tiene, queda marcado "sin número".
Para los documentos cargados antes (usa solo el texto guardado, una llamada corta por documento):
```powershell
node scripts/completar-metadatos.mjs --ver --max=20   # prueba sin guardar
node scripts/completar-metadatos.mjs                  # completa los que faltan
```

## Búsqueda semántica (migración 009)
El asistente combina dos búsquedas (**híbrida**): la de texto completo y una por significado con vectores
(`pgvector` + `gemini-embedding-001`, 768 dimensiones). Así encuentra "traslado de matrícula" aunque pregunten
"me quiero cambiar de colegio". El modelo de embeddings es gratuito y tiene su propia cuota: no gasta las
consultas del asistente. Cada documento nuevo se vectoriza al procesarse; si en ese momento falla, la búsqueda
de texto sigue funcionando y el script lo completa después.
1. Ejecuta `supabase/migraciones/009_busqueda_semantica.sql` en el SQL Editor.
2. Vectoriza lo que ya existe (se puede cortar y volver a correr):
```powershell
node scripts/vectorizar.mjs --max=100   # prueba
node scripts/vectorizar.mjs             # todos los que faltan
```

## Modelos de respaldo de Gemini
En las horas de más demanda Gemini responde 503 (saturado). Cada modelo tiene su propia capacidad y cuota
gratuita, así que el asistente prueba una cadena de modelos (`CADENA_ASISTENTE` en `api/_lib/clientes.js`), cada uno
una vez, sin esperas y con un máximo de 9 s por intento: `gemini-3.5-flash-lite` → `gemini-3.1-flash-lite` →
`gemini-3.5-flash` → `gemini-3-flash-preview`. Se cambia con `GEMINI_MODELOS_ASISTENTE` (lista separada por comas);
un modelo retirado (404) también cede el turno al siguiente. Si todos fallan, muestra los documentos encontrados.
La ingesta y los scripts siguen alternando entre `GEMINI_MODEL` y `GEMINI_MODEL_RESPALDO` (por defecto
`gemini-3.5-flash`) con esperas más largas. Cada falla queda en los registros de Vercel (`vercel logs`, texto
«Gemini … falló»); el plan gratuito de Vercel los guarda poco tiempo, y la tabla `consultas` (`estado = busqueda`,
`modo = respaldo`) muestra cuándo el asistente no pudo responder.

## Conversaciones guardadas (migración 010)
Ejecuta `supabase/migraciones/010_conversaciones.sql` en el SQL Editor. Con cuenta registrada, el Asistente
guarda cada conversación (tabla `conversaciones`) y la muestra en «Tus conversaciones» en cualquier dispositivo;
en el celular, con el botón de historial. Cada usuario solo ve y borra las suyas (RLS); los invitados no guardan
nada. Sin la migración, las conversaciones duran solo mientras la app está abierta.

## Portada en tiempo real (migración 011)
Ejecuta `supabase/migraciones/011_portada_tiempo_real.sql` en el SQL Editor. La portada escucha los cambios
de `documentos` y `convocatorias` (Supabase Realtime) y, 3 s después del último cambio, vuelve a leer las cifras
y la convocatoria destacada. Además recarga cada 5 minutos por si se corta la conexión. Sin la migración solo
funciona la recarga cada 5 minutos.

## Compresión de PDF escaneados
Storage del plan gratuito tiene 1 GB. Después de leer un escaneo (el OCR usa el original), la ingesta guarda una
copia más liviana: las fotos de cada página bajan a ~150 dpi (lado mayor 1700 px, JPEG calidad 60). Se reemplaza
solo si ahorra 15 % o más y el PDF resultante abre con las mismas páginas; las imágenes de 1 bit (CCITT), con
transparencia o ya livianas no se tocan. Las imágenes se procesan con WebAssembly (`@jsquash/jpeg`, que es
MozJPEG, y `@jsquash/resize`), que funciona igual en Windows y en Linux, así que también comprime en Vercel.
Si `pdf-lib` o los `.wasm` no cargan, el archivo queda como llegó. Los `.wasm` se leen con rutas literales
(`new URL(..., import.meta.url)`) para que Vercel los detecte y los empaquete con la función.
Para los archivos que ya están en Storage:
```powershell
node scripts/comprimir-pdfs.mjs --ver                          # mide sin reemplazar
node scripts/comprimir-pdfs.mjs --respaldo=..\respaldo-pdf     # comprime y guarda los originales en la PC
```
El 7 de diciembre de 2026 se comprimieron 110 de 307 PDF: Storage pasó de 416 MB a 257 MB.

## Importación automática (DREA y UGEL)
Cada hora Supabase (pg_cron) llama a dos funciones, con el secreto `notificar_token` de Vault:
- **Minuto 5 → `/api/importar-drea`** (migración 005): lee https://dreayacucho.gob.pe/avisos.
- **Minuto 35 → `/api/importar-ugel`** (migración 006): lee las 11 UGEL de `api/_lib/ugel.js`.
  Una IA descarta lo que no interesa a docentes. Cada web se lee según cómo publica:

  | Lector | UGEL |
  |---|---|
  | `wordpress` (API de WordPress) | Huamanga, Huanca Sancos, Lucanas, Páucar del Sara Sara, Parinacochas |
  | `descargas` (Download Monitor) | Sucre |
  | `rss` (feed de Joomla) | La Mar, Huanta |
  | `gobpe` (buscador de gob.pe) | Cangallo, Víctor Fajardo, Vilcas Huamán |

Cada una revisa los últimos 3 días, descarga los archivos nuevos (PDF, Google Drive o imagen),
los procesa con IA, los une a una convocatoria de la misma entidad (o crea una) y los publica.
Por el límite de 60 s de Vercel, son hasta 3 archivos por llamada. Para cargas grandes, desde la PC:
```powershell
node scripts/importar-drea.mjs 2026-09-05
node scripts/importar-ugel.mjs 2026-09-05
node scripts/importar-ugel.mjs 2026-11-20 0 "" --ver   # solo muestra qué importaría
```
Para sumar otra fuente, agrégala a `FUENTES` en `api/_lib/ugel.js` con su `tipo`.
Archivos en Google Drive privados no se pueden descargar y se omiten.

## Reglas del equipo
- Solo datos sintéticos o documentos públicos. No guardar nombres ni DNI de postulantes.
- Las claves solo en variables de entorno.
- Commits pequeños y `git pull` antes de empezar cada tarea.
