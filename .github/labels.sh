#!/usr/bin/env bash
# Crea o actualiza las etiquetas que usan las plantillas de issues y PR.
# GitHub NO copia las etiquetas al crear un repo desde una plantilla, y las
# issue forms ignoran sin avisar las etiquetas que no existen.
#
# Uso (desde la raíz del repo nuevo, con `gh` autenticado):
#   bash .github/labels.sh
set -euo pipefail

label() { gh label create "$1" --color "$2" --description "$3" --force; }

label bug           d73a4a "Algo no funciona como debería"
label enhancement   a2eeef "Nueva funcionalidad o mejora"
label documentation 0075ca "Mejoras o añadidos a la documentación"
label content       5319e7 "Contenido nuevo o editado"
label dependencies  0366d6 "Actualización de dependencias (Dependabot)"
label triage        fbca04 "Pendiente de revisar y clasificar"
label question      d876e3 "Se necesita más información"
label duplicate     cfd3d7 "Ya existe una issue o PR igual"
label wontfix       ffffff "No se va a abordar"
