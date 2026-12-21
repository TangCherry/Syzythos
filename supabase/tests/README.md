# Pruebas del backend V1

Ejecutar únicamente en un proyecto desechable separado de producción y del
Test existente, después de completar
[`../test-support/README.md`](../test-support/README.md). Las pruebas escriben
datos sintéticos y requieren dos usuarios Auth de prueba con roles `dm` y
`player`. Nunca copiar datos o credenciales de producción.

## Integración SQL

En la misma sesión de SQL del proyecto aislado, configurar
`muscules.isolated_project_ref` con el ref confirmado en el Dashboard y
ejecutar completo `secure_game_rpc.integration.sql`. El script exige el
marcador coincidente, rechaza los proyectos protegidos y `neo_main`, exige el
fixture inicial y termina con `ROLLBACK`. No ejecutar si alguna comprobación
falla. El ref configurado y el marcador no demuestran por sí solos la
identidad del servidor: confirmar el destino fuera de SQL es obligatorio.

## Concurrencia

El runner necesita dos conexiones PostgreSQL independientes y permisos de
administración para restaurar el fixture y borrar solo sus propios recibos.
Instalar las dependencias del repositorio y proporcionar las variables:

- `MUSCULES_ISOLATED_PROJECT_REF`: ref del proyecto desechable confirmado.
- `SUPABASE_TEST_DB_URL`: URL PostgreSQL directa o session pooler del mismo
  proyecto, puerto 5432, base `postgres`, sin parámetros ni fragmento.

Introducir la URL de manera privada, sin pegarla en el repositorio ni en logs.
Ejecutar `npm run test:concurrency` y retirar las variables al terminar.
El runner valida el host/ref y TLS, rechaza producción y Test existente,
comprueba el marcador desde ambas sesiones, exige `neo_test` como única fila y
el fixture exacto, y se detiene antes de escribir ante cualquier discrepancia.
No ejecutarlo simultáneamente con tráfico de la app ni otras pruebas.

La prueba verifica un turno idempotente y una carrera de reclamación; restaura
el estado y elimina únicamente los recibos creados por su ejecución. Si la
restauración falla, detenerse y revisar el proyecto aislado manualmente.

Estas pruebas y la instalación aislada aún no han sido ejecutadas como parte
de la consolidación local.
