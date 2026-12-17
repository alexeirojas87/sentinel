<p align="center">
  <img src="docs/hero.png" alt="Sentinel — el centinela flotante de tu Mac" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-7fe7c4?style=flat-square" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.10-5ab8ff?style=flat-square" alt="Swift 5.10">
  <img src="https://img.shields.io/badge/tests-22%20passing-7fe7c4?style=flat-square" alt="tests">
  <img src="https://img.shields.io/badge/dependencias-0-edf2ff?style=flat-square" alt="0 dependencies">
  <img src="https://img.shields.io/badge/red%20%2F%20IA-ninguna-9fb0cf?style=flat-square" alt="100% local">
</p>

<p align="center"><b>Un dron flotante para macOS que vigila la temperatura, te dice qué proceso te está calentando la Mac y analiza/limpia tu disco. Todo local, determinista y sin dependencias externas.</b></p>

---

## 🎬 Demo

<p align="center">
  <img src="docs/demo.gif" alt="Demo de Sentinel" width="100%">
</p>

<p align="center"><a href="docs/demo.mp4">▶ Ver video completo (MP4, 22 s)</a></p>

## ✨ Qué hace

| | |
|---|---|
| 🌡 **Temperatura real** | Lee los sensores SMC vía IOKit (AppleSMC) **sin root**. Muestra el hotspot más caliente y alerta al cruzar el umbral (80 °C, ajustable 50–110 °C, con histéresis de 4 °C). |
| 🌀 **Ventiladores (RPM)** | Lee `FNum`/`F{i}Ac`/`F{i}Mn`/`F{i}Mx` del SMC: RPM actual y % de su máximo. Se muestra compacto en el chip del dron (`64°C · 3.0k rpm · En calma`) y detallado en la tarjeta (`Fans (2): 2986 + 3200 rpm · 40%`). |
| 🛸 **Dron animado** | Un personaje que flota en tu pantalla (o vive en la barra de menús) con clips ProRes 4444 **con canal alfa**: solo se ve el dron, sin fondo ni recuadro. |
| 🔥 **Alerta de calor** | Cuando cruza el umbral se abre la tarjeta de diagnóstico con lo que más CPU consume y por qué. |
| 🧬 **¿Quién lanzó ese proceso?** | Resuelve el árbol de padres (`pid → ppid`) hasta `launchd` y detecta la app `.app` dueña: `Lo generó Orca Agents: pi (PID 59094) ← node ← zsh ← login ← Orca Agents ← launchd`. |
| 🛠 **Arreglos con confirmación** | Matar procesos (SIGTERM → SIGKILL, nunca `WindowServer`, `kernel_task`, daemons de `/System`, ni a sí mismo) y quitar servidores MCP colgados de los configs de Codex/Orca (con backup). |
| 💾 **Análisis del disco** | Clic derecho → *Analizar el disco…*: el dron se pone **espejuelos** y escanea tu home en paralelo (`260 GB / 2,65 M archivos` en ~50 s). Muestra uso del volumen, carpetas más grandes y **limpieza sugerida** (33,7 GB en esta Mac) con nivel de riesgo. |
| 🧹 **Limpieza segura** | Cada sugerencia pide confirmación y mueve los hijos a la **Papelera** (`trashItem`, recuperable); solo la Papelera misma se vacía de forma permanente. Reanalizable después. |
| 📌 **Barra de menús** | El icono de la barra es el mismo dron animado + grados + RPM de los fans (`90° · 3.0k rpm`). Clic = ocultar/mostrar el flotante; clic derecho = menú. |

## 🛸 Estados del dron

<p align="center"><img src="docs/states.png" alt="Estados del dron" width="100%"></p>

- **En calma** — todo tranquilo, clip cian.
- **Carga elevada** — un proceso sostenido ≥ 50 % de CPU durante 3 muestras seguidas (con histéresis para no parpadear).
- **Alerta de calor** — temperatura ≥ umbral: clip rojo con gotas y se abre el diagnóstico.
- **Analizando disco** — espejuelos menta; se queda hasta que llega el reporte (las alarmas térmicas no lo interrumpen).
- Reduce Motion: fotograma fijo (poster con alfa) en vez de video.

## 📌 Barra de menús

<p align="center"><img src="docs/menubar.png" alt="Dron en la barra de menús" width="100%"></p>

## 📦 Instalación

### DMG (para compartir)

```bash
./scripts/dmg.sh        # → dist/Sentinel.dmg (45 MB)
```

Arrastrá `Sentinel.app` a *Aplicaciones*. La app está firmada **ad-hoc** (no notarizada), así que Gatekeeper pide confirmación la primera vez:
- macOS 14 o anterior: clic derecho sobre la app → **Abrir**.
- macOS 15+: **Ajustes → Privacidad y seguridad → "Abrir de todos modos"**.

El DMG incluye un `LEEME.txt` con estos pasos.

### Desde código

```bash
swift build             # compila
swift test              # 22 tests
./scripts/bundle.sh     # arma Sentinel.app (release + resources + ad-hoc sign)
open Sentinel.app
```

Requisitos: macOS 14+, Xcode Command Line Tools con Swift 5.10+. Sin dependencias externas.

### CLI

```bash
swift run Sentinel --once            # temperatura + fans + top CPU + diagnóstico (con orígenes)
swift run Sentinel --sensors         # dump de todos los sensores SMC
swift run Sentinel --disk            # análisis del disco en texto
swift run Sentinel --check-resources # verifica clips/posters/frames en el bundle
```

## 🖱 Uso

- **Arrastrar** el dron para moverlo; **clic** abre/cierra la tarjeta; **clic derecho** abre el menú:
  - *Analizar el disco…*
  - *Ocultar en la barra de menús* (el flotante se pausa y el dron sigue animándose en la barra)
  - *Salir de Sentinel*
- En la tarjeta de diagnóstico: botones por hallazgo (*Matar el proceso*, *Quitar de la config*, *Ignorar*) y umbral con − / + (persiste).
- En la tarjeta de disco: *Mostrar* (Finder), *Limpiar…* (con confirmación), *Reanalizar*, *Volver*.

## 🧠 Cómo funciona

```mermaid
flowchart LR
    SMC[SMCReader<br/>AppleSMC IOKit] --> Model[SentinelModel]
    PS[ProcessSampler<br/>ps pid,ppid,%cpu] --> Graph[ProcessGraph<br/>árbol de padres + app dueña]
    Graph --> Diag[DiagnosisEngine<br/>reglas + acciones]
    Model --> PS
    Model --> Drone[DroneStateMachine<br/>+ AVPlayerLayer ×2]
    Model --> Disk[DiskAnalyzer<br/>scanner C + statfs]
    Diag --> UI[Tarjeta flotante]
    Disk --> UI
    Drone --> UI
    Drone --> Bar[MenuBarDrone<br/>NSStatusItem animado]
```

| Módulo | Rol |
|---|---|
| `Sources/CSMC/` | Lector SMC en C (IOKit `AppleSMC`) y escáner de disco en C (`lstat`/`readdir`, sin seguir symlinks) |
| `Sources/SentinelCore/` | Núcleo puro y testeable: `SMCReader`, `ProcessSampler`, `ProcessGraph`, `DiagnosisEngine`, `FixExecutor`, `DiskAnalyzer`, `DiskCleaner`, `MCPConfigScanner`, `DroneStateMachine` |
| `Sources/Sentinel/` | App: `NSPanel` flotante, `AVPlayerLayer`/`AVPlayerLooper` con doble layer para cambios sin parpadeo, `NSStatusItem` animado, vistas SwiftUI, recursos (clips ProRes 4444 con alfa, posters, frames de barra) |
| `Tests/SentinelCoreTests/` | 22 tests unitarios (diagnóstico, orígenes, parser `ps`, TOML, estados del dron, analizador/limpiador de disco) |
| `scripts/` | `bundle.sh`, `dmg.sh`, `make-docs.sh` (regenera las imágenes y el video de `docs/`) |

### Decisiones y garantías

- **100 % local y determinista**: no hay red, ni API keys, ni LLM. Todo son reglas, umbrales y heurísticas explícitas en `DiagnosisEngine`/`DiskAnalyzer`. El punto natural para enchufar un LLM a futuro es `DiagnosisEngine.diagnose(...) → [Finding]` y `DiskAnalysis`.
- **Seguridad**: nunca propone matar procesos del sistema (`/System`, `/usr/libexec`, `/usr/sbin`, `WindowServer`, `kernel_task`, etc.), cada acción destructiva pide confirmación, y las limpiezas de disco van a la Papelera salvo la Papelera misma.
- **Temperatura**: muestra el **hotspot** (máximo de los ~46 sensores `Tp/Ts/Tg/Te/TC/TH`) en vez de una lista curada como otras apps; por eso puede marcar más alto que un medidor que solo lee algunos sensores.
- **Doble layer del player**: el clip nuevo se pre-rollea invisible mientras el viejo sigue en pantalla; el intercambio ocurre cuando `AVPlayerLayer.isReadyForDisplay` está listo → cambios de estado sin huecos ni desapariciones.
- **Ventana anclada**: `NSHostingView.sizingOptions = []` para que abrir/cerrar la tarjeta no corra la ventana ni el dron.

## 🗂 Estructura

```
Sources/
  CSMC/            lector SMC + escáner de disco (C, IOKit)
  SentinelCore/    lógica pura testeable
  Sentinel/        app (SwiftUI + AppKit + AVFoundation)
    Resources/     normal/carga/calor/analisis .mov (alfa), posters, frames de barra
Tests/SentinelCoreTests/
scripts/           bundle.sh · dmg.sh · make-docs.sh
docs/              hero, states, menubar, demo.gif, demo.mp4
odd/tasks/         bitácora de desarrollo (specs, tareas, log)
```

## 🧪 Tests

```bash
swift test
```

Cubren: parseo de `ps` con `etime`/`ppid`, gráfico de procesos y "lo generó X", detección de MCP colgado + acciones, protección de daemons, agrupación de procesos, parseo/remoción de TOML de MCP, estados del dron (prioridad térmica, carga sostenida, histéresis), analizador de disco con fixture temporal, cleaner y formateo de bytes.

---

<p align="center"><sub>Hecho con Swift, SwiftUI, AVFoundation, IOKit y un raymarcher en C++ que renderizó al dron. Sin IA, sin tracking, sin dependencias.</sub></p>
