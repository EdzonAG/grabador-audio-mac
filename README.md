<p align="center">
  <img src="assets/banner.png" alt="Grabador de Audio — graba solo el audio de una app en macOS" width="100%">
</p>

<p align="center">
  <img alt="macOS 14.4+" src="https://img.shields.io/badge/macOS-14.4%2B-black?logo=apple">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white">
  <img alt="Apple Silicon e Intel" src="https://img.shields.io/badge/Apple%20Silicon-%20%26%20Intel-6E40C9">
  <img alt="Licencia MIT" src="https://img.shields.io/badge/licencia-MIT-green">
</p>

<p align="center">
  <b>Una app ligera para la barra de menú de macOS que graba <u>únicamente</u> el audio de la aplicación que elijas</b><br>
  (Teams, Zoom, Chrome, Slack…) y, si quieres, también tu micrófono. Sin video y sin capturar todo el sistema.
</p>

---

## ¿Por qué?

Si grabas tus reuniones para transcribirlas después con IA, OBS y otras herramientas de captura de pantalla son excesivas: graban **video**, consumen mucho CPU y generan archivos de **gigabytes**. Además capturan *todo* el audio del sistema, así que si pones música o ves un video durante la llamada, eso también queda en la grabación.

**Grabador de Audio** resuelve exactamente eso:

| | OBS / grabador de pantalla | **Grabador de Audio** |
|---|---|---|
| Qué graba | Video + todo el audio del sistema | **Solo el audio de una app** (+ tu micrófono opcional) |
| Tamaño de 1 hora | 1–4 GB | **≈ 28 MB** (AAC mono, 64 kbps) |
| Consumo de recursos | Alto | Casi nulo |
| Música o videos de fondo | Se graban | **No se graban** |
| Listo para Whisper u otra IA | Hay que extraer el audio | **Sí, directo (.m4a)** |

## Características

- 🎯 **Captura por app:** usa los *Core Audio Process Taps* nativos de macOS para tomar solo el audio de los procesos de la app elegida, incluidos sus *helpers* (por ejemplo, los procesos de WebView de Teams o los renderers de Chrome).
- 🎙️ **Tu voz opcional:** activa “Incluir mi micrófono” y al detener la grabación se mezclan ambas pistas en un solo archivo.
- 🔁 **Robusta:** si cambias de bocinas a audífonos (AirPods, etc.) a media llamada, o si la app abre nuevos procesos de audio, la captura se reconstruye sola sin cortar el archivo.
- ⏱️ **Línea de tiempo real:** si inicias la grabación antes de que la reunión suene, se rellena con silencio, así los tiempos coinciden con la reunión.
- 🪶 **Ligera:** vive en la barra de menú (no ocupa el Dock), está hecha en Swift/SwiftUI nativo y no usa dependencias externas.
- 🔇 **No te silencia:** tú sigues escuchando la reunión normalmente mientras se graba.

## Instalación

### Opción 1: descargar la app

1. Ve a [**Releases**](../../releases/latest) y descarga `Grabador-de-Audio.zip`.
2. Descomprímelo y arrastra **Grabador de Audio.app** a tu carpeta **Aplicaciones**.
3. La app no está notarizada por Apple, así que la primera vez macOS la bloqueará. Para abrirla:
   - Abre **Configuración del Sistema → Privacidad y seguridad**, baja hasta el mensaje sobre “Grabador de Audio” y haz clic en **Abrir de todos modos**, **o bien**
   - en Terminal, ejecuta:
     ```bash
     xattr -dr com.apple.quarantine "/Applications/Grabador de Audio.app"
     ```

### Opción 2: compilar desde el código

Solo necesitas las *Command Line Tools* de Xcode (no hace falta Xcode completo):

```bash
xcode-select --install   # si aún no las tienes
git clone https://github.com/EdzonAG/grabador-audio-mac.git
cd grabador-audio-mac
./build.sh
cp -R "build/Grabador de Audio.app" /Applications/
```

## Uso

1. Haz clic en el ícono de onda en la barra de menú.
2. Elige la app que quieres grabar. Las apps que están sonando aparecen con 🔊, y si Teams está abierto se selecciona automáticamente.
3. (Opcional) Activa **Incluir mi micrófono** para que tu voz quede en la grabación.
4. Presiona **Grabar**. En la barra de menú verás el tiempo transcurrido y, dentro del menú, los niveles de audio.
5. Presiona **Detener**. El archivo se guarda en:
   ```
   ~/Documents/Grabaciones de Reuniones/2026-12-08 10.30 - Microsoft Teams.m4a
   ```

### Permisos

La primera vez que grabes, macOS te pedirá:

- **Grabación de audio del sistema**, para capturar el audio de la app elegida.
- **Micrófono**, solo si activaste la opción de incluir tu voz.

Puedes revisarlos en **Configuración del Sistema → Privacidad y seguridad**. Sin el primer permiso, macOS entrega silencio en lugar del audio de la app.

## Transcribir la grabación con IA

El `.m4a` resultante funciona directamente con cualquier servicio o modelo de transcripción. Por ejemplo, con [Whisper](https://github.com/openai/whisper) de forma local:

```bash
pip install -U openai-whisper
whisper "2026-12-08 10.30 - Microsoft Teams.m4a" --language Spanish --model medium
```

O súbelo a tu herramienta favorita (Claude, ChatGPT, Notion AI, etc.) para obtener un resumen y los acuerdos de la reunión.

## Preguntas frecuentes

**¿Funciona con Teams/Meet/Zoom en el navegador?**
Sí. Elige el navegador (Chrome, Edge, Safari…) en la lista. Ten en cuenta que se grabará todo el audio de *ese* navegador, así que si a la vez tienes YouTube en otra pestaña, también se escuchará.

**¿Graba el video o la pantalla?**
No. Solo audio. Por eso tampoco necesita el permiso de “Grabación de pantalla”.

**¿Se escucha a los demás si uso audífonos?**
Sí. La captura se hace antes de que el sonido llegue a tus bocinas o audífonos, así que da igual qué dispositivo de salida uses.

**Me aparece “Esperando audio de …”.**
La app elegida todavía no abre su salida de audio (por ejemplo, Teams antes de entrar a la llamada). En cuanto suene, la grabación empieza sola y el tiempo previo queda como silencio.

## Cómo funciona (para curiosos)

```
App elegida (todos sus procesos) ──► CATapDescription (mixdown mono)
                                         │
                       Dispositivo agregado privado + IOProc
                                         │
                   AVAudioConverter → AAC 48 kHz mono → .m4a ──┐
Micrófono ──► AVAudioEngine → .m4a ────────────────────────────┤
                                                               ▼
                                     AVMutableComposition → mezcla final .m4a
```

| Archivo | Qué hace |
|---|---|
| `Sources/ProcessTapRecorder.swift` | Crea el *process tap* y el dispositivo agregado, y escucha cambios de procesos o de salida. |
| `Sources/AudioFileWriter.swift` | Convierte, codifica a AAC y rellena huecos con silencio. |
| `Sources/MicAndMix.swift` | Grabación del micrófono y mezcla final. |
| `Sources/CoreAudioUtils.swift` | Utilidades de Core Audio y detección de procesos por app. |
| `Sources/RecorderController.swift` / `App.swift` | Lógica e interfaz SwiftUI de la barra de menú. |

## Requisitos

- macOS **14.4 Sonoma** o posterior (los *process taps* de Core Audio llegaron en 14.2/14.4).
- Mac con Apple Silicon o Intel.

## Ideas a futuro

- [ ] Transcripción integrada al terminar la grabación
- [ ] Iniciar la grabación automáticamente al detectar una llamada
- [ ] Atajo de teclado global
- [ ] Elegir la carpeta de destino y la calidad

¡Las contribuciones son bienvenidas! Abre un *issue* o un *pull request*.

## Licencia

[MIT](LICENSE) © 2026 Edzon Alanis
