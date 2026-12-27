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

# Promover dist/admin a dist/ limpiando assets antiguos para no inflar el contexto Docker
if [ -d "$BALANZAPRO_DIR/frontend/dist/admin" ]; then
  if [ -d "$BALANZAPRO_DIR/frontend/dist/admin/assets" ]; then
    mkdir -p "$BALANZAPRO_DIR/frontend/dist/assets"
    rsync -a --delete "$BALANZAPRO_DIR/frontend/dist/admin/assets/" "$BALANZAPRO_DIR/frontend/dist/assets/"
  fi
  [ -f "$BALANZAPRO_DIR/frontend/dist/admin/index.html" ] && cp -f "$BALANZAPRO_DIR/frontend/dist/admin/index.html" "$BALANZAPRO_DIR/frontend/dist/index.html"
  [ -f "$BALANZAPRO_DIR/frontend/dist/admin/favicon.svg" ] && cp -f "$BALANZAPRO_DIR/frontend/dist/admin/favicon.svg" "$BALANZAPRO_DIR/frontend/dist/favicon.svg"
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
