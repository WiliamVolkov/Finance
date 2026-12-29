# NEXUS INVEST

Aplicación Android Flutter + backend Flask. Interfaz en español, tema oscuro y USD.

## Arquitectura
- `mobile/`: aplicación Flutter Android.
- `backend/`: API Flask que consulta Finnhub y OpenAI. Las claves permanecen en el servidor.
- `.github/workflows/build-apk.yml`: compila el APK en GitHub Actions.

## Requisitos externos
1. Una cuenta Finnhub y su token: https://finnhub.io/
2. Una clave de OpenAI API: https://platform.openai.com/api-keys
3. Un servicio para alojar `backend/` (por ejemplo Render).

Las APIs pueden tener límites, retrasos y condiciones de licencia. Finnhub Free indica 60 llamadas/minuto y uso personal; verifica sus términos antes de distribuir la app. Las cotizaciones se etiquetan con su hora de actualización. La IA no ejecuta operaciones ni garantiza rendimientos.

## Publicar backend en Render
- Crear un Web Service desde este repositorio.
- Root Directory: `backend`
- Runtime: Python
- Build Command: `pip install -r requirements.txt`
- Start Command: `gunicorn app:app`
- Variables de entorno:
  - `FINNHUB_API_KEY` = tu token Finnhub
  - `OPENAI_API_KEY` = tu clave OpenAI
  - `OPENAI_MODEL` = `gpt-6.3-astra` (o un modelo disponible en tu cuenta)
  - `CORS_ORIGINS` = `*` (para uso personal inicial; restringir al dominio/app gateway si se configura uno)

Cuando Render termine, copia la URL HTTPS del servicio.

## Configurar la app
Edita `mobile/lib/config.dart` y reemplaza `https://TU-BACKEND.onrender.com` por la URL de Render.

## Generar APK sin PC
1. Sube el contenido de este ZIP a un repositorio GitHub.
2. En GitHub, abre **Actions** y habilita workflows si lo solicita.
3. Ejecuta **Build Android APK** con **Run workflow**.
4. Al finalizar, descarga el artefacto `nexus-invest-apk`.
5. Descomprime el artefacto y abre `app-release.apk` en tu Android. Autoriza instalar desde esa fuente cuando Android lo solicite.

## Limitaciones de esta primera versión
- El panel consulta una lista inicial de acciones estadounidenses conocidas; no es un ranking completo de todo el mercado.
- El proveedor gratuito no garantiza ticks de cada acción en streaming. El panel actualiza las cotizaciones periódicamente y muestra el momento recibido.
- El chat requiere configurar OpenAI API y puede generar cargos independientes de ChatGPT.
- La cartera se guarda localmente en el dispositivo; no hay cuenta ni sincronización en la nube.
