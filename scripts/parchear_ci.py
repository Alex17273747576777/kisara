#!/usr/bin/env python3
"""Añade el paso de tests al workflow que publica el APK, entre el formato y el build.

Motivo: `.github/workflows/build.yml` construye, firma y publica el APK sin ejecutar ni una prueba.
El único workflow con tests es `build_benchmark.yml`, que no es el que publica.

Se usa la tarea agregada `test`, que recorre todos los módulos — `:app:testDebugUnitTest` deja fuera
los 61 tests de `:domain` (medido).
"""
from pathlib import Path

RUTA = Path('/var/tmp/taller/kisara/.github/workflows/build.yml')
texto = RUTA.read_text(encoding='utf-8')

ANCLA = """      - name: Build Kisara Preview APK"""

NUEVO = """      - name: Unit tests
        # La tarea agregada `test` recorre todos los módulos. `:app:testDebugUnitTest` devuelve
        # BUILD SUCCESSFUL sin ejecutar los 61 tests de `:domain` (medido el 2026-12-03).
        run: ./gradlew test -Penable-updater --no-configuration-cache

      - name: Comprobar que ningún módulo se queda sin ejecutar sus tests
        run: python3 scripts/comprobar_tests.py

      - name: Build Kisara Preview APK"""

if 'Unit tests' in texto:
    print('  ya estaba')
else:
    if ANCLA not in texto:
        raise SystemExit('  ERROR: no encuentro el ancla del build')
    RUTA.write_text(texto.replace(ANCLA, NUEVO, 1), encoding='utf-8')
    print('  paso de tests añadido')
