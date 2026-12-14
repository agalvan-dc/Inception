FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
	nginx \
	openssl \
	ca-certificates \
	curl \
	gettext-base \
	&& rm -rf /var/lib/apt/lists/* \
	&& mkdir -p /etc/nginx/ssl /etc/nginx/templates /run/nginx /var/www/html \
	&& rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf

COPY conf/nginx.conf /etc/nginx/nginx.conf
COPY conf/default.conf /etc/nginx/templates/default.conf
COPY tools/entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

EXPOSE 443

ENTRYPOINT ["/entrypoint.sh"]
