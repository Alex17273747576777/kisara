#!/usr/bin/env python3
"""Comprueba que NINGÚN módulo de Kisara se queda sin ejecutar sus tests.

Nace de un fallo medido: `./gradlew :app:testDebugUnitTest` devuelve BUILD SUCCESSFUL y no ejecuta
los 61 tests de `:domain`. Quien ejecute «los tests» con esa sola tarea deja fuera el 86 % de las
pruebas y ve verde.

Este script compara, módulo a módulo, cuántos ficheros de test existen con cuántos ficheros de
resultado se generaron. Si un módulo tiene tests y no resultados, falla.

Uso:
    python3 scripts/comprobar_tests.py            # usa el último build de cada módulo
    python3 scripts/comprobar_tests.py --autoprueba
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent


def modulos_con_tests() -> dict[str, int]:
    """Módulo (tal como aparece en settings.gradle.kts) -> número de ficheros de test."""
    salida = {}
    for f in RAIZ.rglob('src/test/**/*.kt'):
        if 'build' in f.parts or '.git' in f.parts:
            continue
        # el módulo es el primer directorio bajo la raíz
        modulo = f.relative_to(RAIZ).parts[0]
        salida[modulo] = salida.get(modulo, 0) + 1
    return salida


def resultados_por_modulo() -> dict[str, int]:
    """Módulo -> número de ficheros XML de resultados en build/test-results."""
    salida = {}
    for f in RAIZ.rglob('build/test-results/**/*.xml'):
        partes = f.relative_to(RAIZ).parts
        if len(partes) < 2:
            continue
        salida[partes[0]] = salida.get(partes[0], 0) + 1
    return salida


def comprobar() -> int:
    con_tests = modulos_con_tests()
    con_resultados = resultados_por_modulo()
    if not con_tests:
        print('  no hay tests en el árbol: ¿estás en la raíz del repo?')
        return 2

    print(f'{"módulo":<24} {"ficheros de test":>17} {"resultados":>11}  veredicto')
    fallos = 0
    for modulo, n in sorted(con_tests.items()):
        r = con_resultados.get(modulo, 0)
        if r == 0:
            veredicto = 'SIN EJECUTAR'
            fallos += 1
        else:
            veredicto = 'ok'
        print(f'{modulo:<24} {n:>17} {r:>11}  {veredicto}')

    print(f'\n  módulos con tests: {len(con_tests)} · sin ejecutar: {fallos}')
    if fallos:
        tareas = ' '.join(f':{m}:testDebugUnitTest' for m in sorted(con_tests)
                          if con_resultados.get(m, 0) == 0)
        print(f'  ejecuta: ./gradlew {tareas}')
        print('  o mejor, la tarea agregada: ./gradlew test')
    return 1 if fallos else 0


def autoprueba() -> int:
    """Se prueba con un árbol de mentira: 2 módulos, uno con resultados y otro sin."""
    import tempfile
    fallos = 0
    with tempfile.TemporaryDirectory() as tmp:
        global RAIZ
        original = RAIZ
        RAIZ = Path(tmp)
        (RAIZ / 'app' / 'src/test/kotlin').mkdir(parents=True)
        (RAIZ / 'app/src/test/kotlin/T.kt').write_text('class T')
        (RAIZ / 'domain' / 'src/test/java').mkdir(parents=True)
        (RAIZ / 'domain/src/test/java/D.kt').write_text('class D')
        (RAIZ / 'app/build/test-results/testDebugUnitTest').mkdir(parents=True)
        (RAIZ / 'app/build/test-results/testDebugUnitTest/T.xml').write_text('<testsuite/>')

        con = modulos_con_tests()
        if con != {'app': 1, 'domain': 1}:
            print(f'  FALLO: cuenta mal los módulos -> {con}')
            fallos += 1
        res = resultados_por_modulo()
        if res != {'app': 1}:
            print(f'  FALLO: cuenta mal los resultados -> {res}')
            fallos += 1
        cod = comprobar()
        if cod != 1:
            print(f'  FALLO: no detectó el módulo sin ejecutar (código {cod})')
            fallos += 1
        RAIZ = original
    print(f'  autoprueba comprobar_tests: 3 comprobaciones, {fallos} fallos')
    return 1 if fallos else 0


if __name__ == '__main__':
    if '--autoprueba' in sys.argv:
        raise SystemExit(autoprueba())
    raise SystemExit(comprobar())
