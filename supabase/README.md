# Backend V1 de Muscules

El frontend usa Supabase Auth y siete RPC para leer y modificar la partida.
`public.game_state.data` contiene el héroe, inventario, encuentro actual y
batallas por UUID. `public.game_members` asigna a cada usuario el rol `dm` o
`player`; las RPC públicas apuntan a `neo_main`. Las escrituras del juego
ocurren mediante RPC, no mediante permisos directos del navegador.

Las migraciones contienen solo estructura y lógica. No crean usuarios,
partidas, estadísticas ni historial. `test-support/` contiene datos y utilidades
sintéticas y nunca forma parte de una instalación oficial.

## Alcance y estado

La comparación estática de las 28 funciones con una exportación de producción
en PostgreSQL 17.12 confirmó sus cuerpos y atributos principales. Las tablas,
políticas y permisos nuevos reflejan los metadatos exportados. Todavía falta
validar la instalación completa en un proyecto nuevo y aislado; en particular,
los privilegios predeterminados, membresías de roles, configuración de Auth,
propietario del esquema `private` y objetos ajenos a la auditoría no están
completamente verificados. La instalación desde cero es deuda técnica no
bloqueante para esta consolidación, no una validación ya realizada. No se
debe declarar equivalencia completa antes de esa validación.

## Instalación en un proyecto nuevo (pendiente de validación)

El siguiente procedimiento es una referencia para una validación futura,
previa autorización; todavía no ha sido probado de extremo a extremo.

1. Usar un proyecto Supabase dedicado, vacío de objetos Muscules, distinto de
   producción y de cualquier proyecto de prueba existente. Confirmar su
   identidad en el Dashboard antes de conectarse.
2. Verificar que existen `auth.users`, `auth.uid()` y los roles `postgres`,
   `anon`, `authenticated` y `service_role`. El ejecutor debe ser `postgres`;
   las funciones `SECURITY DEFINER` y las tablas auditadas pertenecen a ese
   propietario. La configuración de Auth y las URLs de redirección se eligen
   para el nuevo proyecto; no copiar claves, usuarios ni ajustes privados.
3. Confirmar que no existen `public.game_state`, `public.game_members` ni el
   esquema `private`. El baseline aborta ante una colisión. También requiere
   que los permisos efectivos del esquema `public` coincidan con lo auditado.
4. Aplicar las migraciones a ese proyecto nuevo, en orden:
   - `20261120140000_v1_public_schema.sql`
   - `20261120142706_secure_game_rpc.sql`
   - `20261120204500_fix_to_jsonb_text_literals.sql`
   - `20261120210000_v1_permissions.sql`
   - `20261221220000_preserve_battle_results.sql` (cambio posterior a V1,
     pendiente de aplicar y validar)
5. Comparar definiciones, propietarios, restricciones, índices, triggers,
   políticas, RLS y permisos efectivos con la referencia auditada. El
   `service_role` auditado tiene `TRUNCATE`, `REFERENCES`, `TRIGGER` y
   `MAINTAIN` sobre las tablas públicas, pero no `SELECT`, `INSERT`, `UPDATE`
   ni `DELETE`. `MAINTAIN` requiere PostgreSQL 17 o posterior. Conservar lo
   observado no implica que esos permisos sean una recomendación general.

`config.toml` identifica solo la configuración local de la CLI; no contiene un
ref remoto. La instalación y compatibilidad con la versión concreta de la CLI
deben validarse en el entorno aislado.

## Aprovisionamiento separado

Después de instalar y verificar la estructura:

1. Crear las cuentas necesarias mediante Supabase Auth usando un canal privado;
   no incluir credenciales, correos ni UUID reales en Git, logs o ejemplos.
2. Asignar los roles `dm` y `player` en `public.game_members` mediante un
   administrador autorizado. Cada `user_id` debe existir en `auth.users`.
3. Aprovisionar por separado `public.game_state` con id `neo_main` y un objeto
   `data` válido para la partida autorizada. Debe contener `schemaVersion: 1`,
   `revision` entera no negativa, `hero` con `hp`, `maxHp`, `atk`, `xp`
   enteros válidos (`0 <= hp <= maxHp <= 10000`, `maxHp >= 1`,
   `0 <= atk <= 10000`, `0 <= xp <= 2147483647`), `inventory` como arreglo
   de hasta 15 IDs existentes en el catálogo, `battles` como objeto y
   `currentEncounter` como `null` u objeto válido. Para una partida nueva sin
   historial, usar inventario y batallas vacíos y encuentro `null`. No usar
   valores ficticios para inicializar una partida real.
4. Verificar sesión y acceso de cada rol. El esquema por sí solo no crea una
   partida jugable. La lectura del estado y las mutaciones conservan las
   políticas y RPC oficiales.

Para un entorno de prueba, usar únicamente los fixtures e instrucciones de
[`test-support/README.md`](./test-support/README.md).

## Historial de migraciones

Producción no tiene `supabase_migrations.schema_migrations` según la auditoría.
Las migraciones de este directorio son una línea base para proyectos nuevos:
**no ejecutar `db push`, `db reset` ni este baseline contra producción**.
Registrar una línea base como aplicada o modificar la tabla de historial
requiere una decisión, conciliación y autorización separadas. Futuras
migraciones deben ser incrementales, revisadas y validadas primero en un
proyecto aislado. Los instaladores manuales históricos no son migraciones.

La migración incremental del bestiario protege los resultados terminales y
evita eliminar encuentros durante las escrituras mediante RPC. Permite
actualizar otros campos, como `claimed`. No protege escrituras directas de
administradores privilegiados y todavía no se ha aplicado ni validado en
Supabase. Su aplicación futura requiere revisión y autorización separadas;
no ejecutar el baseline de V1 sobre un proyecto ya existente.

## Procedimiento propuesto para la migración del bestiario

**Pendiente de autorización:** la migración no se ha ejecutado ni validado en
Supabase. El intento de acceso a Syzythos Test se detuvo por un certificado TLS
no verificado. Pasar las pruebas con mocks no valida el SQL. La migración
reemplaza dos funciones privadas para todo el proyecto, no solo para `neo_main`.

1. Antes de cualquier escritura, confirmar en el Dashboard que el SQL Editor
   pertenece a producción `kooaebewhqljmqzkqrgr` y pausar el tráfico y las
   acciones de Neo y Cherry. Una variable de sesión o el nombre de la base no
   demuestran por sí solos la identidad del proyecto.
2. Conservar, fuera del repositorio y en almacenamiento privado, los resultados
   completos de estas consultas de solo lectura. La primera contiene datos de
   la partida; no compartirlos en el PR ni en el chat:

   ```sql
   SELECT id, data, updated_at
   FROM public.game_state
   WHERE id = 'neo_main';
   ```

   ```sql
   SELECT p.oid::regprocedure AS signature,
          pg_catalog.pg_get_functiondef(p.oid) AS definition,
          pg_catalog.pg_get_userbyid(p.proowner) AS owner,
          p.prosecdef, p.proconfig, p.proacl
   FROM pg_catalog.pg_proc AS p
   WHERE p.oid IN (
     pg_catalog.to_regprocedure('private._write_state(text,jsonb)'),
     pg_catalog.to_regprocedure('private._player_use_item(text,uuid,integer,integer,uuid)')
   )
   ORDER BY signature;
   ```

   Verificar una sola fila `neo_main`, ambas definiciones completas, fecha,
   propietario, `SECURITY DEFINER`, `search_path` y permisos. Guardar cada
   `definition` como SQL íntegro, conservar también sus metadatos y comprobar
   la integridad de los respaldos antes de continuar. Confirmar que los cuerpos
   coinciden con la versión esperada y que la rama de `_player_use_item` que
   cambia `hp` a `time` coincide exactamente una sola vez con la migración.
   Si algo difiere o hay tráfico durante el respaldo, detenerse.
3. Solo tras una nueva autorización, ejecutar completo y una sola vez
   `20261221220000_preserve_battle_results.sql` en el SQL Editor confirmado.
   El archivo ya contiene `BEGIN` y `COMMIT`; no ejecutar partes por separado,
   otras migraciones ni `db push/reset`. Ante un error, confirmar que la
   transacción se revirtió; si la conexión se interrumpe durante `COMMIT`,
   inspeccionar las definiciones antes de reintentar.
4. Antes de reanudar el tráfico, verificar en modo de solo lectura las dos
   definiciones, propietario, configuración y permisos, y que `neo_main`
   sigue coincidiendo con el respaldo. No realizar pruebas destructivas.

### Reversión

Si la transacción aún no confirmó, ejecutar `ROLLBACK` en la misma sesión.
Después de un `COMMIT`, pausar de nuevo el tráfico, respaldar el estado actual
y, previa autorización, preparar un único script con `BEGIN;`, las dos
definiciones `CREATE OR REPLACE FUNCTION` guardadas, comprobaciones SQL que
aborten con una excepción si las firmas, propietario, configuración o ACL no
coinciden con el respaldo, y `COMMIT;`. Revisar el script completo antes de
ejecutarlo de una vez; no depender de que el SQL Editor conserve la sesión
entre ejecuciones. Ante cualquier duda, no ejecutarlo.
Verificar las definiciones y permisos después de confirmar. Restaurar funciones
no restaura datos: no sobrescribir `neo_main` con el respaldo antiguo, pues
podría perder progreso posterior. Una recuperación de datos, si fuera
necesaria, requiere una decisión y autorización independientes.

## Pruebas y publicación

[`tests/README.md`](./tests/README.md) describe integración y concurrencia.
Ninguna prueba SQL o de concurrencia debe apuntar a producción. El ensamblador
de GitHub Pages usa una lista explícita y no incluye este directorio; el único
archivo de configuración que publica es el `supabase-config.js` generado con
URL y clave públicas.
