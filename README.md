# Muscules

Prototipo web del juego Muscules, con pantalla de inicio, perfil, inventario y un combate de prueba.

## Publicar en GitHub Pages

El workflow de GitHub Actions publica automáticamente el sitio cuando hay un `push` a `main` o `master`.

1. En GitHub, abre **Settings → Pages** y selecciona **GitHub Actions** como método de publicación.
2. Cada `push` a `main` inicia el workflow **Deploy static site to GitHub Pages**.
3. La URL del sitio aparece en **Settings → Pages** o en el resultado del workflow.

También puedes iniciar una publicación manual desde **Actions → Deploy static site to GitHub Pages → Run workflow**. El workflow requiere las variables de Actions `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY`. Para correr las pruebas, usa `npm test`; Playwright reemplaza Supabase por un adaptador simulado.

Perfil, inventario y encuentros usan el estado remoto de la partida. El combate de `combate.html` envía acciones a las RPC de Supabase; el servidor determina sus resultados y recompensas.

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
