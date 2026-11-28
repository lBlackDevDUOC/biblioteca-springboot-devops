#!/usr/bin/env bash
# ============================================================
# BRANCH PROTECTION - Rama main
# ============================================================
# Reglas:
#   - Solo se integra por Pull Request (nada de push directo)
#   - Los checks del pipeline deben estar en verde
#   - Conversaciones del PR resueltas antes del merge
#   - Sin force push ni borrado de la rama
#   - Las reglas también aplican a administradores
#
# Uso (requiere gh autenticado con permisos de administrador):
#   bash scripts/proteger-rama-main.sh
# ============================================================
set -euo pipefail

REPO="${REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"

gh api --method PUT "repos/$REPO/branches/main/protection" \
  -H "Accept: application/vnd.github+json" \
  --input - <<'JSON'
{
  "required_status_checks": {
    "strict": false,
    "contexts": [
      "0. Auditoría de cumplimiento",
      "1. Snyk - Dependencias",
      "2. Pruebas JUnit + JaCoCo",
      "3. SonarCloud - Quality Gate",
      "4. Docker multistage"
    ]
  },
  "enforce_admins": true,
  "required_pull_request_reviews": {
    "required_approving_review_count": 0,
    "dismiss_stale_reviews": true,
    "require_code_owner_reviews": false
  },
  "restrictions": null,
  "required_conversation_resolution": true,
  "allow_force_pushes": false,
  "allow_deletions": false
}
JSON

echo
echo "Rama main protegida en $REPO. Reglas activas:"
gh api "repos/$REPO/branches/main/protection" --jq '{
  checks_obligatorios: .required_status_checks.contexts,
  aplica_a_admins: .enforce_admins.enabled,
  requiere_pull_request: (.required_pull_request_reviews != null),
  force_push: .allow_force_pushes.enabled,
  borrar_rama: .allow_deletions.enabled
}'
