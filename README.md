# Rumu

Rumu es un reproductor IPTV multiplataforma para **Windows, Android (móvil/tablet) y Fire TV / Android TV**, hecho con Flutter y `media_kit`.
Reproduce las listas que tú añadas (Xtream Codes o M3U). **No incluye canales ni contenido de ningún tipo.**

## Funciones

- **Multiplataforma y diseño adaptativo**:
  - **Windows y tablets**: barra lateral fija, parrilla EPG con mini-reproductor y atajos de teclado.
  - **Móvil Android**: barra inferior de navegación, categorías en menú deslizable y controles táctiles completos también en pantalla completa.
  - **Fire TV / Android TV**: banner TV dedicado, soporte de mando a distancia (D-Pad), decodificación por hardware y caché optimizado para Sticks.
- **Cuentas Xtream y listas M3U**:
  - Varios servidores por cuenta con **comparador inteligente** (latencia API, tiempo de arranque real del canal `.ts` / `.m3u8`, velocidad, estabilidad y botón *Usar el mejor*).
  - Estado de cuenta Xtream (caducidad y conexiones activas/máximas).
  - Detección automática de guía `url-tvg` en listas M3U y parseo en segundo plano (`Isolate`).
  - Opción para abrir automáticamente la última cuenta al iniciar.
- **Directo y guía (EPG)**:
  - Buscador con respuesta rápida, favoritos, recientes y barra de progreso del programa en emisión.
  - Parrilla EPG integrada con **mini-reproductor en vivo**, ficha completa del programa, logos, filtro interno y soporte de guías comprimidas `.xml.gz`.
  - Formato de stream configurable (`.m3u8` / `.ts`) con cambio automático si falla y **reconexión automática** ante cortes.
- **Películas y series**:
  - Ordenación por recientes, mejor valoradas o nombre, etiquetas de valoración y favoritos (en la cuadrícula y dentro de cada ficha).
  - Fichas ampliadas opcionales con [TMDB](https://www.themoviedb.org) (sinopsis, reparto, puntuación y tráiler).
  - "Continuar viendo", preferencias de idioma de audio/subtítulos por título y **siguiente episodio automático** con cuenta atrás.
- **Reproductor**:
  - Panel lateral de canales/episodios con buscador (`C`) sin salir del vídeo (también en pantalla completa).
  - Ajuste de imagen (`A`: Ajustar / Llenar / Estirar), velocidad de reproducción en VOD, mute inteligente (`M`), indicador de volumen en pantalla y recarga rápida (`R`).
  - En Android/Fire TV, todos los controles (audio/subtítulos, velocidad, imagen, canales y guía) están accesibles tanto en vista normal como en pantalla completa.
- **Rendimiento y copias de seguridad**:
  - Caché local de catálogo Xtream con recarga manual y **búsqueda global (`Ctrl+K`)** en canales, películas y series.
  - Test de velocidad de conexión integrado con medición en tiempo real.
  - Exportar e importar copias de seguridad (favoritos, categorías y ajustes, sin contraseñas).
  - Tema claro/oscuro, color de acento, ocultar/ordenar categorías y credenciales cifradas en el almacén seguro del sistema.

## Descarga (Windows, Android y Fire TV)

Puedes descargar la última versión lista para usar desde la sección **Releases** de GitHub:

- `Rumu-vX.Y.Z-setup.exe` — instalador de Windows (sin permisos de administrador).
- `Rumu-vX.Y.Z-windows-x64.zip` — versión portable de Windows (descomprimir y ejecutar `rumu.exe`).
- `Rumu-vX.Y.Z-android-firetv.apk` — instalador para móvil/tablet Android y Fire TV / Android TV.

## Compilar desde el código fuente

### Requisitos

- [Flutter](https://docs.flutter.dev/get-started/install)
- **Para Windows**: Visual Studio con la carga de trabajo "Desarrollo para el escritorio con C++" y Modo de desarrollador activado (`start ms-settings:developers`).
- **Para Android / Fire TV**: Android Studio / Android SDK (o compilar automáticamente con GitHub Actions).

### Ejecutar y probar

```powershell
flutter pub get
flutter test
flutter run -d windows
```

### Compilar en release

```powershell
flutter build windows --release
flutter build apk --release
```

## Atajos de teclado y mando

### Globales (dentro de una cuenta)

| Tecla    | Acción                                   |
| -------- | ---------------------------------------- |
| `Ctrl+K` | Búsqueda global (canales, pelis, series) |

### En el reproductor

| Tecla / Mando            | Acción                     |
| ------------------------ | -------------------------- |
| Espacio / OK / Play      | Pausa / play               |
| ← / →                    | Retroceder / avanzar 10 s  |
| ↑ / ↓                    | Volumen                    |
| M                        | Silenciar (recuerda nivel) |
| AvPág / RePág / Canal ±  | Canal siguiente / anterior |
| C / Menú                 | Panel de canales/episodios |
| A                        | Ajuste de imagen           |
| R                        | Recargar stream            |
| I / Info                 | Guía del canal             |
| S                        | Audio y subtítulos         |
| F / F11 / Esc            | Pantalla completa / cerrar |

## Privacidad

Todo se guarda en tu equipo. Las credenciales de las cuentas y el token de TMDB se guardan cifrados en el almacén seguro del sistema. La app no envía datos a terceros salvo las peticiones a los servidores que tú configures y, si lo ejecutas manualmente, al servidor de pruebas de velocidad.

Opcionalmente, si pones un token de [TMDB](https://www.themoviedb.org) en Ajustes, la app envía a TMDB el título de lo que abres para completar la ficha. Sin token no se envía nada.

## Aviso legal

Este proyecto es solo un reproductor. El usuario es responsable de usar únicamente listas y contenidos a los que tenga derecho legítimo de acceso.

Este producto usa la API de TMDB pero no está avalado ni certificado por TMDB.

## Licencia

MIT. Ver el archivo [LICENSE](LICENSE).
