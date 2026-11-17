#!/usr/bin/env bash

# restore.sh - Restauracion de WordPress
# RA3 - Practica 2

set -euo pipefail

# Evitar conversion de rutas de Git Bash
export MSYS_NO_PATHCONV=1

cd "$(dirname "$0")/.."

DESTINO="backups"

# Si no se indica fecha, mostrar las copias disponibles
if [ "$#" -eq 0 ]; then
    echo "Copias de seguridad disponibles:"
    echo ""

    for f in "$DESTINO"/db_*.sql.gz; do
        [ -f "$f" ] || continue
        FECHA="${f##*/db_}"
        FECHA="${FECHA%.sql.gz}"

        if [ -f "$DESTINO/wp-content_$FECHA.tar.gz" ]; then
            echo "$FECHA"
        fi
    done

    echo ""
    echo "Uso: ./scripts/restore.sh AAAAMMDD-HHMMSS"
    exit 0
fi

FECHA="$1"

F_DB="$DESTINO/db_$FECHA.sql.gz"
F_WP="$DESTINO/wp-content_$FECHA.tar.gz"

# Comprobar que existen ambas copias
if [ ! -f "$F_DB" ] || [ ! -f "$F_WP" ]; then
    echo "ERROR: no se encuentran las dos copias."
    exit 1
fi

# Comprobar que los servicios estan activos
for servicio in db wordpress; do
    if ! docker compose ps --status running --services | grep -qx "$servicio"; then
        echo "ERROR: el servicio $servicio no esta iniciado."
        exit 1
    fi
done

# Comprobar integridad
gzip -t "$F_DB" "$F_WP"

echo "======================================"
echo " RESTAURACION DE WORDPRESS"
echo "======================================"
echo "Fecha: $FECHA"
echo "Base de datos: $F_DB"
echo "Archivos: $F_WP"
echo ""
echo "ATENCION: se sobrescribiran los datos actuales."
read -r -p 'Escribe SI para continuar: ' CONFIRMACION

if [ "$CONFIRMACION" != "SI" ]; then
    echo "Restauracion cancelada."
    exit 0
fi

# 1. Restaurar MariaDB
echo "-> Restaurando base de datos..."

gunzip -c "$F_DB" | docker compose exec -T db sh -c '
    exec mariadb -u"$WP_DB_USER" -p"$WP_DB_PASSWORD" "$WP_DB_NAME"
'

# 2. Preparar directorio temporal
echo "-> Preparando archivos..."

docker compose exec -T wordpress sh -c \
    'rm -rf /tmp/wp-restore && mkdir -p /tmp/wp-restore'

# 3. Extraer wp-content
echo "-> Restaurando wp-content..."

cat "$F_WP" | docker compose exec -T wordpress \
    tar -xzf - -C /tmp/wp-restore

# 4. Sustituir wp-content actual
docker compose exec -T wordpress sh -c '
    test -d /tmp/wp-restore/wp-content &&
    rm -rf /var/www/html/wp-content &&
    mv /tmp/wp-restore/wp-content /var/www/html/wp-content &&
    rmdir /tmp/wp-restore
'

echo ""
echo "======================================"
echo " RESTAURACION COMPLETADA"
echo "======================================"
