#!/usr/bin/env bash
# scripts/build-balanzapro.sh
# Compila el frontend para BalanzaPro y redespliega el contenedor Coolify.
set -euo pipefail
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0

BALANZAPRO_DIR="/opt/balanzapro-cloud"
COOLIFY_COMPOSE="/data/coolify/services/lhqymdc3igddlf2yl1mi5dr0/docker-compose.yml"
APP_CONTAINER="app-lhqymdc3igddlf2yl1mi5dr0"

echo "=== Compilando frontend para BalanzaPro ==="
cd "$BALANZAPRO_DIR/frontend"
pnpm run build

# Copiar el build de dist/admin a dist/ para servicio web
if [ -d "$BALANZAPRO_DIR/frontend/dist/admin" ]; then
  cp -rf "$BALANZAPRO_DIR/frontend/dist/admin/"* "$BALANZAPRO_DIR/frontend/dist/"
fi

chown -R www-data:www-data "$BALANZAPRO_DIR/frontend/dist"

echo "=== Redesplegando contenedor app en Coolify ==="
docker compose -f "$COOLIFY_COMPOSE" build app
docker compose -f "$COOLIFY_COMPOSE" up -d --no-recreate db redis
docker compose -f "$COOLIFY_COMPOSE" up -d --no-deps app
docker compose -f "$COOLIFY_COMPOSE" start db redis || true

echo "=== Limpiando caches de Laravel dentro de $APP_CONTAINER ==="
docker exec "$APP_CONTAINER" php artisan optimize:clear

echo "=== Listo: app.balanzapro.com actualizado con exito ==="
