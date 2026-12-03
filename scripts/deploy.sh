#!/usr/bin/env bash
# Déploie une version de TechTicket, avec retour automatique à la version précédente en cas d'échec.
# Usage manuel : ./scripts/deploy.sh 0.1.1
# Via la CD    : la version arrive dans SSH_ORIGINAL_COMMAND (clé SSH restreinte à ce script)
set -euo pipefail

APP_DIR=/opt/techticket
cd "$APP_DIR"

# 1. La version : en argument (usage manuel) ou transmise par SSH (CD)
VERSION="${1:-${SSH_ORIGINAL_COMMAND:-}}"

# 2. Validation stricte : uniquement X.Y.Z (empêche l'injection de commandes)
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "❌ Version invalide : '$VERSION' (format attendu : X.Y.Z)" >&2
  exit 1
fi

COMPOSE=(docker compose -f docker-compose.prod.yml --env-file .env.prod --env-file .env.version)
DOMAIN=$(grep -E '^DOMAIN=' .env.prod | cut -d= -f2)
PREVIOUS=$(grep -E '^TAG=' .env.version 2>/dev/null | cut -d= -f2 || true)

# Vérifie de bout en bout (Caddy → API → PostgreSQL → Redis), pendant 2 minutes maximum
wait_healthy() {
  for _ in $(seq 1 24); do
    if curl -fsS --max-time 5 "https://${DOMAIN}/api/health" | grep -q '"status":"ok"'; then
      return 0
    fi
    sleep 5
  done
  return 1
}

echo "🚀 Déploiement de la version ${VERSION} (version actuelle : ${PREVIOUS:-aucune})"
echo "TAG=${VERSION}" > .env.version

if "${COMPOSE[@]}" pull && "${COMPOSE[@]}" up -d && wait_healthy; then
  echo "✅ Version ${VERSION} en ligne"
  docker image prune -f > /dev/null
  exit 0
fi

# 3. Échec : on revient à la version précédente
echo "❌ La version ${VERSION} ne fonctionne pas : retour à ${PREVIOUS:-aucune}" >&2
if [[ -n "$PREVIOUS" ]]; then
  echo "TAG=${PREVIOUS}" > .env.version
  "${COMPOSE[@]}" up -d && wait_healthy && echo "↩️  Version ${PREVIOUS} rétablie" >&2
fi
exit 1