# 06 — NGINX and TLS

NGINX is the public face of the infrastructure. It must be the **only** entry point, on
**port 443 only**, with **TLSv1.2 and/or TLSv1.3**. It serves static files and forwards
PHP requests to the `wordpress` container.

---

## Responsibilities

| Responsibility | In NGINX? | Notes |
| :--- | :---: | :--- |
| TLS termination | Yes | Port 443, TLS 1.2/1.3 only |
| Serve static files | Yes | Directly from `wp_data` |
| Route `/wp-admin`, permalinks | Yes | `try_files` + FastCGI |
| Execute PHP | **No** | php-fpm runs in `wordpress` |
| Store WordPress data | No | `wp_data` volume |
| Store database | No | `db_data` volume |

---

## Dockerfile contract

You write it; this is the checklist.

| Item | Requirement |
| :--- | :--- |
| Base image | Penultimate stable Alpine or Debian, pinned (no `latest`) |
| Packages | `nginx`, `openssl`, and `curl`/`wget` if used by the healthcheck |
| Config | Copy `nginx.conf` and the `server` block into the image |
| Certificate | Self-signed cert/key with CN and SAN = `<login>.42.fr` |
| Port | `EXPOSE 443` |
| Process | `CMD ["nginx", "-g", "daemon off;"]` |
| Entrypoint | Optional; if used, finish with `exec "$@"` |
| Secrets | The TLS key is not a password, but do not commit it; generate at build or runtime |

### Where to generate the certificate?

Two valid approaches:

1. **At build time** (`RUN openssl req ...`): simple, the cert is baked into the image.
   The key is not a secret in the credential sense, but it is still a key; do not commit
   it, and regenerate the image if it leaks.
2. **At container start** (entrypoint): generate into a writable path if missing. More
   flexible, and the key can be stored in a volume. Slightly more code.

For a self-signed development certificate, build time is acceptable and easier to defend:
"the certificate is self-signed for local evaluation; the private key never enters Git."

### Certificate requirements

- Common Name (CN): `<login>.42.fr`.
- Subject Alternative Name (SAN): `DNS:<login>.42.fr` — modern browsers validate SAN, not
  CN.
- RSA 2048 or 4096, or ECDSA P-256.
- Validity: 365 days is fine.
- No passphrase on the key (NGINX must start unattended).
- Key permissions: `600`, owned by the NGINX master process (usually root).

Example generation shape (you write the final script):

```sh
openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
  -keyout /etc/nginx/ssl/nginx.key \
  -out /etc/nginx/ssl/nginx.crt \
  -subj "/CN=<login>.42.fr" \
  -addext "subjectAltName=DNS:<login>.42.fr"
```

`-addext` requires a reasonably recent OpenSSL. If your base image's OpenSSL is older,
use a temporary config file with `[v3_req]` and `subjectAltName`.

---

## `nginx.conf` contract

The global file handles process-level settings:

- `user` (the worker user, e.g. `nginx` on Alpine, `www-data` on Debian);
- `worker_processes auto;`
- `error_log` and `pid`;
- `events { worker_connections ...; }`
- `http { include mime.types; ... include /etc/nginx/conf.d/*.conf; }`

Keep it close to the distribution default; you do not need to rewrite everything.

---

## `default.conf` (server block) contract

| Directive / block | Purpose |
| :--- | :--- |
| `listen 443 ssl;` | Only HTTPS; no `listen 80` |
| `server_name <login>.42.fr;` | Match the domain |
| `ssl_certificate` / `ssl_certificate_key` | Certificate paths |
| `ssl_protocols TLSv1.2 TLSv1.3;` | Forbidden: TLSv1, TLSv1.1 |
| `ssl_ciphers` | Strong 1.2 cipher list; 1.3 ciphers are configured separately |
| `ssl_prefer_server_ciphers on;` | Prefer server order |
| `ssl_session_cache` / `ssl_session_timeout` | Optional performance |
| `root /var/www/html;` | Shared `wp_data` volume |
| `index index.php index.html;` | WordPress entry point |
| `client_max_body_size 64m;` | Uploads and plugin/theme installs |
| `location /` | `try_files $uri $uri/ /index.php?$args;` |
| `location ~ \.php$` | `fastcgi_pass wordpress:9000;` + params |
| `location ~* \.(css|js|png|jpg|jpeg|gif|svg|webp|ico|woff2?)$` | Cache static assets |
| `location ~ /\.` | Deny hidden files |
| `location = /favicon.ico` | Optional log suppression |
| `add_header` | Optional security headers (see below) |

### FastCGI details that break people

The PHP location must include:

```nginx
include fastcgi_params;
fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
fastcgi_pass wordpress:9000;
```

Why each line matters:

- `fastcgi_pass wordpress:9000` — Docker DNS resolves `wordpress` to the container IP.
  `127.0.0.1:9000` is wrong because php-fpm is in another container.
- `include fastcgi_params` — provides `QUERY_STRING`, `REQUEST_METHOD`, `CONTENT_TYPE`,
  `CONTENT_LENGTH`, `SERVER_PROTOCOL`, etc.
- `SCRIPT_FILENAME` — php-fpm needs the absolute path of the script. Without it, you get
  "File not found" or "Primary script unknown".
- If you use `alias` instead of `root`, `SCRIPT_FILENAME` must be adjusted; avoid `alias`
  for this project.

### WordPress permalinks

WordPress pretty permalinks (e.g. `/2026/12/hello-world/`) do not correspond to real
files. Without a fallback, NGINX returns 404. Use:

```nginx
location / {
    try_files $uri $uri/ /index.php?$args;
}
```

### Security headers (optional but nice)

Do not overdo it; a broken CSP can break the WordPress admin. Safe basics:

- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: SAMEORIGIN`
- `Referrer-Policy: strict-origin-when-cross-origin`
- `Permissions-Policy` (optional)
- HSTS only if you understand the consequences (self-signed cert + HSTS can be annoying;
  skip it for local evaluation).

### TLS 1.3 ciphers

`ssl_ciphers` controls TLS 1.2. TLS 1.3 ciphersuites are configured with
`ssl_conf_command Ciphersuites ...` on newer NGINX/OpenSSL, but the defaults are safe.
You do not need to customize them for the subject.

---

## Exposing only 443

Compose:

```yaml
services:
  nginx:
    ports:
      - "443:443"
```

Do **not** add `"80:80"`. If you want a redirect from HTTP to HTTPS, you cannot publish
port 80 under the subject's rules; the browser must use `https://` directly. A redirect
server on another port is not useful. Skip it.

---

## Mounting the WordPress volume

NGINX needs to read static files from `wp_data`:

```yaml
volumes:
  - wp_data:/var/www/html:ro
```

Read-only is safer: NGINX never writes to the site files. WordPress (php-fpm) has the
read-write mount. If you use `:ro`, make sure your static file permissions allow the
NGINX worker user to read them.

---

## Healthcheck

A simple check that proves TLS is up:

```yaml
healthcheck:
  test: ["CMD-SHELL", "curl -kf https://localhost/ || exit 1"]
  interval: 30s
  timeout: 5s
  retries: 3
  start_period: 10s
```

If `curl` is not installed, install it or use `wget --no-check-certificate -q -O /dev/null
https://localhost/`. Verify the exact flags supported by your base image's `wget`.

---

## Verification

### From the VM or host

```bash
curl -k -I https://<login>.42.fr
curl -k https://<login>.42.fr | head
curl -k https://<login>.42.fr/wp-admin/ | head
```

Expected: HTTP 200/302, WordPress HTML, no certificate verification error with `-k`.

### TLS protocol

```bash
openssl s_client -connect <login>.42.fr:443 -servername <login>.42.fr </dev/null 2>/dev/null \
  | grep -E 'Protocol|Cipher'
```

Expected: `Protocol: TLSv1.2` or `TLSv1.3`.

Reject old protocols explicitly:

```bash
openssl s_client -tls1_1 -connect <login>.42.fr:443 </dev/null
# must fail (handshake failure / no protocols available)

nmap --script ssl-enum-ciphers -p 443 <VM_IP>
# the report must list only TLSv1.2 and TLSv1.3; no TLSv1.0/1.1
```

### Certificate SAN

```bash
openssl x509 -in /path/to/nginx.crt -noout -text | grep -A1 'Subject Alternative Name'
```

Expected: `DNS:<login>.42.fr`.

### Only 443 is public

```bash
nmap -p 1-10000 <VM_IP>
```

Expected: only `443/tcp` open (plus SSH if the VM exposes it, which is outside Docker).
No `80`, no `3306`, no `9000`.

### NGINX config syntax

```bash
docker compose exec nginx nginx -t
```

Expected: `syntax is ok` and `test is successful`.

### Reachability from NGINX to php-fpm

```bash
docker compose exec nginx sh -c 'nc -zv wordpress 9000'
```

Expected: `wordpress (172.x.x.x:9000) open`. If `nc` is not installed, use `curl` to a
PHP endpoint or install `netcat-openbsd` in the image for debugging (remove it later if
you care about image size).

---

## Common errors and fixes

| Symptom | Likely cause | Fix |
| :--- | :--- | :--- |
| `502 Bad Gateway` | php-fpm not running / wrong host:port | Check `docker compose ps`, `wordpress:9000` |
| `504 Gateway Timeout` | php-fpm too slow / DB unreachable | Check WordPress logs, DB health |
| `404` on all pages except home | Missing `try_files` | Add fallback to `/index.php?$args` |
| `403 Forbidden` | NGINX cannot read `wp_data` / hidden file rule | Fix permissions, review `location ~ /\.` |
| `File not found` from php-fpm | Missing/incorrect `SCRIPT_FILENAME` | Add the param, use `root` not `alias` |
| TLS handshake fails | Wrong cert path, key mismatch, protocol mismatch | `nginx -t`, check paths, `openssl s_client` |
| Browser warns about certificate | Self-signed (expected) | Accept for local eval; SAN must match domain |
| `nginx: [emerg] cannot load certificate` | File missing or unreadable | Check build/entrypoint, permissions |
| Port 443 already in use | Another service on the host | `ss -lntp | grep 443`, stop it |
| Port 80 open | Added `80:80` | Remove it |

---

## Defense questions

**Q: Why is NGINX the only entry point?**
A: It is the only container with a published port. It terminates TLS and proxies only the
requests that need PHP, so the database and application server are never directly
reachable from the host network.

**Q: Why not put PHP in the NGINX container?**
A: The subject forbids it, and separation of concerns is better: NGINX handles TLS/static
files, php-fpm handles application code. Each can be scaled, restarted, and secured
independently.

**Q: Why TLS 1.2 and 1.3 only?**
A: TLS 1.0 and 1.1 are deprecated and have known weaknesses. The subject requires 1.2 or
1.3 only; allowing both is the standard modern configuration.

**Q: Why a self-signed certificate?**
A: The domain is local and there is no public CA. A self-signed certificate still encrypts
traffic and demonstrates TLS configuration. The browser warning is expected; the SAN
matches the domain.

**Q: How does NGINX find the WordPress container?**
A: Through Docker's embedded DNS on the user-defined network. `fastcgi_pass
wordpress:9000` resolves the service name to the container IP.
