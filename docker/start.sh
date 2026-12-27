#!/usr/bin/env sh
set -eu

mkdir -p /var/www/html/storage/logs \
         /var/www/html/storage/framework/cache \
         /var/www/html/storage/framework/sessions \
         /var/www/html/storage/framework/views \
         /var/www/html/bootstrap/cache

chown -R www-data:www-data /var/www/html/storage /var/www/html/bootstrap/cache

if [ $# -gt 0 ]; then
    exec "$@"
fi

if [ -x /var/www/html/tools/catalog-search/bin/catalog-search ]; then
    /var/www/html/tools/catalog-search/bin/catalog-search -port 18888 -bind 127.0.0.1 >> /var/www/html/storage/logs/catalog-search.log 2>&1 &
fi

if [ -x /var/www/html/tools/ws-hub/bin/ws-hub ]; then
    /var/www/html/tools/ws-hub/bin/ws-hub -port 16666 -bind 127.0.0.1 >> /var/www/html/storage/logs/ws-hub.log 2>&1 &
fi

php-fpm -D
exec nginx -g "daemon off;"
