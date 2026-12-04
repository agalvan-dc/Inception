# 12 — Troubleshooting

Work from the outside in: DNS → TLS → NGINX → php-fpm → WordPress → MariaDB → volumes.
Each layer has a small set of checks. Do not change three things at once.

---

## First commands to run for any problem

```bash
docker compose -f srcs/docker-compose.yml ps
docker compose -f srcs/docker-compose.yml logs --tail=100
docker compose -f srcs/docker-compose.yml config >/dev/null && echo "COMPOSE OK"
```

Then narrow down:

```bash
docker compose -f srcs/docker-compose.yml logs --tail=100 nginx
docker compose -f srcs/docker-compose.yml logs --tail=100 wordpress
docker compose -f srcs/docker-compose.yml logs --tail=100 mariadb
```

---

## DNS / domain

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| Browser cannot resolve `<login>.42.fr` | Missing `/etc/hosts` entry | Add `<VM_IP> <login>.42.fr` on the browser machine |
| Resolves to `127.0.0.1` but Docker is in a VM | Entry added on the wrong host | Use the VM IP, or browse from inside the VM |
| Works inside VM, not from host | Firewall or wrong IP | Check VM network mode and firewall |
| `ping` fails but HTTPS works | ICMP blocked | Not a problem; test with `curl` |

```bash
getent hosts <login>.42.fr
curl -vk https://<login>.42.fr
```

---

## TLS / certificate

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `SSL_ERROR_RX_RECORD_TOO_LONG` | Talking HTTPS to an HTTP port | Use `https://`, check `listen 443 ssl` |
| `certificate verify failed` | Self-signed certificate | Expected; use `curl -k` for tests |
| Browser warning about name mismatch | CN/SAN does not match domain | Regenerate cert with correct SAN |
| `no certificate assigned` / `cannot load certificate` | Wrong path or missing file | Check `ssl_certificate` paths, build output |
| Handshake fails for all clients | Key/cert mismatch or bad protocol | `nginx -t`, check key/cert pair |
| TLS 1.1 still accepted | `ssl_protocols` still includes it | Set `TLSv1.2 TLSv1.3` only |
| Port 80 also open | `ports: "80:80"` | Remove it |

```bash
docker compose -f srcs/docker-compose.yml exec nginx nginx -t
docker compose -f srcs/docker-compose.yml exec nginx sh -c 'ls -l /etc/nginx/ssl'
openssl s_client -connect <login>.42.fr:443 -servername <login>.42.fr </dev/null 2>/dev/null | grep -E 'Protocol|Cipher'
```

---

## 502 / 504 / 404 / 403

| Symptom | Likely cause | Fix |
| :--- | :--- | :--- |
| `502 Bad Gateway` | php-fpm not running, wrong host/port | `docker compose ps`, `fastcgi_pass wordpress:9000`, check php-fpm logs |
| `502` only on PHP pages | `SCRIPT_FILENAME` wrong / pool not listening | Check FastCGI params and pool `listen = 9000` |
| `504 Gateway Timeout` | php-fpm slow, DB unreachable | Check DB health and WordPress logs |
| `404` on all but home | Missing `try_files` fallback | `try_files $uri $uri/ /index.php?$args;` |
| `403 Forbidden` | NGINX cannot read files / hidden-file rule | Fix `wp_data` permissions, review `location ~ /\.` |
| `File not found` (from php-fpm) | Bad `SCRIPT_FILENAME` / `root` | Use `root /var/www/html`, include the param |
| `413 Request Entity Too Large` | `client_max_body_size` too small | Increase it (e.g. 64m) |

```bash
docker compose -f srcs/docker-compose.yml exec nginx sh -c 'nc -zv wordpress 9000'
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'ss -lntp | grep 9000'
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'ls -l /var/www/html/index.php'
```

---

## WordPress

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| "Error establishing a database connection" | Wrong DB host/credentials, DB down | Check `mariadb:3306`, secrets, DB health |
| Redirect loop | `siteurl`/`home` wrong (http vs https) | Update options to `https://<login>.42.fr` |
| Redirect to `localhost` | Wrong `siteurl`/`home` | Update options |
| "WordPress is already installed" on restart | Install not guarded | Check `wp core is-installed` first |
| Duplicate users | User creation not guarded | Check existence before `wp user create` |
| Uploads fail | Volume permissions | `chown`/`chmod`, check `client_max_body_size` |
| Plugin install fails | Filesystem permissions or no internet | Check ownership, network |
| White screen / fatal error | Missing PHP extension or syntax | Check `php -m`, WordPress debug log |
| Container restarts in a loop | Entrypoint error (secret, DB timeout) | `docker compose logs wordpress` |
| `wp` command not found | wp-cli not installed in image | Install it, check PATH |

```bash
docker compose -f srcs/docker-compose.yml exec wordpress wp core is-installed --allow-root --path=/var/www/html && echo OK
docker compose -f srcs/docker-compose.yml exec wordpress wp db check --allow-root --path=/var/www/html
docker compose -f srcs/docker-compose.yml exec wordpress wp option get siteurl --allow-root --path=/var/www/html
docker compose -f srcs/docker-compose.yml exec wordpress php -m
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'tail -n 50 /var/www/html/wp-content/debug.log' 2>/dev/null
```

---

## MariaDB

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `Can't connect to MySQL server ... (111)` | Server not up / `bind-address` localhost | Wait, check logs, set `bind-address=0.0.0.0` |
| `Access denied for user` | Wrong secret/password, wrong host grant | Re-check secret, `ALTER USER`, grant `'%'` |
| Container restarts in a loop | Init script error / permissions | Logs; make SQL idempotent; `chown mysql` |
| `Permission denied` on `/var/lib/mysql` | Data dir owned by root | `chown -R mysql:mysql /var/lib/mysql` |
| Server starts, tables missing | Init never ran / wrong DB | Check entrypoint and `SHOW DATABASES` |
| Init runs every start and fails | Non-idempotent SQL | `IF NOT EXISTS`, marker file |
| `Too many connections` | Pool size vs `max_connections` | Tune both |
| Data gone after `down` | `down -v` used | Use `down` without `-v` |
| Data gone after rebuild | Volume path wrong | Inspect volume and `driver_opts` |
| Healthcheck never healthy | `start_period` too short / auth | Increase, use socket ping |

```bash
docker compose -f srcs/docker-compose.yml exec mariadb mariadb-admin ping
docker compose -f srcs/docker-compose.yml exec mariadb sh -c 'ls -la /var/lib/mysql | head'
docker compose -f srcs/docker-compose.yml exec mariadb sh -c 'id mysql'
```

If the server refuses to start, run it in the foreground to see the error:

```bash
docker compose -f srcs/docker-compose.yml run --rm mariadb mariadbd --user=mysql --console
```

(Adapt the binary and flags to your image.)

---

## Volumes and host directories

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| Host directory empty | `driver_opts` wrong / volume name mismatch | `docker volume inspect`, check `device` |
| `permission denied` writing data | Host dir owned by wrong UID | `chown` to container UID/GID |
| Data not persisted | Using container path only / `down -v` | Use named volume, avoid `-v` |
| Volume recreated empty | Host dir deleted | Recreate and reinstall; restore backup |
| NGINX cannot read files | Different UID/GID or `:ro` permission | `chmod 755/644`, check ownership |
| Volume not initialized from image | Named volume already existed | Remove volume (destructive) to reinitialize |

```bash
docker volume ls
docker volume inspect <project>_db_data
docker volume inspect <project>_wp_data
ls -lan /home/<login>/data/mariadb | head
ls -lan /home/<login>/data/wordpress | head
docker compose -f srcs/docker-compose.yml exec wordpress id www-data
docker compose -f srcs/docker-compose.yml exec mariadb id mysql
```

On Fedora with SELinux, host-backed volumes may need a relabel or a different context. If
you see permission errors that disappear with `setenforce 0`, investigate SELinux labeling
properly (`:z`/`:Z` on bind mounts, or `chcon`) rather than disabling SELinux permanently.

---

## Compose / build

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `env file not found` | Wrong `.env` path | Place `.env` next to the Compose file or pass `--env-file` |
| `secret file not found` | Wrong relative path | Remember paths are relative to the Compose file |
| `port is already allocated` | Another service uses 443 | `ss -lntp | grep 443`, stop it |
| Build uses stale code | Cache | `docker compose build --no-cache` |
| `exec format error` on ARM | Image built for the wrong architecture | Use a multi-arch base; build on the target arch |
| Compose warns about `version` | Deprecated key | Remove `version:` |
| YAML parse error | Tabs/indentation | Use spaces, validate with `docker compose config` |
| Makefile "missing separator" | Spaces instead of tabs | Use tabs in recipes |

```bash
docker compose -f srcs/docker-compose.yml config
docker compose -f srcs/docker-compose.yml build --no-cache
docker compose -f srcs/docker-compose.yml up -d --force-recreate
```

---

## `exec format error` / architecture issues

This is common when moving between AMD64 and ARM64 hosts.

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `exec format error` | Image built for another architecture | Rebuild on the target host; use a multi-arch base |
| `standard_init_linux.go: ... exec format error` | Binary copied from another arch | Install packages from the target arch's repos |
| Slow emulation | Running AMD64 image on ARM via QEMU | Use native ARM64 base/box |

Check:

```bash
uname -m                 # host architecture
docker version --format '{{.Server.Arch}}'
docker image inspect <image> --format '{{.Architecture}}'
```

For the VM and base images, use a multi-arch distribution (Alpine/Debian have ARM64
builds) and avoid copying precompiled binaries from another machine. See the Vagrantfile
section in the repository root for multi-architecture box selection.

---

## Container exits immediately

```bash
docker compose -f srcs/docker-compose.yml ps -a
docker compose -f srcs/docker-compose.yml logs --tail=200 <service>
docker compose -f srcs/docker-compose.yml run --rm --entrypoint sh <service>
```

Common causes:

- Entrypoint script not executable (`chmod +x`, `COPY --chmod=755`).
- Missing secret file → `cat: /run/secrets/...: No such file`.
- Wrong shebang (`#!/bin/sh` when the script uses bash features).
- Foreground command missing → container starts and exits (no daemon).
- Init script exits non-zero on first boot.

Run the entrypoint interactively to see the failing line:

```bash
docker compose -f srcs/docker-compose.yml run --rm --entrypoint sh <service>
# then run: sh -x /path/to/entrypoint.sh
```

---

## WordPress install takes forever / fails

- Check MariaDB is healthy first.
- Check the entrypoint's DB wait loop has a timeout and exits with a clear error.
- Check DNS: `getent hosts mariadb` inside the WordPress container.
- Check the DB user's host grant (`'wp_app'@'%'`).
- Check the volume has write permissions.
- Check the domain URL is reachable from the browser, not just inside the VM.

```bash
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'getent hosts mariadb'
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'nc -zv mariadb 3306'
```

---

## Clean reset procedure

Use when the state is too broken to reason about. **This deletes data.**

```bash
# 1. Stop and remove containers, network, and volumes
docker compose -f srcs/docker-compose.yml down -v

# 2. Recreate host data directories (driver_opts)
sudo mkdir -p /home/<login>/data/mariadb /home/<login>/data/wordpress
sudo chown -R <your_uid>:<your_gid> /home/<login>/data

# 3. Rebuild from scratch
docker compose -f srcs/docker-compose.yml build --no-cache
docker compose -f srcs/docker-compose.yml up -d
```

If you want to keep the data, **do not use `-v`**. Back up first:

```bash
docker compose -f srcs/docker-compose.yml exec -T mariadb mariadb-dump ... > backup.sql
```

---

## Debugging strategy (say this during the defense)

1. Reproduce with the smallest command.
2. Read the container logs before changing anything.
3. Check the layer below: DNS → port → process → config → permissions.
4. Verify from inside the container, then from another container, then from the host.
5. Change one thing, retest, and record what fixed it.

This methodical approach is what evaluators want to see; guessing and restarting randomly
looks like you do not understand the stack.
