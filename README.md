# TempSentinel

Un agente flotante para macOS que vigila la temperatura del CPU/SoC y te dice qué te está calentando la Mac cuando cruza el umbral (80°C por defecto), con botones para arreglarlo.

## Qué hace

- **Lee la temperatura real** vía AppleSMC (IOKit), sin root, en Apple Silicon.
- **Orbe flotante** siempre visible (nivel `statusBar`, aparece en todos los Spaces): verde ≤ 70°C, naranja cerca del umbral, rojo + pulso cuando te pasa de 80°C.
- **Diagnóstico al abrir/encender**: lista los procesos que más CPU consumen y los clasifica:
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
