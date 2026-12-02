#!/usr/bin/env bash

# backup.sh - Copias de seguridad WordPress
# RA3 - Practica 2

set -euo pipefail

cd "$(dirname "$0")/.."

DESTINO="backups"
CONSERVAR=7
FECHA="$(date +%Y%m%d-%H%M%S)"

F_DB="$DESTINO/db_$FECHA.sql.gz"
F_WP="$DESTINO/wp-content_$FECHA.tar.gz"

trap 'echo "ERROR: copia incompleta" >&2; rm -f "$F_DB" "$F_WP"' ERR

mkdir -p "$DESTINO"

echo "== Copia de seguridad $FECHA =="

# Comprobar servicios
for servicio in db wordpress; do
    if ! docker compose ps --status running --services | grep -qx "$servicio"; then
        echo "ERROR: servicio $servicio no iniciado" >&2
        exit 1
    fi
done

# Copia de MariaDB
echo "-> Volcando base de datos..."

docker compose exec -T db sh -c '
    : "${WP_DB_USER:?falta WP_DB_USER}" "${WP_DB_NAME:?falta WP_DB_NAME}"
    exec mariadb-dump --single-transaction --no-tablespaces \
    -u"$WP_DB_USER" -p"$WP_DB_PASSWORD" "$WP_DB_NAME"' \
    | gzip > "$F_DB"

# Copia de wp-content
echo "-> Empaquetando wp-content..."

MSYS_NO_PATHCONV=1 docker compose exec -T wordpress tar -czf - -C /var/www/html wp-content > "$F_WP"

# Verificar archivos
gzip -t "$F_DB" "$F_WP"

[ "$(gunzip -c "$F_DB" | grep -c 'CREATE TABLE')" -gt 0 ] || {
    echo "ERROR: el volcado no contiene tablas" >&2
    exit 1
}

# Conservar las ultimas 7 copias
for patron in 'db_*.sql.gz' 'wp-content_*.tar.gz'; do
    ls -1t "$DESTINO"/$patron 2>/dev/null |
    tail -n +"$((CONSERVAR + 1))" |
    xargs -r rm -f --
done

echo "OK. Copia guardada:"
ls -lh "$F_DB" "$F_WP"

echo "Copias disponibles: $(ls -1 "$DESTINO"/db_*.sql.gz | wc -l)"
