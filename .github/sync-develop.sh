#!/usr/bin/env bash
# Sincroniza develop con main mediante rebase (ver CONTRIBUTING.md, "Publicar").
#
# Úsalo:
#   - después de fusionar un PR develop -> main: GitHub reescribe los commits con
#     "Rebase and merge" y el rebase descarta los duplicados;
#   - después de fusionar un hotfix/* en main: el rebase lleva la corrección a develop;
#   - antes de abrir el PR a main, si main tiene commits que develop no tiene.
#
# Uso:
#   bash .github/sync-develop.sh            # sincroniza y hace push --force-with-lease
#   bash .github/sync-develop.sh --dry-run  # solo muestra qué haría
#
# Seguridad: no hace nada si hay cambios sin confirmar o si tu develop local tiene
# commits sin subir; si el rebase da conflictos lo deshace; el push usa
# --force-with-lease contra el develop remoto que se acaba de descargar.
set -euo pipefail

REMOTE=origin
MAIN=main
DEVELOP=develop
DRY_RUN=false

case "${1:-}" in
  "") ;;
  -n|--dry-run) DRY_RUN=true ;;
  -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
  *) echo "Opción desconocida: $1 (usa --help)" >&2; exit 2 ;;
esac

ok()   { printf '\033[32m✔\033[0m %s\n' "$1"; }
info() { printf '  %s\n' "$1"; }
fail() { printf '\033[31m✘\033[0m %s\n' "$1" >&2; exit 1; }

git rev-parse --git-dir >/dev/null 2>&1 || fail "No estás dentro de un repositorio git"
[ -z "$(git status --porcelain --untracked-files=no)" ] \
  || fail "Hay cambios sin confirmar. Haz commit o git stash antes de sincronizar"
for d in rebase-merge rebase-apply; do
  [ ! -d "$(git rev-parse --git-path "$d")" ] || fail "Hay un rebase en curso. Termínalo o cancélalo (git rebase --abort)"
done

if ORIGINAL=$(git symbolic-ref --quiet --short HEAD); then
  restore() { [ "$(git symbolic-ref --quiet --short HEAD || true)" = "$ORIGINAL" ] || git switch -q "$ORIGINAL"; }
else
  ORIGINAL=$(git rev-parse HEAD)
  restore() { git switch -q --detach "$ORIGINAL"; }
fi

git fetch --quiet --prune "$REMOTE"
git rev-parse -q --verify "$REMOTE/$MAIN" >/dev/null    || fail "No existe $REMOTE/$MAIN"
git rev-parse -q --verify "$REMOTE/$DEVELOP" >/dev/null || fail "No existe $REMOTE/$DEVELOP"

REMOTE_DEVELOP=$(git rev-parse "$REMOTE/$DEVELOP")

# develop local: debe existir y no tener commits sin subir.
if git rev-parse -q --verify "refs/heads/$DEVELOP" >/dev/null; then
  AHEAD=$(git rev-list --count "$REMOTE/$DEVELOP..$DEVELOP")
  [ "$AHEAD" -eq 0 ] || fail "Tu $DEVELOP local tiene $AHEAD commit(s) sin subir. Haz push (o descártalos) y vuelve a ejecutar"
fi

# ¿Hay algo que hacer?
if git merge-base --is-ancestor "$REMOTE/$MAIN" "$REMOTE/$DEVELOP"; then
  ok "$DEVELOP ya contiene $MAIN: no hay nada que sincronizar"
  NEW=$(git rev-list --count "$REMOTE/$MAIN..$REMOTE/$DEVELOP")
  [ "$NEW" -eq 0 ] || info "$DEVELOP tiene $NEW commit(s) pendientes de publicar en $MAIN"
  exit 0
fi

# Clasificación por contenido (patch-id): '-' ya está en main, '+' es nuevo.
CHERRY=$(git cherry "$REMOTE/$MAIN" "$REMOTE/$DEVELOP")
DUP=$(printf '%s\n' "$CHERRY" | grep -c '^-' || true)
KEEP=$(printf '%s\n' "$CHERRY" | grep -c '^+' || true)
BEHIND=$(git rev-list --count "$REMOTE/$DEVELOP..$REMOTE/$MAIN")

echo "Sincronizando $DEVELOP con $MAIN:"
info "$BEHIND commit(s) de $MAIN que $DEVELOP no tiene"
info "$DUP commit(s) de $DEVELOP ya publicados en $MAIN (se descartan)"
if [ "$KEEP" -gt 0 ]; then
  info "$KEEP commit(s) de $DEVELOP nuevos (se reaplican encima de $MAIN):"
  printf '%s\n' "$CHERRY" | sed -n 's/^+ //p' | while read -r sha; do
    info "    $(git log -1 --format='%h %s' "$sha")"
  done
else
  info "Ningún commit nuevo en $DEVELOP: quedará idéntica a $MAIN"
fi

if [ "$DRY_RUN" = true ]; then
  ok "Simulación: no se ha modificado nada"
  exit 0
fi

# Rebase sobre la copia remota de develop (la local ya está comprobada).
git switch -q -C "$DEVELOP" "$REMOTE/$DEVELOP"
git branch -q --set-upstream-to="$REMOTE/$DEVELOP" "$DEVELOP"
if ! git rebase --quiet "$REMOTE/$MAIN" >/dev/null 2>&1; then
  git rebase --abort
  restore
  fail "El rebase de $DEVELOP sobre $MAIN tiene conflictos; no se ha cambiado nada. Resuélvelo a mano: git switch $DEVELOP && git rebase $REMOTE/$MAIN"
fi

if ! git push --quiet --force-with-lease="$DEVELOP:$REMOTE_DEVELOP" "$REMOTE" "$DEVELOP" 2>/dev/null; then
  git switch -q -C "$DEVELOP" "$REMOTE_DEVELOP"
  restore
  fail "Push rechazado: alguien ha subido cambios a $DEVELOP mientras tanto. No se ha cambiado nada; vuelve a ejecutar el script"
fi

if [ "$(git rev-parse "$DEVELOP")" = "$(git rev-parse "$REMOTE/$MAIN")" ]; then
  ok "$DEVELOP sincronizada: ahora es idéntica a $MAIN"
else
  ok "$DEVELOP sincronizada: $MAIN + $KEEP commit(s) pendientes de publicar"
fi

restore
case "$ORIGINAL" in
  "$DEVELOP"|"$MAIN") ;;
  *) info "Estás en '$ORIGINAL'. Para ponerla al día: git rebase $REMOTE/$DEVELOP && git push --force-with-lease" ;;
esac
