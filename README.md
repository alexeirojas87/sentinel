# TempSentinel

Un agente flotante para macOS que vigila la temperatura del CPU/SoC y te dice qué te está calentando la Mac cuando cruza el umbral (80°C por defecto), con botones para arreglarlo.

## Qué hace

- **Lee la temperatura real** vía AppleSMC (IOKit), sin root, en Apple Silicon.
- **Dron centinela flotante** sin fondo ni recuadro: clips ProRes 4444 **con canal alfa** (renderizados desde `Dron.cpp` con transparencia), en bucle de 4s para cada estado — `normal.mov` (reposo, cian), `carga.mov` (carga sostenida, ámbar), `calor.mov` (alarma térmica, rojo + gotas). El estado térmico tiene prioridad sobre la carga; la carga sostenida exige 3 muestras seguidas (6s) con un proceso ≥ 50% CPU y baja con 3 muestras ≤ 25% (histéresis, sin parpadeo por picos). Respeta **Reducir movimiento** (fotograma fijo con alfa) y pausa el clip cuando la ventana está oculta. Conserva la temperatura numérica y el texto accesible de estado.
- **Barra de menús**: el icono de la barra es el mismo dron animado (50 frames alfa a 12 fps por estado). Clic izquierdo en el icono = ocultar el dron flotante (queda animándose en la barra) / clic de nuevo = vuelve a salir; clic derecho = menú (mostrar/ocultar, salir). También se puede ocultar desde el clic derecho del dron flotante ("Ocultar en la barra de menús").
- **Análisis del disco** (clic derecho en el dron → "Analizar el disco…"): el dron se pone **espejuelos** (estado `analisis`, clip mint con gafas) y no cambia hasta terminar. Escanea la carpeta personal en paralelo (escáner en C con `lstat`, ~2.6M archivos en ~50s) y muestra en la tarjeta:
  - uso del volumen (total/usado/libre) con barra;
  - carpetas más grandes del home con botón **Mostrar** en Finder;
  - **limpieza sugerida** con tamaño y nivel de riesgo (Seguro/Cuidado/Permanente): Cachés, DerivedData, CoreSimulator, DeviceSupport, backups de iPhone, Papelera, npm/Gradle/Cargo/pub/Go/~/.cache. Cada una con confirmación y botón *Limpiar* (mueve los hijos a la Papelera con `trashItem`; salvo la Papelera misma que se vacía permanente), log de resultados y botón *Reanalizar*.
  - CLI: `swift run TempSentinel --disk` imprime el mismo análisis en texto.
- **Diagnóstico al abrir/encender**: lista los procesos que más CPU consumen, **de dónde salen** y los clasifica:
  - **Origen**: para cada proceso resuelve el árbol de padres (`pid → ppid`) y muestra la cadena hasta `launchd`, marcando la app `.app` que lo lanzó (ej. `Lo generó Orca Agents: pi (PID 59094) ← node (59093) ← zsh (59079) ← login ← Orca Agents (3357) ← launchd`). Así sabés qué app genera un `dotnet`, un `pi`, un helper, etc.
  - Clasificación:
  - Servidores MCP colgados (ej. `azmcp` huérfano de `npx` al 99% por días) → ofrece **matar el proceso** y **quitar el bloque `[mcp_servers.<nombre>]`** de los configs de Codex/Orca (con backup `.bak-tempsentinel-<ts>`).
  - `mediaanalysisd` (Photos) → explica que es normal, ofrece esperar o matar.
  - VMs (`com.apple.Virtualization.VirtualMachine`, UTM/QEMU) → ofrecer cerrar.
  - Simulador de iOS (`CoreSimulator`) → ofrecer cerrar.
  - Procesos genéricos agrupados por app, con **matar** (con confirmación) o **ignorar**.
- **Protecciones**: nunca ofrece matar `WindowServer`, `kernel_task`, daemons de `/System`, `/usr/libexec`, `/usr/sbin`, ni a sí mismo.
- **Umbral ajustable** con − / + (50–110°C, persiste en `UserDefaults`) y **histéresis** de 4°C para no saltar al límite.
- Icono en la barra de menú (`🌡`) para mostrar/ocultar o salir.

## Uso

```bash
./scripts/bundle.sh          # compila release y arma TempSentinel.app
open TempSentinel.app        # lanza el agente
```

Desde terminal, sin UI:

```bash
swift run TempSentinel --once      # temperatura + top CPU + diagnóstico
swift run TempSentinel --sensors   # dump de todos los sensores SMC
```

## Distribución (DMG)

```bash
./scripts/dmg.sh     # compila, empaqueta TempSentinel.app y crea dist/TempSentinel.dmg
```

El DMG trae `TempSentinel.app`, el symlink a `Applications` y un `LEEME.txt` con instrucciones. La app va firmada **ad-hoc** (no notarizada por Apple), así que en otra Mac Gatekeeper va a pedir confirmación la primera vez: clic derecho → Abrir (macOS 14 o anterior) o Ajustes → Privacidad y seguridad → "Abrir de todos modos" (macOS 15+). Para que abra sin fricción habría que firmarla con un certificado *Developer ID Application* y notarizarla (`notarytool`); el `bundle.sh` y `dmg.sh` quedan listos para cambiar `codesign --sign -` por el Developer ID cuando lo tengas.

## Tests

```bash
swift test
```

Cubre: parseo de `ps`, formatos de `etime`, detección de MCP colgado con acciones de kill y de config, protección de procesos del sistema, agrupación de procesos genéricos, simulador, parseo y remoción de secciones TOML de MCP.

## Estructura

```
Sources/CSMC/          Lector SMC en C (IOKit AppleSMC)
Sources/SentinelCore/  Lógica pura: SMCReader, ProcessSnapshot, Diagnosis, MCPConfig, FixExecutor
Sources/TempSentinel/  App: NSPanel flotante + SwiftUI + modelo observable
Tests/SentinelCoreTests/
scripts/bundle.sh      Empaqueta .app con Info.plist (LSUIElement) y ad-hoc sign
```

## Nota de diseño

El "cerebro" es un motor de reglas local (determinista, sin red ni API keys). Para sumar un LLM más adelante, el punto de extensión es `DiagnosisEngine` / `Finding`: ya devuelve hallazgos estructurados con procesos y acciones asociadas.
