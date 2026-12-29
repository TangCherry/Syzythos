# Despliegue manual: Challenges V1 y notificaciones

Las dos migraciones ya se instalaron en producción y se aprobaron el preflight
y las verificaciones posteriores, según confirmación de producto. El orden de
ejecución se conserva como referencia histórica: **no volver a ejecutar las
migraciones instaladas en producción**. Se aceptó el riesgo residual de no
haber ejecutado integración SQL en Test; las verificaciones posteriores no
demuestran el comportamiento bajo concurrencia.

## Antes de comenzar

- Confirmar en el Dashboard, independientemente del SQL, que el proyecto es
  Syzythos de producción `kooaebewhqljmqzkqrgr`. Un nombre de base o variable
  de sesión no acredita la identidad del proyecto.
- Pausar Neo, Cherry y cualquier otro escritor/cliente durante TODO el
  procedimiento, incluidos respaldo y verificación. Evitar otras operaciones
  administrativas concurrentes. No reanudar si algún resultado falla.
- Usar el SQL Editor como `postgres`. Nunca ejecutar el baseline, `db push`
  ni `db reset` en este proyecto.
- Respaldos: exportar resultados completos a almacenamiento privado, fuera de
  Git, y comprobar que no estén truncados. Contienen datos sensibles; no
  compartirlos en chat ni en el repositorio. Registrar fecha e identidad del
  proyecto. Pausar el tráfico permite que las exportaciones separadas sean
  coherentes; no dependen de que el editor mantenga una sesión.

## Orden exacto de ejecución

1. Ejecutar completo [`01_preflight.sql`](./01_preflight.sql). Debe devolver
   exactamente 14 filas, todas `true`. Un error, una fila ausente o cualquier
   `false` detiene el despliegue. Los identificadores MD5 comparan los cuerpos
   locales exactos de las funciones, incluyendo el `_write_state` de Bestiario;
   una diferencia de formato también detiene la operación y requiere revisión.
   Esta comprobación no valida todos los privilegios predeterminados ni la
   identidad remota del proyecto.
2. En [`02_backup.sql`](./02_backup.sql), seleccionar y ejecutar cada `SELECT`
   por separado; exportar ambos resultados íntegros. Debe haber exactamente una
   fila `neo_main`; el segundo resultado son todos sus recibos, posiblemente
   vacío. Verificar que se han guardado `data`, `updated_at` y todas las
   columnas de los recibos. No continuar si no se puede comprobar el respaldo.
3. Ejecutar completo
   [`20261229120000_challenges_v1.sql`](../../migrations/20261229120000_challenges_v1.sql)
   en una sola ejecución. Esperar confirmación de `COMMIT`.
4. Ejecutar completo
   [`20261229130000_dm_notifications_v1.sql`](../../migrations/20261229130000_dm_notifications_v1.sql)
   en otra ejecución. Esperar confirmación de `COMMIT`. Ambas migraciones son
   transaccionales individualmente, **no** forman una sola transacción conjunta.
   Si la segunda falla, la primera ya puede estar instalada: mantener el
   tráfico pausado y decidir si se corrige el fallo o se ejecuta el rollback.
   Si se pierde la conexión durante `COMMIT`, inspeccionar objetos antes de
   cualquier reintento; no asumir éxito ni fracaso.
5. En [`03_postflight.sql`](./03_postflight.sql), ejecutar cada `SELECT` por
   separado. Debe haber 17 funciones con todas sus columnas `true` y después
   cuatro comprobaciones `true`. Volver a exportar por separado los dos
   `SELECT` de [`02_backup.sql`](./02_backup.sql) y comparar íntegramente con
   los respaldos previos: `data` JSONB, `updated_at` y recibos deben coincidir.
   Si hay discrepancias, detenerse sin restaurar automáticamente.
6. Solo con todas las comprobaciones satisfactorias, coordinar la publicación
   del frontend revisado de Pages y reanudar el tráfico. El flujo de Pages se
   dispara con `push` a `main`/`master` o manualmente; este procedimiento no
   hace commit, push ni despliegue. Verificar la versión servida y su URL de
   Supabase antes de permitir acciones de usuario.

La comparación de permisos comprueba las concesiones a `anon`, `authenticated`
y la tabla privada, además de los cuerpos que hacen cumplir los roles. No
demuestra el comportamiento bajo concurrencia ni sustituye las pruebas SQL
omitidas. Un administrador puede revisar las ACL y políticas efectivas y los
privilegios predeterminados de su proyecto antes de autorizar.

## Rollback de esquema

Solo después de una decisión explícita, pausar tráfico y conservar un respaldo
actual adicional de `neo_main` y sus recibos con `02_backup.sql`. Si existe
`private.game_notifications`, ejecutar
[`05_backup_notificaciones.sql`](./05_backup_notificaciones.sql) y exportar
**todas** sus filas, incluidas las de otras partidas o destinatarios. Comprobar
que la exportación sea completa. El rollback conserva `game_state` y receipts,
pero al eliminar la tabla se pierden sus notificaciones y estados de lectura.

El guard de [`04_rollback.sql`](./04_rollback.sql) aborta si hay notificaciones.
Solo después de comprobar el respaldo y obtener autorización expresa para
perder la tabla, cambiar en una copia revisada
`v_confirm_notification_loss boolean := false` a `true`. Ejecutar el script
completo en una sola ejecución. Si no existen notificaciones, no modificar el
guard. El script comprueba los cuerpos de las funciones presentes y no usa
`CASCADE`; una discrepancia o dependencia adicional debe detenerlo. Si una
migración falló antes de confirmarse, el mismo script admite objetos ausentes.

Ejecutar [`06_verificar_rollback.sql`](./06_verificar_rollback.sql): las cuatro
filas deben ser `true`. Comparar el estado y los recibos con el respaldo
**inmediatamente anterior al rollback**, no con el anterior al despliegue.
Restaurar también el frontend publicado anteriormente antes de reanudar.
No se eliminan `data.challenges` ni recibos: si hubo uso real, deben
conservarse y reconciliarse antes de intentar reinstalar; el preflight detendrá
una reinstalación que los encuentre.

## Recuperación de datos: procedimiento separado

El rollback de esquema no restaura ni modifica progreso. Si se sospecha daño:

1. Mantener el tráfico detenido y no importar directamente el respaldo
   anterior: podría borrar XP, combates, inventario o avances posteriores.
2. Exportar de nuevo el estado actual y sus recibos, y las notificaciones si
   todavía existe la tabla. Guardar íntegros tanto los respaldos previos como
   los posteriores al incidente.
3. Comparar offline los dos estados y recibos: revisión, XP/HP, inventario,
   encuentro actual, todas las batallas y sus resultados/recompensas, historial
   de Challenges y operaciones ya acreditadas. Identificar qué campos faltan o
   son inconsistentes y qué progreso posterior debe mantenerse.
4. Presentar una propuesta de reconciliación por campo y obtener autorización
   específica. Preparar y revisar por separado una transacción ajustada al
   incidente, con bloqueo de fila y condición de coincidencia contra el estado
   actual recién respaldado; abortar si cambió o si no se modifica exactamente
   una fila. Reconciliar también recibos y recompensas para evitar duplicados.
   No se proporciona una sustitución genérica de `data`.
5. Verificar que los campos acordados y el progreso posterior se conservaron,
   que batallas terminales y recibos coinciden con la reconciliación aprobada,
   y solo entonces reanudar. Las notificaciones eliminadas requieren una
   restauración específica y autorizada de su respaldo tras reinstalar la tabla.
