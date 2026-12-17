# Sentinel — agente flotante de temperatura

Objective: app nativa macOS (Swift/SwiftUI) que flota en pantalla, avisa cuando el CPU pasa de 80°C, explica qué lo calienta y ofrece arreglarlo (matar proceso / quitar MCP de la config).
Branch: `feat/sentinel` · Runner: `swift test` (SwiftPM, macOS 14+)

## Specs

- S1 — Proyecto nuevo en la carpeta de proyectos personales: `~/Work/Personal/sentinel`.
  Check: `ls ~/Work/Personal/sentinel` y `git rev-parse --is-inside-work-tree`.
- S2 — "agente de ia que sea visualmente como algo flotante en mi pantalla".
  Check: `Sentinel.app` arranca, panel `NSPanel` borderless `.statusBar` visible en todos los Spaces, con orbe (ojos/boca) y temperatura.
- S3 — "que me [diga] cuando la temperatura de mi cpu sube de 80 grados".
  Check: lectura SMC real vía IOKit AppleSMC sin root (`--once` imprime peak/avg); alarma se activa en `peak >= threshold` (default 80) y se limpia con histéresis de 4°C.
- S4 — "que [me diga] es lo que lo esta ocasionando".
  Check: `DiagnosisEngine` lista hallazgos con % de CPU: MCP colgados, mediaanalysisd, VMs, simulador iOS, procesos genéricos agrupados; `--once` muestra título/detalle/acciones.
- S5 — "que me de la posibilidad de arreglarlo como mismo lo hiciste tu".
  Check: acciones por hallazgo: matar proceso (SIGTERM→SIGKILL, con confirmación y lista de protegidos) y quitar bloque `[mcp_servers.<nombre>]` de configs Codex/Orca con backup `.bak-sentinel-<ts>`; tests de parseo/remoción.

## Tasks

- T1 — Scaffold SwiftPM + C target CSMC (lector SMC IOKit). `inline` · ✅ · tests/evidence en commit.
- T2 — SentinelCore: SMCReader, ProcessSampler (ps + etime), DiagnosisEngine, MCPConfigScanner, FixExecutor. `inline` · ✅ · 11 tests verdes.
- T3 — UI: NSPanel flotante, orbe con estados de calor, tarjeta de diagnóstico con acciones y confirmación, umbral ajustable, status item. `inline` · ✅ · `Sentinel.app` corre a ~0.4% CPU en reposo.
- T4 — Tests `swift test` (11, 0 fallos) + verificación en vivo (`--once` leyó 89.2°C y detectó el simulador de iOS al 121% como culpable real). `inline` · ✅.
- T5 — Bundle `.app` (LSUIElement, ad-hoc sign) + README + lanzamiento verificado. `inline` · ✅.

## Log

L1 (usuario, 2026-12-16): "ok, muevete a la carpeta de proyectos personales y crea un proyecto ahi, porque quiero crear un agente de ia que sea visualmente como algo flotante en mi pantalla que me cuando la temperatura de mi cpu sube de 80 grados, que es lo que lo esta ocasionando y que me de la posibilidad de arreglarlo como mismo lo hicisite tu"

- Decisión: stack nativo Swift/SwiftUI + C para SMC (probado que lee sensores sin root en Apple Silicon; `powermetrics` exige sudo y no sirve).
- Decisión: cerebro local determinista (sin API keys); `DiagnosisEngine`/`Finding` queda como punto de extensión para un LLM futuro.
- Gotcha: animación `repeatForever` con sombra subía el propio agente a ~20% CPU; reemplazada por `TimelineView` a 2 fps → 0.4% en reposo.
- Gotcha: paths `.app` con espacios rompían el nombre de ejecutable; ahora se usa el nombre del bundle.
- Verificación en vivo: 89.7°C con el iOS Simulator (`CoreSimulator`) a 121–142% CPU, detectado por el propio agente.

L2 (usuario, 2026-12-16): "No me gusta el munnequito que estas sacando, te voy a enviar ahora unos disennos" + zip `Dron-agente.zip` (Guia.md, Dron.cpp, normal.mp4, carga.mp4, calor.mp4).

- S6 — Reemplazar el muñequito por el "Dron centinela" del zip: clips H.264 560×560 24fps de 4s en bucle, solo el estado activo; pausa al ocultarse; Reduce Motion → fotograma fijo; prioridad térmica sobre carga sostenida sin alternar por picos; conservar lectura numérica y texto accesible de estado.
- T6 — `DroneStateMachine` (SentinelCore, testeable) + `DroneView`/`DronePlayerView` (AVQueuePlayer + AVPlayerLooper) + assets en bundle (`Bundle.module`, `.process("Resources")`) + posters para Reduce Motion + panel 196×232 / 380×660. `inline` · ✅ · 15 tests verdes; `--check-resources` OK; app corre ~1% CPU con el clip en loop.

L2b (usuario, 2026-12-16): "pero no tiene animacion, solo estas mostrando una imagen fija, esto es un munneco animado"

- Bug: el observer de `NSWindow.didChangeOcclusionStateNotification` reaccionaba a CUALQUIER ventana y pausaba el player al primer cambio de oclusión ajeno; quedaba congelado en el primer frame. Fix: filtrar `window === container.window`. Verificado con `SENTINEL_DEBUG=1`: tcs=2 (playing), time avanza 2.02s, layer 176×176, ready=true.

L3 (usuario, 2026-12-16): "solo que no me gusta el fondo y el recuadro que engloba el dron, me gustaria que solo se viera el dron y otra cosa, si yo le doy hide al dron me gustria que se fuera para esta barra [barra de menús] si es posible y que ahi haga sus animaciones y si yo lo toco que vuelva a salir"

- S7 — Sin fondo ni recuadro: solo el dron. Se modificó `Dron.cpp` → `DronAlpha.cpp` para renderizar RGBA (alfa=1 en impactos del dron, 0 en fondo/piso) y se generaron 3 clips ProRes 4444 con alfa (360×360, yuva444p10le, 96 frames, ~10MB c/u) + posters PNG con alfa. `DroneView` ya no tiene clipShape/overlay/shadow; `AVPlayerLayer.videoGravity = .resizeAspect` sobre fondo transparente.
- S8 — Hide → barra de menús animada y clic para volver: `MenuBarDrone` (NSStatusItem con 50 frames alfa 44px a 12 fps por estado, 22pt); clic izq. togglea panel (oculto → anima en la barra; visible → frame fijo), clic der. menú; clic derecho del dron flotante → "Ocultar en la barra de menús".
- T7 — `DronAlpha.cpp` + assets (3 `.mov`, posters, 150 frames `bar-*.png`) + `MenuBarDrone.swift` + AppDelegate/DroneView/panel 212×236. `inline` · ✅ · `--check-resources` OK (3 videos, posters, 50 frames por estado); app ~1.1% CPU; log del player: itemStatus=1, player reproduce.

L4 (usuario, 2026-12-16): "cuando cambia de animaciones, puede haber delay entre una y otra y se pierde el dron, se desaparece ... se cambia de posicion el dron, se corre mas para la derecha o mas a la izquierda ... los contornos del dron estan como pixelados un poco"

- Fix parpadeo/delay: 3 players pre-creados al attach; KVO de `status` → preroll warm-up; en el cambio se mantiene el clip viejo visible mientras el nuevo hace `seek(.zero)` + `preroll`, y recién se intercambia el `layer.player` (commitSwitch + fallback 0.3s).
- Fix desplazamiento: siempre `seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)` en cada cambio (antes al volver a un player ya usado reanudaba a mitad de loop, con pose/desplazamiento distinto); el pose t=0 queda centrado y alineado.
- Fix bordes pixelados: `DronAA.cpp` con supersampling 3×3 y salida 480×480 (antes 360 con alfa binario), ProRes 4444 alfa; posters y frames de barra regenerados (crop 404×404 → 72px).
- T8 — Render AA + RAMS + assets + Coordinator preload/switch. `inline` · ✅ · log: `switched state=carga prerolt=true`, sin crash; 15/15 tests.

L5 (usuario, 2026-12-16): "se sigue desapareciendo cuando cambia de animacion, sobre todo cuando va para rojo y vira"

- Causa: asignar `layer.player = nuevo` en el `AVPlayerLayer` limpia el contenido hasta que el primero frame se decodifica (aunque el player tenga frames por `preroll`); "prerolt=true" no garantiza frame en pantalla. Además el estado rojo↔naranja alternaba cada ~3s con temp cerca de 80.
- Fix: dos `AVPlayerLayer` apilados (activo + idle). En cada cambio el clip nuevo se prepara invisible en el layer idle (seek 0 + play) y recién cuando `isReadyForDisplay` (KVO) se hace el flip de visibilidad + hide del viejo en un solo `CATransaction` con acciones deshabilitadas; fallback 0.45s. Cancelación correcta si el estado vuelve al que estaba visible.
- Fix extra: `droneMinDwell` 4s en `SentinelModel` (entrar en calor es inmediato; el resto espera 4s) para no alternar clips por oscilar alrededor del umbral.
- T9 — Doble layer con handoff + dwell. `inline` · ✅ · log de prueba con carga: `handoff start` → `handoff done reason=readyForDisplay tcs=2` en todos los cambios; 15/15 tests.

L6 (usuario, 2026-12-16): "no ... mira este video para qeu veas como se sigue moviendo de lugar" (Screen Recording movido a ~/Documents; Desktop bloqueado por TCC).

- Diagnóstico con la grabación: el dron salta ~168pt en horizontal exactamente al abrir/cerrarse la tarjeta (alarma rojo→naranja). Causa: `NSHostingView` de macOS 26 auto-redimensiona la ventana cuando cambia el frame SwiftUI (380×660 ↔ 212×236) anclando arriba-izquierda; cuando corría nuestro `resize()` ya veía el frame cambiado, así que el anclaje a la derecha no se aplicaba y el dron (alineado derecha) se corría.
- Fix: `hosting.sizingOptions = []` en AppDelegate; ahora la ventana solo la dimensiona `resize()` anclando el borde superior derecho. Verificado por log: collapsed `containerScreen.x=-216` == expanded `containerScreen.x=-216` (antes cambiaba 12→180), top y constante.

L7 (usuario, 2026-12-16): "quiero mas detalles cuando me muestra los procesos que estan consumiendo mucho, quiero saber quien genera esos procesos, por ejemplo, antes me dijo que dotnet consumiea mucho, pero no se que app me genera ese proceso"

- S9 — Cada hallazgo muestra quién generó el proceso: `ProcessSample` ahora incluye `ppid` (`ps -Ao pid,ppid,%cpu,etime,command`); `ProcessGraph` (nuevo) resuelve padre/cadena hasta launchd y detecta la app `.app` dueña entre los ancestros; `Finding.originLines` se muestra debajo del detalle en la tarjeta y en `--once`.
- T10 — ProcessGraph + parser con ppid + UI origins + tests (18 verdes). `inline` · ✅ · `--once` real: "Lo generó Orca Agents: pi (PID 59094) ← node ← zsh ← login ← Orca Agents (PID 3357) ← launchd (PID 1)".

L8 (usuario, 2026-12-16): "a veces esta desfasado la animacion con los grados que muestra. Quiero implementar algo, que es un analisis de el disco duro del mac. Por ejemplo, si le doy click derecho, analizame el disco el va a poner una animacion de el robot con espejuelos y no va a cambiar hasta que venga con un analisis del disco duro en cuanto a almacenamiento y una interfaz para poder limpiar el disco como mismo lo harias tu si yo te lo pido"

- S10 — Desfase animación/grados: se quitó el dwell de 4s en SentinelModel; temperatura, alarma y estado del dron se calculan en el mismo tick y el chip de estado/color sigue al `droneState` mostrado.
- S11 — Análisis del disco: menú contextual "Analizar el disco…"; estado `DroneState.analisis` (clip con espejuelos mint, 480×480 AA, poster, 50 frames barra) que se mantiene hasta terminar; `DiskAnalyzer` (SentinelCore) escanea home en paralelo con escáner C `cscan_path_alloc` (CSMC) y volumen vía `statfs`; `DiskCleaner` mueve hijos a Papelera con `trashItem` (la Papelera misma se vacía permanente) con confirmación; `DiskPanelView` muestra barra de volumen, top carpetas, sugerencias de limpieza con seguridad, Mostrar en Finder, Limpiar, Reanalizar y Volver. CLI `--disk`.
- T11 — `DiskAnalyzer.swift`, C scanner, `DiskPanelView.swift`, modelo/estados, assets analisis, tests (22 verdes). `inline` · ✅ · `--disk` real: 260GB en 2.65M archivos en 52s; sugerencias 33.7GB (Cachés 17GB, CoreSimulator 9.4GB, npm 4.8GB, DerivedData 1.75GB…).

L9 (usuario, 2026-12-16): "esta escaneando el disco y me cambio la imagen para lo de la temperatura y ademas se me desaparece la ventana donde veo el escaneo"

- Causa: el escaneo (CPU intensivo) calienta y dispara la alarma térmica durante el scan → `updateAlarmState` armaba `autoExpanded=true` y al bajar la temp hacía `expanded=false`, colapsando la ventana del análisis; además `refreshDiagnosis`/`applyDroneState` volvían el clip al de temperatura.
- Fix: mientras `showDiskPanel || diskScanning`, la alarma no toca `expanded`/`autoExpanded` ni refresca el diagnóstico; `toggleExpanded` bloquea colapsar durante el scan; `syncDroneState` mantiene `.analisis` mientras `diskScanning` (verificado por log: alarmas on/off durante el scan pero el drone sigue en analisis; recién al `disk analysis done report=true duration=48.0s` vuelve al clip de temperatura y la ventana queda expanded=true).

L10 (usuario, 2026-12-17): "quiero agregar la temperatura de los fanes" (RPM de los ventiladores)

- S12 — Leer ventiladores: CSMC `smc_read_key_u8` ("FNum") + `FanReader` en SentinelCore (`F{i}Ac`, `F{i}Mn`, `F{i}Mx`; `FanStatus` con compactText/detailText/percent). Chip del dron: `64°C · 3.0k rpm · En calma`; cabecera de la tarjeta: `Fans (2): 2986 + 3200 rpm · 40%`; `--once` lo imprime.
- T12 — FanReader + integración + tests (25 verdes). `inline` · ✅ · real: "Fans (2): 2986 + 3200 rpm · 40%".
