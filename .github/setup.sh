#!/usr/bin/env bash
# Configuración inicial de un repositorio creado desde esta plantilla.
# GitHub no copia al repo nuevo ni las etiquetas ni los ajustes ni las reglas de rama.
#
# Modelo de ramas (ver CONTRIBUTING.md):
#   main     -> lo publicado. Solo recibe PRs desde develop o hotfix/*, con "Rebase and merge".
#   develop  -> integración (rama por defecto). Recibe PRs de las ramas de tarea y admite
#               commits directos y force-push (para hacer rebase sobre main). No se borra.
#
# Uso (desde la raíz del repo, con `gh` autenticado y permisos de administración):
#   bash .github/setup.sh
#
# Es idempotente: se puede ejecutar varias veces. Los pasos que el repo no admite
# (por visibilidad o plan de GitHub) se omiten con un aviso, sin fallar.
set -euo pipefail

cd "$(dirname "$0")/.."

ok()   { printf '  \033[32m✔\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m⚠\033[0m %s\n' "$1"; }
step() { printf '\n\033[1m%s\033[0m\n' "$1"; }

command -v gh >/dev/null || { echo "Necesitas GitHub CLI: https://cli.github.com/" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Ejecuta antes: gh auth login" >&2; exit 1; }

REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
VISIBILITY=$(gh repo view --json visibility --jq .visibility)
echo "Configurando $REPO ($VISIBILITY)"

# ---------------------------------------------------------------------------
step "1. Etiquetas"
bash .github/labels.sh >/dev/null
ok "Etiquetas creadas o actualizadas (.github/labels.sh)"

# ---------------------------------------------------------------------------
step "2. Ramas main y develop"
# Un repo creado desde la plantilla solo recibe la rama por defecto (que puede ser
# main o develop), así que se crea la que falte a partir de ella.
DEFAULT_BRANCH=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)
DEFAULT_SHA=$(gh api "repos/$REPO/git/ref/heads/$DEFAULT_BRANCH" --jq .object.sha)
for branch in main develop; do
  if gh api "repos/$REPO/branches/$branch" --silent 2>/dev/null; then
    ok "La rama $branch ya existe"
  else
    gh api -X POST "repos/$REPO/git/refs" --silent -f ref="refs/heads/$branch" -f sha="$DEFAULT_SHA"
    ok "Rama $branch creada desde $DEFAULT_BRANCH"
  fi
done
gh api -X PATCH "repos/$REPO" --silent -f default_branch=develop
ok "develop es la rama por defecto (destino de PRs y de Dependabot)"

# ---------------------------------------------------------------------------
step "3. Ajustes de merge"
# - Squash: para PRs de tarea -> develop cuando no se han limpiado los commits en local.
# - Rebase: para PRs ya limpios -> develop, y SIEMPRE para develop/hotfix -> main.
# - Merge commit: desactivado (historial lineal).
gh api -X PATCH "repos/$REPO" --silent \
  -F allow_squash_merge=true \
  -F allow_rebase_merge=true \
  -F allow_merge_commit=false \
  -F allow_update_branch=true \
  -f squash_merge_commit_title=PR_TITLE \
  -f squash_merge_commit_message=PR_BODY
ok "Squash y rebase permitidos, merge commit desactivado, título del PR en los squash"

# ---------------------------------------------------------------------------
step "4. Reporte privado de vulnerabilidades"
if [ "$VISIBILITY" = "PUBLIC" ]; then
  gh api -X PUT "repos/$REPO/private-vulnerability-reporting" --silent
  ok "Activado (enlazado desde SECURITY.md)"
else
  warn "Solo disponible en repos públicos: indica otro canal de contacto en SECURITY.md"
fi

# ---------------------------------------------------------------------------
step "5. Reglas de las ramas"
RULESETS_OK=true

# apply_ruleset <nombre> <json>: crea el ruleset o lo actualiza si ya existe.
apply_ruleset() {
  local name=$1 body=$2 existing method endpoint err
  if ! existing=$(gh api "repos/$REPO/rulesets" --jq ".[] | select(.name == \"$name\") | .id" 2>/dev/null); then
    warn "Ruleset \"$name\": rulesets no disponibles (en repos privados requieren GitHub Pro, Team o Enterprise)"
    RULESETS_OK=false; return
  fi
  if [ -n "$existing" ]; then method=PUT; endpoint="repos/$REPO/rulesets/$existing"
  else method=POST; endpoint="repos/$REPO/rulesets"; fi
  if err=$(printf '%s' "$body" | gh api -X "$method" "$endpoint" --input - --silent 2>&1); then
    ok "Ruleset \"$name\" aplicado"
  else
    warn "Ruleset \"$name\": $err"
    RULESETS_OK=false
  fi
}

# main: solo por PR, solo "Rebase and merge", historial lineal, checks del título y del origen
# (pr-base.yml, que exige que el PR venga de develop o de hotfix/*).
apply_ruleset main '{
  "name": "main",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["refs/heads/main"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "required_linear_history" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": true,
        "allowed_merge_methods": ["rebase"] } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": false,
        "required_status_checks": [
          { "context": "Validar título", "integration_id": 15368 },
          { "context": "Origen del PR", "integration_id": 15368 } ] } }
  ]
}'

# develop: no se puede borrar e historial lineal. Se permiten commits directos y
# force-push (necesario para hacer rebase de develop sobre main).
apply_ruleset develop '{
  "name": "develop",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["refs/heads/develop"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "required_linear_history" }
  ]
}'

# ---------------------------------------------------------------------------
step "6. Borrado de ramas tras el merge"
# Al fusionar develop -> main, GitHub borraría develop si nada lo protege.
if [ "$RULESETS_OK" = true ]; then
  gh api -X PATCH "repos/$REPO" --silent -F delete_branch_on_merge=true
  ok "Activado: se borran las ramas de tarea; main y develop están protegidas"
else
  gh api -X PATCH "repos/$REPO" --silent -F delete_branch_on_merge=false
  warn "Desactivado: sin rulesets, GitHub borraría develop al fusionarla en main. Borra las ramas de tarea a mano"
fi

printf '\n\033[32mListo.\033[0m Revisa los pasos marcados con ⚠ y el apartado "Adaptar la plantilla" del README.\n'
