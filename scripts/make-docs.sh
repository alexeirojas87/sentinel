#!/bin/bash
# Regenerates the visual assets in docs/ (hero, states, menubar, demo.mp4, demo.gif).
# Requires Google Chrome (headless screenshots) and ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="$ROOT/docs"
RES="$ROOT/Sources/Sentinel/Resources"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT" "$TMP/profile"

render() { # html width height png
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --no-default-browser-check --user-data-dir="$TMP/profile" \
    --window-size="$2,$3" --screenshot="$4" "file://$1" >/dev/null 2>&1
}

cat > "$TMP/base.css" <<'CSS'
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1280px;height:720px;overflow:hidden}
body{background:#070b14;color:#eef2ff;font-family:"Helvetica Neue",Helvetica,Arial,sans-serif;-webkit-font-smoothing:antialiased;position:relative}
.bg{position:absolute;inset:0;background:radial-gradient(900px 520px at 78% 40%,rgba(64,224,190,.16),transparent 60%),radial-gradient(900px 600px at 10% 90%,rgba(64,140,255,.14),transparent 60%),linear-gradient(160deg,#0a0f1c 0%,#0b1220 55%,#06090f 100%)}
.grid{position:absolute;inset:0;background-image:linear-gradient(rgba(255,255,255,.035) 1px,transparent 1px),linear-gradient(90deg,rgba(255,255,255,.035) 1px,transparent 1px);background-size:48px 48px}
.content{position:relative;z-index:2;display:flex;height:100%;padding:70px 84px;gap:30px;align-items:center}
.left{max-width:650px}
.right{flex:1}
.badge{display:inline-block;font-size:16px;font-weight:600;letter-spacing:.4px;color:#7fe7c4;background:rgba(64,224,190,.12);border:1px solid rgba(64,224,190,.25);border-radius:999px;padding:7px 16px;margin-bottom:22px}
h1{font-size:118px;line-height:.95;letter-spacing:-4px;background:linear-gradient(100deg,#eafff8,#7fe7c4 55%,#5ab8ff);-webkit-background-clip:text;color:transparent;margin-bottom:18px}
h2{font-size:54px;line-height:1.06;letter-spacing:-1.8px;color:#f4f7ff;margin-bottom:22px}
p.sub{font-size:27px;color:#a9b6d3;line-height:1.35;margin-bottom:26px}
.chips{display:flex;gap:12px;flex-wrap:wrap;margin-top:6px}
.chip{font-size:18px;color:#c9d6f2;background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.12);border-radius:999px;padding:9px 18px}
ul.f{list-style:none;display:flex;flex-direction:column;gap:15px}
ul.f li{font-size:22px;color:#c8d4ee;padding-left:34px;position:relative;line-height:1.32}
ul.f li:before{content:"";position:absolute;left:0;top:8px;width:14px;height:14px;border-radius:50%;background:linear-gradient(135deg,#7fe7c4,#4aa8ff);box-shadow:0 0 14px rgba(64,224,190,.6)}
code.mono{font-family:Menlo,monospace;font-size:15px;color:#8ff0d0;background:rgba(64,224,190,.08);border:1px solid rgba(64,224,190,.2);border-radius:10px;padding:10px 14px;display:inline-block;margin-top:14px}
.card{background:rgba(255,255,255,.045);border:1px solid rgba(255,255,255,.1);border-radius:20px;padding:22px 18px;display:flex;flex-direction:column;align-items:center;gap:8px;text-align:center}
.card img{width:170px;height:170px;object-fit:contain}
.card h3{font-size:20px;letter-spacing:-.2px}
.card p{font-size:13px;color:#93a2c2;line-height:1.25}
.center{display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;text-align:center;gap:18px;padding:60px}
CSS

# --- video background slides (drone comes from ffmpeg overlay) ---
cat > "$TMP/s1.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">macOS · SwiftUI · IOKit</div>
<h1>Sentinel</h1>
<p class="sub">El centinela flotante de tu Mac.</p>
<div class="chips"><span class="chip">🌡 Temperatura</span><span class="chip">⚙︎ Procesos</span><span class="chip">💾 Disco</span></div>
</div><div class="right"></div></div>
</body></html>
HTML

cat > "$TMP/s2.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">01 · Temperatura</div>
<h2>Sabe cuándo tu Mac<br>se está calentando</h2>
<ul class="f">
<li>Lee 46 sensores SMC reales, sin root</li>
<li>Alerta a los 80 °C con histéresis</li>
<li>Dron: calma → carga → rojo con gotas</li>
</ul></div><div class="right"></div></div>
</body></html>
HTML

cat > "$TMP/s3.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">02 · Procesos</div>
<h2>Te dice QUÉ lo está<br>calentando</h2>
<ul class="f">
<li>Rankea por CPU y agrupa por app</li>
<li>Resuelve el árbol de padres hasta launchd</li>
<li>Mata procesos o quita MCP colgados</li>
</ul>
<code class="mono">Lo generó Orca Agents: pi (PID 59094) ← node ← zsh ← launchd</code>
</div><div class="right"></div></div>
</body></html>
HTML

cat > "$TMP/s4.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">03 · Disco</div>
<h2>Analiza y limpia<br>tu disco</h2>
<ul class="f">
<li>Escaneo en paralelo: 260 GB en 2,65 M archivos</li>
<li>Carpetas más grandes de tu home</li>
<li>Limpieza sugerida con nivel de riesgo y confirmación</li>
</ul></div><div class="right"></div></div>
</body></html>
HTML

cat > "$TMP/s5.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">04 · Barra de menús</div>
<h2>Se esconde en la barra<br>y sigue animándose</h2>
<p class="sub">Clic en el dron de la barra para bajarlo.<br>Clic derecho para ocultarlo o analizar el disco.</p>
</div><div class="right"></div></div>
</body></html>
HTML

cat > "$TMP/s6.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="center">
<div class="badge">macOS 14+ · Swift 5.10 · sin dependencias · 100% local</div>
<h1 style="font-size:96px;letter-spacing:-3px">Sentinel</h1>
<p class="sub" style="font-size:30px;color:#cfdaf3;margin-bottom:6px">github.com/alexeirojas87/sentinel</p>
<p class="sub" style="font-size:18px;margin:0">Temperatura · Procesos · Disco</p>
</div>
</body></html>
HTML

for n in 1 2 3 4 5 6; do render "$TMP/s$n.html" 1280 720 "$TMP/s$n.png"; done

# --- README hero (1280x640) ---
cat > "$TMP/hero.html" <<HTML
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"><style>
html,body{width:1280px;height:640px}
.content{padding:56px 78px;gap:40px}
h1{font-size:96px}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:14px;width:440px}
.grid2 img{width:100%;height:190px;object-fit:contain}
</style></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="content"><div class="left">
<div class="badge">macOS · SwiftUI · IOKit</div>
<h1>Sentinel</h1>
<p class="sub" style="font-size:24px;margin-bottom:18px">El centinela flotante de tu Mac: temperatura, procesos y disco.</p>
<div class="chips"><span class="chip">🌡 Temperatura</span><span class="chip">⚙︎ Procesos</span><span class="chip">💾 Disco</span></div>
</div>
<div class="grid2">
<img src="file://$RES/poster-normal.png"><img src="file://$RES/poster-carga.png">
<img src="file://$RES/poster-calor.png"><img src="file://$RES/poster-analisis.png">
</div></div></body></html>
HTML
render "$TMP/hero.html" 1280 640 "$OUT/hero.png"

# --- README states (1280x460) ---
cat > "$TMP/states.html" <<HTML
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"><style>
html,body{width:1280px;height:460px}
.wrap{display:grid;grid-template-columns:repeat(4,1fr);gap:18px;padding:36px 54px;position:relative;z-index:2}
.card img{width:150px;height:150px}
</style></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="wrap">
<div class="card"><img src="file://$RES/poster-normal.png"><h3>En calma</h3><p>Sistema tranquilo, clip cian en bucle.</p></div>
<div class="card"><img src="file://$RES/poster-carga.png"><h3>Carga elevada</h3><p>Un proceso sostenido ≥ 50% CPU.</p></div>
<div class="card"><img src="file://$RES/poster-calor.png"><h3>Alerta de calor</h3><p>Pasa el umbral: rojo, gotas y tarjeta de diagnóstico.</p></div>
<div class="card"><img src="file://$RES/poster-analisis.png"><h3>Analizando disco</h3><p>Espejuelos menta hasta que llega el reporte.</p></div>
</div></body></html>
HTML
render "$TMP/states.html" 1280 460 "$OUT/states.png"

# --- README menu bar (1280x220) ---
cat > "$TMP/menubar.html" <<HTML
<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="base.css"><style>
html,body{width:1280px;height:220px}
.mb{position:absolute;top:44px;left:0;right:0;height:48px;background:linear-gradient(180deg,rgba(30,36,52,.92),rgba(16,20,30,.92));border-bottom:1px solid rgba(255,255,255,.08);display:flex;align-items:center;justify-content:flex-end;gap:22px;padding:0 26px;z-index:2}
.ico{width:20px;height:20px;border-radius:5px;background:rgba(255,255,255,.22)}
.ico.r{border-radius:50%}
.dot{width:8px;height:8px;border-radius:50%;background:#7fe7c4;position:absolute;left:16px;top:16px}
.clock{font-size:16px;color:#dfe6f6;letter-spacing:.2px}
.mb img{width:38px;height:38px;object-fit:contain}
.temp{font-size:20px;font-weight:600;color:#dce6f8;font-variant-numeric:tabular-nums;margin-left:-14px}
.cap{position:absolute;bottom:26px;left:0;right:0;text-align:center;font-size:17px;color:#9fb0cf;z-index:2}
</style></head><body>
<div class="bg"></div><div class="grid"></div>
<div class="mb">
<span class="ico"></span><span class="ico r"></span><span class="ico"></span><span class="ico r"></span><span class="ico"></span>
<img src="file://$RES/bar-normal-00.png"><span class="temp">62°</span>
<span class="ico"></span><span class="ico r"></span><span class="ico"></span>
<span class="clock">Wed Dec 17&nbsp;&nbsp;4:00 PM</span>
</div>
<div class="cap">El icono de la barra es el mismo dron animado, con los grados al lado; al ocultarlo se queda animándose ahí.</div>
</body></html>
HTML
render "$TMP/menubar.html" 1280 220 "$OUT/menubar.png"

# --- presentation video ---
seg() { # name bg dur mov x y size
  local name="$1" bg="$2" dur="$3" mov="$4" x="$5" y="$6" size="$7"
  local fadein="0.3"
  local fadeoutstart
  fadeoutstart=$(python3 -c "print(round($dur - 0.35, 2))")
  ffmpeg -y -v error -loop 1 -t "$dur" -i "$TMP/$bg.png" \
    -stream_loop -1 -t "$dur" -i "$RES/$mov.mov" \
    -filter_complex "[1:v]scale=$size:$size:flags=lanczos,format=rgba[dr];[0:v][dr]overlay=$x:$y:format=auto,fade=t=in:st=0:d=$fadein,fade=t=out:st=$fadeoutstart:d=0.35,format=yuv420p[v]" \
    -map "[v]" -r 30 -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p -movflags +faststart "$TMP/$name.mp4"
}
seg v1 s1 4 normal 760 130 450
seg v2 s2 4 calor 760 130 450
seg v3 s3 4 carga 760 120 450
seg v4 s4 4 analisis 760 130 450
seg v5 s5 3.5 normal 760 130 450
ffmpeg -y -v error -loop 1 -t 3 -i "$TMP/s6.png" \
  -filter_complex "fade=t=in:st=0:d=0.35,fade=t=out:st=2.65:d=0.35,format=yuv420p[v]" \
  -map "[v]" -r 30 -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p -movflags +faststart "$TMP/v6.mp4"
printf "file '%s'\n" "$TMP/v1.mp4" "$TMP/v2.mp4" "$TMP/v3.mp4" "$TMP/v4.mp4" "$TMP/v5.mp4" "$TMP/v6.mp4" > "$TMP/list.txt"
ffmpeg -y -v error -f concat -safe 0 -i "$TMP/list.txt" -c copy -movflags +faststart "$OUT/demo.mp4"
ffmpeg -y -v error -t 9 -i "$OUT/demo.mp4" -vf "fps=10,scale=720:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128:stats_mode=diff[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3" "$OUT/demo.gif"
echo "docs updated:"
ls -la "$OUT"
