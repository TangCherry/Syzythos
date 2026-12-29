# Pruebas del backend V1

Las pruebas escriben datos sintéticos y requieren dos usuarios Auth de prueba
con roles `dm` y `player`. Nunca copiar datos o credenciales de producción.
Para Syzythos Test, seguir exclusivamente el procedimiento restringido de abajo.
Para un proyecto desechable distinto, consultar
[`../test-support/README.md`](../test-support/README.md).

## Syzythos Test: validación pendiente

No ejecutar todavía: requiere autorización posterior. La migración cambia dos
funciones privadas del proyecto completo, aunque las pruebas solo escriban en
`neo_test`. Producción `kooaebewhqljmqzkqrgr` está prohibida.

1. Confirmar en el Dashboard el ref `onirzzegblnexmhoecha`, detener tráfico y
   otras pruebas, y comprobar que la conexión y los usuarios Auth pertenecen
   a Test. Usar una URL PostgreSQL directa o session pooler del proyecto Test,
   con puerto 5432, sin parámetros. Configurar privadamente
   `SUPABASE_TEST_DB_URL`, `MUSCULES_ISOLATED_PROJECT_REF` con ese ref y
   `MUSCULES_TEST_BACKUP_PATH` con una ruta absoluta nueva fuera del repositorio.
   No pegar credenciales en comandos, logs ni archivos versionados.
2. Ejecutar `node supabase/test-support/run-authorized-test.mjs inspect`.
   Sus consultas son de solo lectura: verifican base, propietario, RLS,
   permisos, roles, fila, marcador, los cuerpos de las dos funciones de la
   migración de preservación y la presencia/ausencia completa de los 17 objetos
   de Challenges y notificaciones. Si aparecen objetos parciales o hay
   discrepancias, detenerse.
3. Ejecutar el mismo comando con `backup`. Se crea exclusivamente un archivo
   privado nuevo con `neo_test`, `updated_at`, las definiciones, propietarios,
   configuración y ACL de ambas funciones y el estado inicial de los objetos de
   Challenges/notificaciones. Guardarlo de forma segura.
4. Si el fixture sintético exacto coincide y el marcador está ausente, ejecutar
   con `prepare`; si ya existe y coincide, omitirlo. El runner no crea ni
   reemplaza `neo_test`. Si no coincide el fixture, detenerse y solicitar una
   decisión independiente; no ejecutar el fixture de proyecto vacío.
5. Ejecutar con `migrate` y luego con `integration`. `migrate` comprueba el
   respaldo, aplica en una transacción la migración de preservación (si ya está
   instalada, la vuelve a verificar sin cambiar su resultado), seguida por
   `20261229120000_challenges_v1.sql` y
   `20261229130000_dm_notifications_v1.sql`. Después verifica RPCs, permisos,
   RLS, unicidad, trigger y estado de `neo_test`. `integration` comprueba esos
   objetos y revierte la prueba SQL, incluidos sus recibos y notificaciones.
6. Ejecutar `npm run test:concurrency` con las mismas variables y luego el
   runner con `verify`. La concurrencia restaura `neo_test` y borra solo los
   recibos generados por esa ejecución; `verify` compara datos y `updated_at`
   con el respaldo. El marcador permanece instalado. Si falla o se interrumpe
   la limpieza, detenerse y revisar el respaldo antes de cualquier restauración
   manual. Si se pierde la conexión durante un `COMMIT`, el resultado puede ser
   incierto: inspeccionar el proyecto antes de reintentar. Retirar las variables
   y proteger el respaldo al terminar.

El runner de Test valida host/ref, usuario, puerto y TLS antes de ejecutar SQL,
además de los controles de base, marcador, roles y fila. Los SQL independientes
y la migración **no** autentican por sí mismos el proyecto y no deben ejecutarse
manualmente en Test ni en producción sin autorización expresa y el procedimiento
revisado. El runner no protege operaciones ajenas ejecutadas directamente por
un administrador. No ejecutar el baseline,
`db push` ni `db reset` en Test.

## Integración SQL

Solo para un proyecto desechable distinto de Syzythos Test, en la misma sesión
de SQL del proyecto aislado, configurar
`muscules.isolated_project_ref` con el ref confirmado en el Dashboard y
ejecutar completo `secure_game_rpc.integration.sql`. El script exige el
marcador coincidente, rechaza el ref de producción y `neo_main`, exige el
fixture inicial y termina con `ROLLBACK`. No ejecutar si alguna comprobación
falla. El ref configurado y el marcador no demuestran por sí solos la
identidad del servidor: confirmar el destino fuera de SQL es obligatorio.
Las pruebas incluyen inmutabilidad de resultados terminales, conservación del
historial, reintentos y reclamaciones, el intento de revivir una derrota por
HP vencida, los flujos de Challenges (roles, instancia, transiciones,
recompensas, XP y preservación de batallas) y el acceso/lectura de las
notificaciones privadas de Cherry. Los fixtures escriben directamente solo
dentro de la transacción aislada; `ROLLBACK` revierte todos los cambios.

## Concurrencia

El runner necesita dos conexiones PostgreSQL independientes y permisos de
administración para restaurar el fixture y borrar solo sus propios recibos.
Instalar las dependencias del repositorio y proporcionar las variables:

- `MUSCULES_ISOLATED_PROJECT_REF`: ref del proyecto desechable confirmado o el
  ref explícito de Syzythos Test.
- `SUPABASE_TEST_DB_URL`: URL PostgreSQL directa o session pooler del mismo
  proyecto, puerto 5432, base `postgres`, sin parámetros ni fragmento.

Introducir la URL de manera privada, sin pegarla en el repositorio ni en logs.
Ejecutar `npm run test:concurrency` y retirar las variables al terminar.
El runner valida el host/ref y TLS, rechaza producción y acepta Test únicamente
con su ref y URL exactos,
comprueba el marcador desde ambas sesiones, exige `neo_test` como única fila y
el fixture exacto, y se detiene antes de escribir ante cualquier discrepancia.
No ejecutarlo simultáneamente con tráfico de la app ni otras pruebas.

La prueba verifica un turno idempotente, una carrera de reclamación, envíos y
respuestas concurrentes de challenges con una sola notificación, y una
finalización concurrente con XP único. Restaura el estado y elimina únicamente
los recibos y la notificación generados por su ejecución. Si la restauración
falla, detenerse y revisar el proyecto aislado manualmente.

El runner restringido y las migraciones de Challenges/notificaciones todavía
no se han ejecutado en Syzythos Test. Las verificaciones locales no sustituyen
esa validación.
