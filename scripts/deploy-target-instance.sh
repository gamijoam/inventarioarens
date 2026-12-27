#!/usr/bin/env bash
# scripts/deploy-target-instance.sh
# Despliega una rama/commit en una instancia específica del VPS (o todas).
#
# Uso:
#   bash scripts/deploy-target-instance.sh <target> <branch_or_ref> [opciones]
#
# Targets permitidos:
#   balanzapro | tiendasarens | repuestosavilacar | inventarioarens | all
#
# Opciones:
#   --dist-dir=<path>     Ruta a carpeta frontend/dist precompilada (ej: artifact de GitHub)
#   --skip-migrations    No ejecutar php artisan migrate --force
#   --skip-composer      No ejecutar composer install
#   --clean-checkout     Forzar checkout limpio (git reset --hard origin/<ref>)

set -euo pipefail
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0

TARGET="${1:-}"
REF="${2:-main}"
shift 2 || true

if [ -z "$TARGET" ]; then
  echo "Error: Debes especificar el target (balanzapro|tiendasarens|repuestosavilacar|inventarioarens|all)."
  exit 1
fi

DIST_DIR=""
SKIP_MIGRATIONS=false
SKIP_COMPOSER=false
CLEAN_CHECKOUT=false

for arg in "$@"; do
  case "$arg" in
    --dist-dir=*)
      DIST_DIR="${arg#*=}"
      ;;
    --skip-migrations)
      SKIP_MIGRATIONS=true
      ;;
    --skip-composer)
      SKIP_COMPOSER=true
      ;;
    --clean-checkout)
      CLEAN_CHECKOUT=true
      ;;
    *)
      echo "Opción desconocida: $arg"
      exit 1
      ;;
  esac
done

resolve_instance_meta() {
  local inst="$1"
  case "$inst" in
    balanzapro)
      echo "/opt/balanzapro-cloud:www-data:www-data:8086:app.balanzapro.com"
      ;;
    tiendasarens)
      echo "/opt/tiendasarens-cloud:mavis:mavis:8082:app.tiendasarens.com"
      ;;
    repuestosavilacar)
      echo "/opt/repuestosavilacar-cloud:www-data:www-data:8084:app.repuestosavilacar.com"
      ;;
    inventarioarens)
      echo "/opt/inventarioarens-cloud:www-data:www-data:8080:app.miinventariofacil.com"
      ;;
    *)
      echo ""
      ;;
  esac
}

resolve_coolify_meta() {
  local inst="$1"
  case "$inst" in
    balanzapro)
      echo "/data/coolify/services/lhqymdc3igddlf2yl1mi5dr0/docker-compose.yml:app-lhqymdc3igddlf2yl1mi5dr0"
      ;;
    repuestosavilacar)
      echo "/data/coolify/services/qsarglf0liqbirrfwhj4qvis/docker-compose.yml:app-qsarglf0liqbirrfwhj4qvis"
      ;;
    inventarioarens)
      echo "/data/coolify/services/3e7fv7x1dhena3y86jpjmsph/docker-compose.yml:app-3e7fv7x1dhena3y86jpjmsph"
      ;;
    *)
      echo ""
      ;;
  esac
}

NEED_HOST_PHP_RELOAD=false

deploy_single_instance() {
  local inst="$1"
  local meta
  meta=$(resolve_instance_meta "$inst")

  if [ -z "$meta" ]; then
    echo "Error: Instancia desconocida '$inst'."
    exit 1
  fi

  IFS=":" read -r target_dir target_user target_group target_port target_domain <<< "$meta"

  echo "============================================================"
  echo "==> Desplegando en $inst ($target_domain)"
  echo "    Directorio: $target_dir"
  echo "    Rama/Ref:   $REF"
  echo "============================================================"

  if [ ! -d "$target_dir/.git" ]; then
    echo "Error: El directorio $target_dir no es un repositorio Git válido."
    exit 1
  fi

  cd "$target_dir"

  # 1. Fetch de origin
  echo ">> [1/6] Actualizando referencias remotas..."
  git fetch origin "$REF" --prune

  # 2. Verificar estado del working tree
  local dirty_files
  dirty_files=$(git status --porcelain 2>/dev/null | wc -l)
  if [ "$dirty_files" -gt 0 ]; then
    if [ "$CLEAN_CHECKOUT" = true ]; then
      echo ">> [AVISO] Se detectaron cambios locales no commiteados. --clean-checkout activo: limpiando..."
      git reset --hard "origin/$REF"
      git clean -fd -e "storage/" -e ".env" -e "docker/postgres-data/" -e "docker/db-init/" -e "build/"
    else
      echo ">> [ERROR] El working tree en $target_dir tiene $dirty_files cambios sin commitear."
      echo "   Para no perder cambios, el despliegue se cancela. Usa --clean-checkout si deseas forzar."
      exit 1
    fi
  else
    git checkout "$REF"
    git merge --ff-only "origin/$REF" || git reset --hard "origin/$REF"
  fi

  # 3. Frontend precompilado (si se suministró)
  if [ -n "$DIST_DIR" ] && [ -d "$DIST_DIR" ]; then
    echo ">> [2/6] Sincronizando frontend precompilado desde $DIST_DIR..."
    mkdir -p "$target_dir/frontend/dist"
    rsync -a --delete "$DIST_DIR/" "$target_dir/frontend/dist/"
    if [ -d "$target_dir/frontend/dist/admin" ]; then
      if [ -d "$target_dir/frontend/dist/admin/assets" ]; then
        mkdir -p "$target_dir/frontend/dist/assets"
        rsync -a --delete "$target_dir/frontend/dist/admin/assets/" "$target_dir/frontend/dist/assets/"
      fi
      [ -f "$target_dir/frontend/dist/admin/index.html" ] && cp -f "$target_dir/frontend/dist/admin/index.html" "$target_dir/frontend/dist/index.html"
      [ -f "$target_dir/frontend/dist/admin/favicon.svg" ] && cp -f "$target_dir/frontend/dist/admin/favicon.svg" "$target_dir/frontend/dist/favicon.svg"
    fi
    chown -R "$target_user:$target_group" "$target_dir/frontend/dist"
  elif [ ! -f "$target_dir/frontend/dist/index.html" ]; then
    echo ">> [2/6] frontend/dist/index.html no existe; compilando frontend..."
    pnpm --dir "$target_dir/frontend" run build
    if [ -d "$target_dir/frontend/dist/admin" ]; then
      if [ -d "$target_dir/frontend/dist/admin/assets" ]; then
        mkdir -p "$target_dir/frontend/dist/assets"
        rsync -a --delete "$target_dir/frontend/dist/admin/assets/" "$target_dir/frontend/dist/assets/"
      fi
      [ -f "$target_dir/frontend/dist/admin/index.html" ] && cp -f "$target_dir/frontend/dist/admin/index.html" "$target_dir/frontend/dist/index.html"
      [ -f "$target_dir/frontend/dist/admin/favicon.svg" ] && cp -f "$target_dir/frontend/dist/admin/favicon.svg" "$target_dir/frontend/dist/favicon.svg"
    fi
    chown -R "$target_user:$target_group" "$target_dir/frontend/dist"
  else
    echo ">> [2/6] Sin dist-dir suministrado; se conserva el bundle frontend existente."
  fi

  local coolify_meta coolify_compose="" app_container=""
  coolify_meta=$(resolve_coolify_meta "$inst")
  if [ -n "$coolify_meta" ]; then
    IFS=":" read -r coolify_compose app_container <<< "$coolify_meta"
  fi

  if [ -n "$coolify_compose" ] && [ -f "$coolify_compose" ] && docker ps --format '{{.Names}}' | grep -qx "$app_container"; then
    echo ">> [3/6] Modo Coolify/Docker detectado ($app_container). Reconstruyendo servicios de aplicación..."
    local services=("app" "queue" "sync")
    if docker compose -f "$coolify_compose" config --services | grep -qx "scheduler"; then
      services+=("scheduler")
    fi
    for svc in "${services[@]}"; do
      docker compose -f "$coolify_compose" build "$svc"
    done
    docker compose -f "$coolify_compose" up -d --no-recreate db redis
    docker compose -f "$coolify_compose" up -d --no-deps "${services[@]}"
    docker compose -f "$coolify_compose" start db redis || true

    if [ "$SKIP_MIGRATIONS" = false ]; then
      echo ">> [4/6] Ejecutando migraciones dentro de $app_container..."
      docker exec "$app_container" php artisan migrate --force
    else
      echo ">> [4/6] Migraciones omitidas (--skip-migrations)."
    fi

    echo ">> [5/6] Refrescando cachés de Laravel dentro de $app_container..."
    docker exec "$app_container" php artisan optimize:clear
    docker exec "$app_container" php artisan config:cache
    docker exec "$app_container" php artisan route:cache

    echo ">> [6/6] Verificando salud HTTPS de la instancia..."
    local http_code
    http_code=$(curl -sS -o /dev/null -w "%{http_code}" "https://${target_domain}/" || echo "000")
    echo "   Respuesta HTTPS: $http_code (https://${target_domain}/)"
  else
    NEED_HOST_PHP_RELOAD=true

    # 4. Composer install (si no se omite)
    if [ "$SKIP_COMPOSER" = false ]; then
      echo ">> [3/6] Verificando dependencias Composer..."
      if git diff HEAD@{1} --name-only -- composer.lock 2>/dev/null | grep -q composer.lock; then
        echo "   composer.lock cambió: ejecutando composer install..."
        composer install --no-dev --no-interaction --prefer-dist --optimize-autoloader
      else
        echo "   composer.lock sin cambios recientes; saltando install."
      fi
    else
      echo ">> [3/6] Composer install omitido (--skip-composer)."
    fi

    # 5. Migraciones de DB
    if [ "$SKIP_MIGRATIONS" = false ]; then
      echo ">> [4/6] Ejecutando migraciones de base de datos..."
      php artisan migrate --force
    else
      echo ">> [4/6] Migraciones omitidas (--skip-migrations)."
    fi

    # 6. Caches y optimizaciones
    echo ">> [5/6] Refrescando cachés de Laravel..."
    php artisan optimize:clear
    php artisan config:cache
    php artisan route:cache

    # 7. Permisos de carpetas críticas
    chown -R "$target_user:$target_group" storage bootstrap/cache

    # 8. Healthcheck
    echo ">> [6/6] Verificando salud HTTP de la instancia..."
    local http_code
    http_code=$(curl -sS -o /dev/null -w "%{http_code}" -H "Host: $target_domain" "http://127.0.0.1:${target_port}/" || echo "000")
    echo "   Respuesta HTTP: $http_code (Host: $target_domain en 127.0.0.1:$target_port)"
  fi

  local current_commit
  current_commit=$(git rev-parse --short HEAD)
  echo ">> [OK] $inst desplegada con éxito en commit $current_commit."
}

if [ "$TARGET" = "all" ]; then
  INSTANCES=("balanzapro" "tiendasarens" "repuestosavilacar" "inventarioarens")
  for inst in "${INSTANCES[@]}"; do
    deploy_single_instance "$inst"
  done
else
  deploy_single_instance "$TARGET"
fi

echo "============================================================"
if [ "$NEED_HOST_PHP_RELOAD" = true ]; then
  echo ">> Recargando PHP-FPM del host..."
  systemctl reload php8.4-fpm
fi
echo ">> Despliegue completado con éxito."
