# Muscules

Prototipo web del juego Muscules, con pantalla de inicio, perfil, inventario y un combate de prueba.

## Publicar en GitHub Pages

El workflow de GitHub Actions publica automáticamente el sitio cuando hay un `push` a `main` o `master`.

1. En GitHub, abre **Settings → Pages** y selecciona **GitHub Actions** como método de publicación.
2. Cada `push` a `main` inicia el workflow **Deploy static site to GitHub Pages**.
3. La URL del sitio aparece en **Settings → Pages** o en el resultado del workflow.

También puedes iniciar una publicación manual desde **Actions → Deploy static site to GitHub Pages → Run workflow**. El workflow requiere las variables de Actions `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY`. Para correr las pruebas, usa `npm test`; Playwright reemplaza Supabase por un adaptador simulado.

Perfil, inventario y encuentros usan el estado remoto de la partida. El combate de `combate.html` envía acciones a las RPC de Supabase; el servidor determina sus resultados y recompensas.

## PWA

Para previsualizarla sin conectar a Supabase, ejecuta
`MUSCULES_MOCK=1 node tests/serve.js` y abre
`http://127.0.0.1:4173/Syzythos/` en el mismo equipo. El servidor de pruebas
simula el prefijo de GitHub Pages. En Chrome, revisa **Application → Manifest**
y **Service Workers** en las herramientas de desarrollador; la instalación
depende del navegador. `localhost` y `127.0.0.1` son contextos seguros para
pruebas locales, pero en Android `127.0.0.1` apunta al teléfono: para instalar
desde otro dispositivo se requiere una URL HTTPS accesible, como la publicación
de GitHub Pages una vez desplegados estos cambios.

El service worker no almacena ni intercepta solicitudes. Está preparado para
recibir Web Push y abrir la pantalla correspondiente; la app requiere conexión
para funcionar. Según confirmación de producto, las migraciones de Web Push y
la función `push-test` ya están instaladas en producción; la publicación del
frontend y la prueba real de entrega siguen pendientes. Desde los
Homes, el interruptor solicita permiso solo al activarlo y registra o elimina
la suscripción del dispositivo mediante RPC. El interruptor solo se muestra
activo si el navegador y el servidor confirman la suscripción. Al cerrar
sesión se elimina la suscripción de ese dispositivo; si la limpieza falla,
se conserva la sesión y se muestra el error para reintentar. Esto requiere
la migración de Web Push y la clave pública VAPID configurada; sin ellas no se
puede activar el servicio. No se revoca el permiso nativo del navegador.

Para revisar los estados visuales sin modificar permisos reales, con el servidor
mock anterior abre `/Syzythos/index.html?__mock_push=default` para Neo o
`/Syzythos/dm.html?__mock_role=dm&__mock_notifications=1&__mock_push=default`
para Cherry. Cambia `default` por `granted`, `denied`, `active`, `unsupported`
o `error`. Usa `default-denied` para simular que se rechaza el permiso al
activarlo. La suscripción `active` es solo una simulación local.

### Preparar las claves VAPID

Según la confirmación de producto, la migración de suscripciones ya está
instalada en producción y los secretos VAPID están configurados manualmente;
no es necesario regenerar las claves.

1. Confirma el proyecto de destino en el Dashboard de Supabase. Solo cuando
   autorices crear y configurar el par, ejecuta localmente con Node.js:

   ```sh
   node scripts/configure-vapid.mjs --confirm-new-pair
   ```

   Sin dependencias adicionales ni CLI, el script muestra la clave pública y
   la ruta de un archivo temporal con la clave privada, fuera del repositorio.
   El directorio tiene permisos `700` y el archivo `600` en macOS/Linux.
   Si el directorio temporal configurado está dentro del repositorio, el
   script se detiene. No compartas la clave privada en el chat ni la muestres
   en la terminal, logs o capturas.
2. En Supabase, abre **Edge Functions → Secrets** del proyecto confirmado y
   agrega `VAPID_PRIVATE_KEY` con el contenido completo del archivo temporal
   (solo el valor, sin nombre ni comillas). Ábrelo localmente en un editor
   privado para copiarlo, sin subirlo ni compartirlo. Agrega también
   `VAPID_PUBLIC_KEY` con la clave pública que mostró el script.
3. Para el envío, agrega allí `VAPID_SUBJECT` con un contacto real del
   responsable, por ejemplo `mailto:contacto@tu-dominio.example` o una URL
   HTTPS de contacto. La Edge Function preparada usa este contacto para VAPID.
4. En GitHub, abre **Settings → Secrets and variables → Actions → Variables**
   del repositorio y agrega `VAPID_PUBLIC_KEY` con la misma clave pública.
   El workflow la incorporará en la próxima publicación. Para pruebas locales
   con un proyecto autorizado, exporta esa misma variable antes de generar
   `supabase-config.js`. Nunca agregues la clave privada a GitHub.
5. Una vez guardado el secreto, cierra el editor y elimina el archivo temporal
   y su directorio. En macOS/Linux puedes ejecutar los siguientes comandos,
   sustituyendo ambas rutas por las mostradas por el script:

   ```sh
   rm -- '/ruta/temporal/syzythos-vapid-XXXXXX/vapid-private-key.txt'
   rmdir -- '/ruta/temporal/syzythos-vapid-XXXXXX'
   ```

   Si utilizaste el portapapeles, bórralo también. Evita respaldos,
   sincronización y papelera con el archivo; borrarlo no garantiza su eliminación
   segura de copias o del almacenamiento físico.

No vuelvas a generar el par sin planear una rotación: reemplazar la clave
privada invalida el envío a las suscripciones creadas con la clave anterior.
Las suscripciones almacenan endpoints y claves sensibles del dispositivo; no
compartas respaldos ni logs con esos datos. Cerrar sesión limpia el endpoint que el navegador todavía
expone; si sus datos se borran fuera de la aplicación o la sesión expira, no
hay una garantía equivalente hasta implementar una estrategia de caducidad.

### Despliegue manual de Web Push

Las tres migraciones y `push-test` ya están instaladas en producción, y el
postflight de funciones e infraestructura fue aprobado, según confirmación de
producto. No vuelvas a ejecutar las migraciones instaladas. Consulta la
[guía de despliegue manual](supabase/deploy/web-push-v1/README.md) para el
procedimiento histórico, la prueba real antes de Cron, la parada y el rollback.
El postflight no sustituye una prueba real de entrega. No ejecutes el baseline
en producción.

La función solo admite endpoints HTTPS de FCM (`fcm.googleapis.com`) y Mozilla
(`updates.push.services.mozilla.com`), sin redirecciones. Otros proveedores se
rechazan y requieren revisión antes de agregarlos. Las respuestas 404/410
eliminan la suscripción solo si no cambió desde su lectura. Los errores de envío
no modifican el progreso del juego.

Se preparan eventos para encuentros, challenges, regalos y resultados de
batalla. Las expiraciones, reemplazos y fugas no generan derrotas. Las
notificaciones internas de Cherry se conservan; niveles y tarjetas semanales
todavía no generan push.

## Supabase Auth y diagnóstico remoto

El sitio usa Supabase Auth, lee el rol y `game_state` (`neo_main`) y solicita cambios mediante RPC autorizadas. El esquema, los requisitos de instalación y la separación de pruebas se describen en `supabase/README.md`.

Las migraciones V1 se conciliaron estáticamente con los metadatos de producción. La validación de una instalación desde cero queda como deuda técnica no bloqueante para esta consolidación; no se ha demostrado aún la equivalencia completa.

Para GitHub Pages, configura las variables públicas del repositorio `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY` en **Settings → Secrets and variables → Actions → Variables**. El workflow genera `supabase-config.js` al desplegar. La clave publishable/anon se entrega al navegador y no es una clave secreta; nunca configures `service_role` ni una clave secreta en estas variables.

Para desarrollo local, exporta esas mismas variables y ejecuta:

```sh
export SUPABASE_URL="https://YOUR_PROJECT_REF.supabase.co"
export SUPABASE_PUBLISHABLE_KEY="YOUR_SUPABASE_PUBLISHABLE_KEY"
node scripts/generate-supabase-config.js
node tests/serve.js
```

Luego abre `http://127.0.0.1:4173/login.html`. El archivo generado `supabase-config.js` está ignorado por Git. En Supabase Auth, agrega el origen local y el URL de GitHub Pages a los URLs de redirección permitidos. El diagnóstico está disponible en `diagnostico.html`; Cherry y Neo deben iniciar sesión por separado para comprobar sus lecturas. Playwright usa un adaptador simulado, sin credenciales ni consultas reales.

## Datos del bestiario

`getBestiary(gameData)` de `bestiary.js` importa el catálogo de `enemies.js` y
deriva `{ entries, discovered, total }` de `gameData.battles`. Cada entrada
incluye una copia de los datos del enemigo y `unlocked`, `wins` y `losses`.
El módulo no escribe datos; rechaza historiales inválidos y resultados
contradictorios para un mismo UUID. Los contadores reflejan el historial
disponible y dependen de que sus resultados se conserven en el servidor.
La migración incremental local protege los resultados y conserva el motivo
`hp` al intentar revivir después del vencimiento. Todavía no se ha aplicado ni
validado en Supabase: hasta entonces, la RPC desplegada puede cambiar ese
motivo a `time` y el contador de derrotas no es necesariamente permanente.

Para previsualizar el bestiario con tres victorias sintéticas sin conectar a
Supabase, ejecuta `MUSCULES_MOCK=1 MUSCULES_BESTIARY_PREVIEW=1 node tests/serve.js`
y abre `http://127.0.0.1:4173/index.html`. El servidor sirve una configuración
vacía y usa el adaptador simulado, sin leer la configuración local de Supabase
ni modificar la partida simulada guardada. Las fichas de las bestias descubiertas
se abren sin salir del bestiario y muestran sus datos y contadores.

## Estructura
- `index.html`: pantalla y navegación
- `styles.css`: estilos responsive
- `script.js`: interacciones provisionales
- `perfil.html` y `perfil.css`: pantalla de perfil
- `inventario.html`, `inventario.css`, `inventario.js` y `inventory-data.js`: inventario
- `combate.html`, `combate.css` y `combate-remote.js`: combate remoto; `combate.js` corresponde a la demo local/QA
- `assets/`: imágenes originales seleccionadas del paquete de diseño
