#!/usr/bin/env bash
# Instala el APK, atraviesa el asistente inicial y captura las pantallas reales.
# Sin dependencias fuera del SDK: adb y uiautomator, nada más.
set -uo pipefail
PKG="${PKG:-com.raen.kisara.dev}"
OUT="${OUT:-capturas}"
APK="${APK:-app/build/outputs/apk/debug/app-x86_64-debug.apk}"
mkdir -p "$OUT"

esperar() { for _ in $(seq 1 "$1"); do sleep 1; done; }
tap_texto() {  # tap_texto <texto>  -> pulsa el primer nodo cuyo text contenga el texto
  adb shell uiautomator dump /sdcard/_d.xml >/dev/null 2>&1
  adb pull /sdcard/_d.xml /tmp/_d.xml >/dev/null 2>&1 || return 1
  local xy
  xy=$(python3 - "$1" <<'PY'
import re,sys
t=open('/tmp/_d.xml',encoding='utf-8',errors='replace').read()
for m in re.finditer(r'text="([^"]*)"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t):
    if sys.argv[1].lower() in m.group(1).lower():
        x=(int(m.group(2))+int(m.group(4)))//2; y=(int(m.group(3))+int(m.group(5)))//2
        print(x,y); break
PY
)
  [ -z "$xy" ] && return 1
  adb shell input tap $xy >/dev/null 2>&1
  echo "    tap '$1' en ($xy)"
}

echo "== esperando arranque del sistema"
adb wait-for-device
for i in $(seq 1 120); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break; sleep 2
done
for k in window transition animator; do adb shell settings put global ${k}_scale 0 >/dev/null 2>&1; done
adb shell input keyevent 82 >/dev/null 2>&1 || true

echo "== instalando $APK"
adb install -r "$APK" || { echo "INSTALACION FALLIDA"; exit 1; }

captura() {
  esperar "${2:-2}"
  adb exec-out screencap -p > "$OUT/$1.png" 2>/dev/null
  adb shell uiautomator dump "/sdcard/$1.xml" >/dev/null 2>&1
  adb pull "/sdcard/$1.xml" "$OUT/$1.xml" >/dev/null 2>&1
  echo "  -> $1 ($(stat -c%s "$OUT/$1.png" 2>/dev/null || echo 0) B)"
}

echo "== preparando el almacenamiento sin pasar por el selector del sistema"
adb shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow >/dev/null 2>&1
adb shell mkdir -p /sdcard/Kisara >/dev/null 2>&1

echo "== primer arranque: asistente inicial (se captura tal cual)"
adb shell am start -W -n "$PKG/eu.kanade.tachiyomi.ui.main.MainActivity" >/dev/null 2>&1
captura 01-asistente-tema 10

echo "== el asistente exige carpeta por SAF: se salta por el APK depurable (run-as)"
# 1) dejar constancia de lo que el asistente guarda, para no adivinar a ciegas
adb shell run-as "$PKG" sh -c 'ls -la shared_prefs 2>/dev/null; ls -la files 2>/dev/null; ls -la files/datastore 2>/dev/null' \
  > "$OUT/prefs-antes.txt" 2>&1
adb shell run-as "$PKG" sh -c 'for f in shared_prefs/*.xml; do echo "--- $f"; cat "$f"; done' \
  >> "$OUT/prefs-antes.txt" 2>&1

# 2) marcar el asistente como completado y apuntar al almacenamiento creado
adb shell run-as "$PKG" sh -c '
  for f in shared_prefs/*.xml; do
    sed -i -E "s/(name=\"[^\"]*(onboard|setup|welcome|completed)[^\"]*\"[^>]*value=\")false/\1true/g" "$f"
    sed -i -E "s#(name=\"[^\"]*(storage|directory|uri)[^\"]*\"[^>]*value=\")\"/sdcard/Kisara\"#\1file:///sdcard/Kisara\"#g" "$f"
  done' >/dev/null 2>&1
adb shell run-as "$PKG" sh -c 'for f in shared_prefs/*.xml; do echo "--- $f"; cat "$f"; done' \
  > "$OUT/prefs-despues.txt" 2>&1

adb shell am force-stop "$PKG" >/dev/null 2>&1
adb shell am start -W -n "$PKG/eu.kanade.tachiyomi.ui.main.MainActivity" >/dev/null 2>&1
captura 01b-tras-saltar-asistente 10
if [ "$(stat -c%s "$OUT/01b-tras-saltar-asistente.png")" = "$(stat -c%s "$OUT/01-asistente-tema.png")" ]; then
  echo "  aviso: sigue en el asistente; se atravesara pulsando por texto"
  tap_texto "Next"; captura 02-asistente-almacenamiento 5
  tap_texto "Select a folder"; esperar 4
  tap_texto "USE THIS FOLDER"; tap_texto "Use this folder"; esperar 2
  tap_texto "ALLOW"; tap_texto "Allow"; esperar 4
  tap_texto "Next"; captura 03-asistente-final 5
  tap_texto "Next"; tap_texto "Finish"; tap_texto "Done"; esperar 6
fi

echo "== atravesando el asistente (tema -> almacenamiento -> permiso -> fin)"
tap_texto "Next";                    captura 02-asistente-almacenamiento 5
tap_texto "Select a folder";         esperar 4
adb shell input keyevent 4 >/dev/null 2>&1   # cerrar el selector de carpetas del sistema
esperar 2
tap_texto "Next";                    captura 03-asistente-final 5
tap_texto "Next";                    captura 04-fin-asistente 5
tap_texto "Start";  tap_texto "Done"; tap_texto "Finish"; esperar 6
captura 05-biblioteca 6

echo "== recorrido por la app ya en marcha"
for i in 1 2 3 4 5; do
  adb shell input tap $(( 1080 / 5 * i - 108 )) 2280 >/dev/null 2>&1
  captura "06-pestana-$i" 4
done
adb shell input tap 540 2280 >/dev/null 2>&1; esperar 3
adb shell input swipe 540 1700 540 600 300 >/dev/null 2>&1; captura 07-desliz 3

echo "== menú de la app (tres puntos / ajustes)"
tap_texto "Settings"; tap_texto "More"; esperar 3
captura 08-ajustes 4

echo "== inventario de textos visibles"
python3 - "$OUT" <<'PY'
import sys, glob, re, os
out=sys.argv[1]; vistos=[]
for f in sorted(glob.glob(os.path.join(out,"*.xml"))):
    t=open(f,encoding="utf-8",errors="replace").read()
    for m in re.findall(r'text="([^"]+)"',t):
        m=m.strip().replace("&#10;"," ")
        if m and m not in vistos: vistos.append(m)
open(os.path.join(out,"textos-detectados.txt"),"w",encoding="utf-8").write("\n".join(vistos))
print(f"  {len(vistos)} textos distintos")
PY

echo "== huella: memoria y fotogramas"
{ adb shell dumpsys meminfo "$PKG"; adb shell dumpsys gfxinfo "$PKG" | head -40; } > "$OUT/memoria-y-gpu.txt" 2>/dev/null
adb logcat -d -t 3000 > "$OUT/logcat.txt" 2>/dev/null
echo "== fin: $(ls -1 "$OUT" | wc -l) ficheros"
