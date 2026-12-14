#!/bin/sh
set -eu

: "${DOMAIN_NAME:=agalvan-.42.fr}"

SSL_DIR="/etc/nginx/ssl"
CRT="$SSL_DIR/inception.crt"
KEY="$SSL_DIR/inception.key"

mkdir -p "$SSL_DIR" /run/nginx

if [ ! -f "$CRT" ] || [ ! -f "$KEY" ]; then
	echo "Generating self-signed certificate for ${DOMAIN_NAME}..."
	openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
		-keyout "$KEY" \
		-out "$CRT" \
		-subj "/C=ES/ST=Madrid/L=Madrid/O=42/OU=Inception/CN=${DOMAIN_NAME}" \
		-addext "subjectAltName=DNS:${DOMAIN_NAME},DNS=www.${DOMAIN_NAME}"
	chmod 600 "$KEY"
	chmod 644 "$CRT"
fi

envsubst '${DOMAIN_NAME}' < /etc/nginx/templates/default.conf > /etc/nginx/conf.d/default.conf

exec nginx -g 'daemon off;'
