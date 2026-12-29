# Soporte para proyecto aislado

Este directorio no es una migración oficial. Sus scripts pueden escribir datos y
objetos de prueba. Nunca usarlos en producción. Para la validación aislada de
las migraciones de preservación de combates, Challenges y notificaciones se
autoriza explícitamente Syzythos Test
`onirzzegblnexmhoecha`, únicamente mediante el runner restringido descrito en
[`../tests/README.md`](../tests/README.md). El soporte de navegador y el
fixture de proyecto vacío siguen rechazando ese proyecto.

Las utilidades para proyectos desechables rechazan producción y Test existente,
exigen un ref aislado válido y, antes de modificar datos, comprueban
que no exista `neo_main`. Los scripts posteriores al fixture exigen además el
marcador y que `neo_test` sea la única partida. El runner verifica el host,
TLS, dos conexiones y el marcador; no acepta parámetros en la URL de conexión.
Ninguno de estos controles sustituye la comprobación independiente del proyecto
en el Dashboard. PostgreSQL no proporciona por sí solo una identidad Supabase
verificable mediante una conexión genérica; el marcador es operativo. En
Syzythos Test no ejecutar los SQL directamente en el Editor: el runner valida
el host y el ref antes de conectar y exige TLS verificable. La migración
independiente no tiene un bloqueo de destino y no debe ejecutarse en producción
sin autorización expresa y el procedimiento revisado de `supabase/README.md`.

## Preparación

1. Confirmar el proyecto aislado nuevo en el Dashboard. Aplicar allí primero
   las migraciones oficiales y verificar su esquema.
2. Crear dos usuarios sintéticos en Auth y sus membresías `dm` y `player`; no
   copiar usuarios ni UUID de otro proyecto.
3. En una misma sesión y ejecución del SQL Editor, antes de cada archivo SQL
   de este directorio, configurar `muscules.isolated_project_ref` con
   `set_config` usando el ref confirmado manualmente. No guardar en Git la
   configuración de la sesión. Si el editor cambia de conexión, repetir la
   confirmación y configuración antes de ejecutar.
4. Ejecutar `fixtures/neo-test.sql` y después `identity.sql`. El primero exige
   una tabla de partidas vacía; el segundo exige exactamente el fixture
   inicial. No quitar los controles si fallan.

Ejecutar en la misma sesión que cada archivo, sustituyendo el marcador por el
ref aislado confirmado:

```sql
SELECT pg_catalog.set_config('muscules.isolated_project_ref', '<REF_AISLADO_CONFIRMADO>', false);
```

## Frontend aislado

Instalar `browser/install-wrappers.sql` solo en el proyecto confirmado. Expone
wrappers de test para las RPC de juego, challenges y notificaciones DM; no
instala wrappers para `neo_main`. La acción `migrate` del runner restringido
ejecuta primero la migración de preservación, luego
`20261229120000_challenges_v1.sql` y `20261229130000_dm_notifications_v1.sql`,
en ese orden. Para cada caso, usar `browser/snapshot.sql`
y, al terminar y cerrar las sesiones, `browser/restore.sql`. La restauración no
borra recibos. Los scripts abortan si la identidad de sesión y el marcador no
coinciden o si hay otras partidas.

Proporcionar por variables de entorno `MUSCULES_ISOLATED_PROJECT_REF` y
`MUSCULES_TEST_SUPABASE_PUBLISHABLE_KEY` del proyecto aislado y ejecutar:

```sh
node supabase/test-support/browser/serve.mjs
```

El servidor escucha en `127.0.0.1`, construye la URL únicamente a partir del
ref permitido, rechaza claves secretas y sirve `neo_test` con RPC `test_*`.
Una clave publishable moderna no contiene un ref verificable localmente: el
operador debe confirmar su origen. El cliente de producción no se modifica.
Detener el servidor y retirar las variables al terminar.

Las pruebas SQL y de concurrencia tienen instrucciones adicionales en
[`../tests/README.md`](../tests/README.md).
