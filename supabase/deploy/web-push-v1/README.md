# Despliegue manual de Web Push V1

Según confirmación de producto, las tres migraciones ya se instalaron en
producción, el postflight de funciones e infraestructura fue aprobado y
`push-test` se desplegó con Verify JWT activado. **No vuelvas a ejecutar las
migraciones instaladas en producción.** Los pasos anteriores al despliegue de
la función se conservan como referencia; la publicación del frontend y la
prueba real de entrega siguen pendientes.

Confirma la autorización antes de cada acción. El procedimiento no usa CLI.
Identifica en el Dashboard el proyecto Syzythos de producción
`kooaebewhqljmqzkqrgr`; los resultados SQL no demuestran por sí solos el
proyecto. Nunca ejecutes el baseline ni un reset.

Las tres migraciones son transaccionales **por separado**: si una falla, las
anteriores pueden seguir instaladas. No se modifican las funciones existentes
del juego ni sus datos; la tercera migración agrega triggers a `game_state`,
recibos y notificaciones. No se generan eventos retroactivos. Las pruebas
aisladas previas no sustituyen una entrega real en producción.

## 1. Preparación y preflight

1. Coordina una ventana de mantenimiento: Neo y Cherry cierran todas las
   pestañas y PWA. Pausa cualquier otro cliente o proceso que escriba en el
   juego, incluidos integraciones y tareas programadas existentes. Mantén
   detenidas las escrituras hasta comparar los respaldos en el paso 4.
   No basta con cerrar solo la ventana del administrador.
2. Verifica en **Edge Functions → Secrets**, sin revelar valores, que existen
   `VAPID_PRIVATE_KEY`, `VAPID_PUBLIC_KEY` y `VAPID_SUBJECT`. La misma clave
   pública debe estar en GitHub **Settings → Secrets and variables → Actions →
   Variables**, como `VAPID_PUBLIC_KEY`. No regeneres las claves. No pongas la
   privada en GitHub, SQL, frontend, logs, capturas ni este chat.
3. En **SQL Editor**, con el rol `postgres`, ejecuta
   [`01_preflight.sql`](./01_preflight.sql). Todas las filas deben ser `true`.
   Cualquier error, `false` o colisión detiene el despliegue. El preflight
   comprueba, entre otros, la versión `_write_state` de Bestiario, la
   infraestructura de Challenges y el trigger de notificaciones. No demuestra
   que todas las acciones o entregas funcionen en producción.
4. Comprueba en **Integrations → Cron → Jobs** que no existe un job
   `syzythos-push-queue` activo. Si existe uno inesperado, detente e
   investígalo; no lo sobrescribas.

## 2. Respaldo previo

Con el tráfico pausado, ejecuta por separado cada consulta de
[`02_respaldo.sql`](./02_respaldo.sql). Exporta los resultados completos del
estado `neo_main`, todos los recibos y todas las notificaciones internas; exporta
también las definiciones, triggers, permisos, políticas, restricciones e
índices. Guarda por separado las tres filas finales de recuentos y huellas.

Los resultados contienen datos privados. Descárgalos a almacenamiento privado
fuera del repositorio, no los compartas en chat ni servicios externos y
verifica que la exportación no haya truncado filas o valores JSON. Contrasta los
recuentos exportados con los recuentos SQL; si el editor limita filas, exporta
en páginas completas y verifica cada página. Conserva una copia legible e
íntegra antes de continuar. Las huellas sirven para comparar, **no reemplazan**
el respaldo. Al repetirlas, utiliza la misma configuración de zona horaria de
la sesión SQL, porque los datos incluyen fechas.

## 3. Migraciones

En **SQL Editor**, ejecuta el contenido completo de cada archivo, uno por uno,
y espera confirmación de éxito antes del siguiente:

1. [`20261229140000_web_push_subscriptions_v1.sql`](../../migrations/20261229140000_web_push_subscriptions_v1.sql)
2. [`20261229150000_web_push_delivery_v1.sql`](../../migrations/20261229150000_web_push_delivery_v1.sql)
3. [`20261229160000_web_push_events_v1.sql`](../../migrations/20261229160000_web_push_events_v1.sql)

No ejecutes fragmentos sueltos. Si falla alguna, detente: no vuelvas a ejecutar
las anteriores ni declares que todo se revirtió. Identifica cuáles finalizaron
antes de decidir si completar o seguir el rollback parcial del paso 8.

## 4. Postflight antes de reabrir el juego

Ejecuta [`03_postflight.sql`](./03_postflight.sql). Esperado: 14 funciones con
`source_ok`, `security_ok` y `grants_ok` verdaderos, y todas las comprobaciones
restantes verdaderas. Compara los recuentos y huellas finales de `neo_main`,
recibos y notificaciones con los de `02_respaldo.sql`: deben coincidir mientras
el tráfico está pausado. Repite las consultas de metadatos de `02_respaldo.sql`
y compara los objetos previos con el respaldo; los únicos triggers nuevos deben
ser los tres de Web Push. Detente ante cualquier diferencia inesperada.

## 5. Desplegar la función y publicar la PWA

1. En **Edge Functions → Deploy a new function → Via Editor**, crea `push-test`.
   Copia el contenido completo de
   [`index.ts`](../../functions/push-test/index.ts) en el editor y despliega.
   Si el editor no puede resolver sus imports npm, detente y revisa el error;
   no introduzcas dependencias ni sustituciones improvisadas. Conserva la
   verificación JWT del gateway activada. La prueba valida adicionalmente el
   JWT del usuario y su membresía; la ruta `/queue` valida un secreto propio.
   Supabase proporciona `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` a la
   función: no copies la clave de servicio a SQL, Cron, GitHub ni frontend.
2. Una vez autorizada la publicación del código aprobado mediante el proceso
   habitual de GitHub, publica Pages desde `main`. El workflow
   [pages.yml](../../../.github/workflows/pages.yml) se ejecuta en pushes a
   `main`/`master` o manualmente; confirma que termine correctamente y que
   `VAPID_PUBLIC_KEY`, `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY` sean las
   variables públicas esperadas. Esta guía no crea commits, PR ni merges.
3. Cierra ventanas antiguas y abre la PWA publicada en Android. Entra con una
   cuenta autorizada y activa push voluntariamente. Verifica que el interruptor
   quede activo. El permiso concedido por sí solo no confirma una suscripción.
   Durante esta prueba mantén pausadas las acciones de juego y otros clientes.

## 6. Prueba real antes de activar Cron

Para comprobar recepción con la app cerrada, cierra la PWA en el Android
destinatario. En otro navegador abre el juego publicado, inicia sesión con la
misma cuenta y ejecuta en su consola:

```js
const { getSupabaseClient } = await import('./supabase-client.js');
const { data, error } = await (await getSupabaseClient()).functions.invoke('push-test', { body: {} });
console.log(error ? 'Falló la prueba de push.' : data);
```

No copies tokens ni secretos. La prueba usa un mensaje fijo y determina el
destinatario desde la sesión; envía a los dispositivos registrados de esa
cuenta. `sent` significa aceptación del proveedor, no entrega: confirma además
que Android muestre la notificación con el juego cerrado y que al pulsarla se
abra la pantalla correcta. `expired` indica suscripciones eliminadas y `failed`
indica fallos. Si los tres contadores son cero, no hay suscripción válida.
Un 429 requiere esperar al menos un minuto. Si falla, detente y revisa logs sin
exponer datos sensibles. No actives Cron hasta que la prueba sea satisfactoria.

## 7. Configurar y activar el procesador automático

1. Confirma que están disponibles **Supabase Cron**, `pg_cron`, `pg_net` y
   Vault; si hay que habilitar alguna extensión, hazlo solo con autorización.
   Confirma que solo administradores y servicios de confianza pueden leer Vault
   y las colas de `pg_net`: los encabezados, incluido el secreto del worker,
   pueden estar temporalmente visibles a roles con acceso a dichas colas.
   Consulta la [advertencia de Supabase sobre pg_net](https://supabase.com/kb/troubleshooting/database-roles-can-read-request-headers-queued-by-pg_net-ad6357):
   sus permisos son una restricción de la plataforma, no se deben modificar
   arbitrariamente. Si los roles no confiables tienen acceso, no actives el
   procesamiento; evalúa otra arquitectura antes de continuar.

   Como comprobación adicional de solo lectura, después de confirmar que existen
   las extensiones, consulta los privilegios efectivos sin mostrar contenido:

   ```sql
   SELECT n.name, c.oid IS NOT NULL AS existe,
     coalesce(has_table_privilege('anon', c.oid, 'SELECT'), false) AS anon_lee,
     coalesce(has_table_privilege('authenticated', c.oid, 'SELECT'), false) AS authenticated_lee,
     coalesce(has_table_privilege('service_role', c.oid, 'SELECT'), false) AS service_role_lee
   FROM (VALUES ('vault.decrypted_secrets'), ('net.http_request_queue'),
     ('net._http_response')) n(name)
   LEFT JOIN pg_catalog.pg_class c ON c.oid = pg_catalog.to_regclass(n.name);
   ```

   Las tres relaciones deben existir y `anon_lee` y `authenticated_lee` deben
   ser `false`. Revisa además roles heredados, permisos de esquema y accesos
   indirectos; este SELECT no demuestra por sí solo que sean seguros.
2. Con un gestor de contraseñas genera un secreto aleatorio independiente de
   VAPID, de al menos 32 caracteres. En **Edge Functions → Secrets**, guárdalo
   como `PUSH_QUEUE_WORKER_SECRET`. En la interfaz de Vault del mismo proyecto,
   guarda el mismo valor como `push_queue_worker_secret`. Guarda también
   `https://kooaebewhqljmqzkqrgr.supabase.co` como `push_project_url` y la clave
   pública del proyecto como `push_publishable_key`. No escribas el secreto
   en SQL, logs, navegador, Git ni chat; no uses la clave `service_role`.
   Si el Dashboard no ofrece creación segura en Vault, detente en lugar de
   pegar el secreto en SQL. No muestres `vault.decrypted_secrets`.
3. En **Integrations → Cron → Jobs → Create job**, crea
   `syzythos-push-queue`, frecuencia `* * * * *`, tipo **SQL**, con este
   comando. Crear el job puede activarlo inmediatamente, por eso va después de
   la prueba real:

   ```sql
   SELECT net.http_post(
     url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'push_project_url')
       || '/functions/v1/push-test/queue',
     headers := jsonb_build_object(
       'Content-Type', 'application/json',
       'apikey', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'push_publishable_key'),
       'x-push-worker-secret', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'push_queue_worker_secret')
     ),
     body := '{}'::jsonb,
     timeout_milliseconds := 45000
   );
   ```

   Según la [documentación de Supabase sobre cabeceras](https://supabase.com/docs/guides/functions/auth-headers),
   el gateway acepta la clave publishable en `apikey` por compatibilidad; esa
   clave no autentica al worker. La autorización real de `/queue` es el secreto
   independiente. Si el gateway responde 401, detente y revisa la configuración;
   no desactives la verificación JWT ni expongas credenciales como solución
   improvisada. La prueba del usuario sigue requiriendo su JWT.
4. Verifica historial del job, respuesta HTTP y logs de la Edge Function sin
   revelar encabezados o secretos. Que `net.http_post` devuelva un ID solo
   significa que se encoló la solicitud, no que la función la haya procesado.
   Consulta únicamente conteos, sin endpoints ni claves:

   ```sql
   SELECT state, count(*) FROM private.push_deliveries GROUP BY state ORDER BY state;
   ```

   Reanuda el juego y comprueba, mediante una acción real autorizada, la
   entrega al destinatario correcto. Las notificaciones internas siguen
   funcionando independientemente de push.

La cola toma una instantánea de dispositivos en el momento del evento. Si se
elimina o actualiza una suscripción antes del envío, se omite. Se reclaman hasta
10 entregas por ejecución. Se marca `attempted` antes de contactar al proveedor
y no se reintenta automáticamente: un fallo o interrupción puede perder un
aviso; `failed` y `attempted` requieren revisión. Evita reenviar manualmente
sin investigar, pues el proveedor podría haber aceptado el mensaje.

## 8. Detener o revertir

**Parada rápida sin perder progreso:** desactiva `syzythos-push-queue` desde
Cron y espera las ejecuciones en curso. Esto detiene envíos automáticos, pero
los triggers siguen registrando eventos y entregas pendientes: no equivale a
desactivar la generación. Si se reactiva, podrían enviarse avisos atrasados;
revísalos antes. La ruta de prueba de la función también sigue operativa.
Desplegar una versión anterior del frontend por sí solo tampoco detiene Cron.

Para un rollback completo, primero decide expresamente qué hacer con la cola,
avisa a los usuarios y, con el backend aún instalado, desactiva push desde el
interruptor en cada dispositivo. Detén Cron y espera toda función en curso;
pausa las escrituras del juego y vuelve a respaldar estado, recibos y
notificaciones con [`02_respaldo.sql`](./02_respaldo.sql). Exporta todas las
tablas existentes de [`04_respaldo_push_para_rollback.sql`](./04_respaldo_push_para_rollback.sql):
contienen endpoints y claves sensibles. En una instalación parcial ejecuta solo
las consultas correspondientes a las tablas presentes. Compara cada cantidad
exportada y protege los archivos fuera de Git.

Si hay datos push, [`05_rollback.sql`](./05_rollback.sql) aborta por defecto.
Solo tras respaldar y autorizar explícitamente la pérdida de **suscripciones,
límites, eventos y entregas push**, cambia `v_confirm_loss := false` a `true`
en la copia que ejecutarás. Ejecuta el script completo una sola vez; bloquea
tablas, comprueba los objetos esperados y revierte en orden inverso sin
`CASCADE`. Un error revierte toda su transacción; no fuerces borrados. Admite
instalaciones parciales siempre que no haya colisiones inesperadas. No elimina
ni restaura `game_state`, recibos o notificaciones internas.

Ejecuta [`06_verificar_rollback.sql`](./06_verificar_rollback.sql) y únicamente
el último SELECT de huellas de `03_postflight.sql`; compara con el respaldo
inmediatamente anterior al rollback. Retira o desactiva la Edge Function y
publica la versión anterior del frontend mediante el proceso autorizado.
Los dispositivos no desactivados conservarán suscripciones locales obsoletas;
no prometas que su interruptor o cierre de sesión funcionarán con las RPC
eliminadas. No borres secretos VAPID compartidos sin decisión explícita.

### Recuperación de datos, separada del rollback

No restaures automáticamente el respaldo antiguo: sobrescribiría progreso
posterior. Si se detecta pérdida real, mantén el juego pausado, exporta primero
el estado actual y sus recibos y notificaciones, y compara ambos conjuntos de
forma privada. Determina qué registros faltan y solicita autorización para un
plan de recuperación específico que preserve el progreso posterior y la
idempotencia. Una restauración integral/PITR también puede deshacer cambios
posteriores y requiere una decisión independiente. Los respaldos de datos push
no se importan automáticamente: pueden contener suscripciones ya caducadas.

## Referencias

- [Edge Functions desde el Dashboard](https://supabase.com/docs/guides/functions/quickstart-dashboard)
- [Cron desde el Dashboard](https://supabase.com/docs/guides/cron/quickstart)
- [Supabase Vault](https://supabase.com/docs/guides/database/vault)
