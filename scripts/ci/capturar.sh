#!/usr/bin/env bash
# Instala el APK en el emulador y deja capturas + inventario real de la interfaz.
# Sin dependencias fuera del SDK: adb y uiautomator, nada más.
set -uo pipefail
PKG="com.raen.kisara.dev"
ACT="eu.kanade.tachiyomi.ui.main.MainActivity"
OUT="${OUT:-capturas}"
APK="${APK:-app/build/outputs/apk/debug/app-x86_64-debug.apk}"
mkdir -p "$OUT"

echo "== esperando a que el sistema termine de arrancar"
adb wait-for-device
for i in $(seq 1 120); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 2
done
adb shell input keyevent 82 >/dev/null 2>&1 || true   # desbloquear
adb shell settings put global window_animation_scale 0 >/dev/null 2>&1 || true
adb shell settings put global transition_animation_scale 0 >/dev/null 2>&1 || true
adb shell settings put global animator_duration_scale 0 >/dev/null 2>&1 || true

echo "== instalando $APK"
adb install -r "$APK" || { echo "INSTALACION FALLIDA"; exit 1; }

captura() {  # captura <nombre>
  sleep "${2:-2}"
  adb exec-out screencap -p > "$OUT/$1.png" 2>/dev/null
  adb shell uiautomator dump "/sdcard/$1.xml" >/dev/null 2>&1
  adb pull "/sdcard/$1.xml" "$OUT/$1.xml" >/dev/null 2>&1
  echo "  -> $1"
}

echo "== arrancando la app"
adb shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1
captura 01-arranque 8

# Recorrido: cualquier toque falla en silencio y no detiene la tanda.
echo "== recorrido por las pestañas inferiores"
for i in 1 2 3 4 5; do
  adb shell input tap $(( 1080 / 5 * i - 108 )) 2280 >/dev/null 2>&1
  captura "02-pestana-$i" 3
done

echo "== deslizamientos y menús"
adb shell input tap 540 2280 >/dev/null 2>&1; sleep 2
adb shell input swipe 540 1700 540 600 300 >/dev/null 2>&1; captura 03-desliz-1 2
adb shell input swipe 540 1700 540 600 300 >/dev/null 2>&1; captura 03-desliz-2 2
adb shell input keyevent 4 >/dev/null 2>&1; sleep 1

echo "== inventario de textos visibles en cada captura"
python3 - "$OUT" <<'PY'
import sys, glob, re, os
out = sys.argv[1]
vistos = []
for f in sorted(glob.glob(os.path.join(out, "*.xml"))):
    t = open(f, encoding="utf-8", errors="replace").read()
    for m in re.findall(r'text="([^"]+)"', t):
        m = m.strip()
        if m and m not in vistos:
            vistos.append(m)
destino = os.path.join(out, "textos-detectados.txt")
open(destino, "w", encoding="utf-8").write("\n".join(vistos))
print(f"  {len(vistos)} textos distintos -> {destino}")
PY

echo "== estado del sistema para el informe"
{ adb shell dumpsys meminfo "$PKG"; adb shell dumpsys gfxinfo "$PKG" | head -40; } > "$OUT/memoria-y-gpu.txt" 2>/dev/null
adb logcat -d -t 2000 > "$OUT/logcat.txt" 2>/dev/null

echo "== fin: $(ls -1 "$OUT" | wc -l) ficheros en $OUT"
