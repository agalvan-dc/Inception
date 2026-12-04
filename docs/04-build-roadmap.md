# 04 — Build Roadmap (Do It in This Order)

This is the practical sequence. Each phase has a **goal**, **what to write**, and
**acceptance tests**. Do not start the next phase until the current acceptance tests pass.
Debugging one layer at a time is the difference between a weekend and two weeks.

Estimated total: **3–5 focused days** for the mandatory part, plus **1–2 days** for a
comfortable bonus.

---

## Phase 0 — VM, Docker, domain, repository hygiene

### Goal

A Linux VM where your user can run Docker without `sudo`, and a domain that resolves to
the VM.

### Do this

1. Create the VM. The repository `Vagrantfile` does this for Fedora/Ubuntu on AMD64
   and ARM64 and installs Docker; see [14-vagrant.md](14-vagrant.md). Any VM provider is
   acceptable as long as the project runs inside a VM.
2. If you are not using the provided `Vagrantfile`, install Docker Engine + the Compose
   plugin manually.
3. Add your user to the `docker` group and re-login.
4. Find the VM IP.
5. Add the domain to the **host machine's** `/etc/hosts` (the machine running the
   browser), and also to the VM's `/etc/hosts` if you test inside the VM:

   ```text
   <VM_IP>   <login>.42.fr
   ```

   If you browse from inside the VM, `127.0.0.1 <login>.42.fr` works there.
6. Create the skeleton directories from [02-project-structure.md](02-project-structure.md).
7. Fill `.gitignore` before creating any secret.

### Acceptance tests

```bash
docker --version
docker compose version
docker run --rm hello-world
getent hosts <login>.42.fr          # must show <VM_IP>
ping -c 1 <login>.42.fr             # only if ICMP is allowed
```

- [ ] Docker works without `sudo`.
- [ ] `docker compose` (not `docker-compose`) works.
- [ ] Domain resolves from the browser machine.
- [ ] `.gitignore` already ignores `srcs/.env`, `secrets/*.txt`, keys, data.

### Common pitfalls

- Forgetting to re-login after `usermod -aG docker`.
- Using `127.0.0.1` in `/etc/hosts` on the physical host while Docker runs in a VM — the
  browser will hit the physical host, not the VM.
- Firewall blocking `443`.

---

## Phase 1 — Compose skeleton, network, volumes, secrets, `.env`

### Goal

A valid Compose model with three service definitions (even if the Dockerfiles are not
finished), one network, two volumes, and secrets wired. Nothing runs yet.

### Do this

1. Write `srcs/.env` and `srcs/.env.example` with non-secret values only.
2. Generate secret files under `secrets/` (see
   [05-secrets-and-env.md](05-secrets-and-env.md)).
3. Create the host directories `/home/<login>/data/mariadb` and
   `/home/<login>/data/wordpress`.
4. Write `srcs/docker-compose.yml` with:
   - top-level `services`, `networks`, `volumes`, `secrets`;
   - three services with `build:`, `image:`, `restart:`, `networks:`;
   - `nginx` with `ports: ["443:443"]`;
   - two named volumes with `driver_opts` pointing to the host directories;
   - secrets referenced by `mariadb` and `wordpress`;
   - no `links:`, no `network_mode: host`.
5. Do **not** put passwords in the Compose file.

### Acceptance tests

```bash
cd srcs
docker compose config            # must render without errors
docker compose config | grep -E 'latest|network_mode|links'   # must print nothing
docker compose config | grep -A5 'volumes:'                   # check driver_opts
```

- [ ] `docker compose config` exits 0.
- [ ] No `latest` anywhere.
- [ ] No `network_mode: host`, no `links`.
- [ ] Only `nginx` has `ports`.
- [ ] Both volumes use `driver_opts` with the correct host paths.
- [ ] Secrets point to existing files.

### Common pitfalls

- Relative `secrets:` paths are resolved from the Compose file's directory. If the file
  is in `srcs/`, the path is `../secrets/db_password.txt`.
- A missing secret file makes `docker compose config` fail.
- Creating host directories after the first start leaves them owned by root.

---

## Phase 2 — MariaDB

### Goal

A MariaDB container that initializes an empty data directory, creates the database and
users, stays healthy, and survives a restart with data intact.

### Do this

1. Write `srcs/requirements/mariadb/Dockerfile` from Alpine or Debian:
   - install MariaDB server + client;
   - create the data directory owned by `mysql`;
   - copy `my.cnf` and the entrypoint;
   - `EXPOSE 3306`;
   - entrypoint + foreground server command.
2. Write `my.cnf` with `bind-address=0.0.0.0` and `skip-networking=0`.
3. Write an entrypoint that:
   - reads the root and app passwords from `/run/secrets/`;
   - initializes the data directory only if it is empty;
   - creates the database and the app user idempotently (`IF NOT EXISTS`);
   - applies the password from the secret;
   - `exec`s the server in the foreground.
4. Add a healthcheck (`mariadb-admin ping`).
5. Start only MariaDB:

   ```bash
   docker compose up -d --build mariadb
   docker compose ps
   docker compose logs -f mariadb
   ```

### Acceptance tests

```bash
docker compose ps                       # mariadb is Up (healthy)
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e 'SHOW DATABASES;'
docker compose exec mariadb mariadb -u <app_user> -p"$(cat ../secrets/db_password.txt)" -e 'SELECT 1;'
docker compose exec mariadb ls -la /var/lib/mysql | head
docker compose restart mariadb
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e 'SHOW DATABASES;'
```

- [ ] Container is healthy.
- [ ] Database exists.
- [ ] App user can connect from inside the MariaDB container.
- [ ] Data directory is populated.
- [ ] Restart works without re-initialization errors.
- [ ] Host path `/home/<login>/data/mariadb` contains the data.

### Common pitfalls

- `bind-address=127.0.0.1` → WordPress cannot connect. Use `0.0.0.0`.
- Data directory owned by root → server refuses to start.
- Init SQL runs on every start and fails on existing users → use `IF NOT EXISTS` + a
  first-boot marker, or make every statement idempotent.
- Hardcoding the password in `init.sql` → forbidden and a git leak.
- Using `MYSQL_*` variables from the official image — you are not using that image; your
  entrypoint must implement the behavior.

---

## Phase 3 — WordPress + php-fpm

### Goal

A container with php-fpm and WordPress that installs itself into `wp_data`, creates two
users, and is reachable from another container on port `9000`.

### Do this

1. Write `srcs/requirements/wordpress/Dockerfile`:
   - Alpine/Debian base;
   - PHP + php-fpm + extensions WordPress needs (`mysqli`, `curl`, `mbstring`, `xml`,
     `gd`/`imagick` if available, `zip`, `opcache`);
   - wp-cli;
   - `wp-config.php` handling (template or `wp config create` at runtime);
   - copy `php-fpm.conf` (listen on `9000`) and `php.ini`;
   - `EXPOSE 9000`;
   - entrypoint + `php-fpm -F`.
2. Write an entrypoint that:
   - reads DB password and WP passwords/salts from secrets;
   - waits for MariaDB to accept connections (bounded retry, then exit non-zero);
   - populates `/var/www/html` if empty (download core or copy from image);
   - creates `wp-config.php` with the correct DB host/user/name and salts;
   - runs `wp core install` only if not already installed;
   - creates the **second** WordPress user and sets roles;
   - fixes ownership/permissions;
   - `exec`s php-fpm.
3. Add `depends_on: mariadb: condition: service_healthy`.
4. Add a healthcheck (for example `wp core is-installed`).
5. Start MariaDB + WordPress:

   ```bash
   docker compose up -d --build wordpress
   docker compose logs -f wordpress
   ```

### Acceptance tests

```bash
docker compose ps
docker compose exec wordpress php -v
docker compose exec wordpress wp core is-installed --allow-root --path=/var/www/html && echo OK
docker compose exec wordpress wp user list --allow-root --path=/var/www/html
docker compose exec wordpress wp option get siteurl --allow-root --path=/var/www/html
docker compose exec wordpress sh -c 'ls -la /var/www/html | head'
docker compose exec nginx sh -c 'nc -zv wordpress 9000'   # after nginx exists
```

- [ ] Container is healthy.
- [ ] `wp core is-installed` succeeds.
- [ ] Two WordPress users exist; one is an administrator.
- [ ] Admin login does **not** contain `admin`/`administrator`.
- [ ] `siteurl`/`home` are `https://<login>.42.fr`.
- [ ] Files exist in `/home/<login>/data/wordpress`.
- [ ] Restarting does not reinstall or duplicate users.

### Common pitfalls

- Running `wp core install` on every start → it fails or resets data. Guard it.
- Wrong URL (`http://` or `localhost`) → redirects break. Set it to the public HTTPS URL.
- Volume has root-owned files → php-fpm cannot write uploads/plugins. Fix ownership.
- Missing PHP extension → WordPress shows a fatal error or cannot connect to MariaDB.
- `php-fpm` listening on a Unix socket instead of `9000` → NGINX cannot reach it.
- `clear_env = yes` in php-fpm hides variables you expected to pass. Decide and document.

---

## Phase 4 — NGINX + TLS

### Goal

NGINX is the only entry point on `443`, uses TLS 1.2/1.3, serves static files, and
forwards PHP to `wordpress:9000`.

### Do this

1. Write `srcs/requirements/nginx/Dockerfile`:
   - Alpine/Debian base;
   - install NGINX and OpenSSL;
   - copy configs and entrypoint;
   - generate a self-signed certificate for `<login>.42.fr` (build time or entrypoint);
   - `EXPOSE 443`;
   - `CMD ["nginx", "-g", "daemon off;"]`.
2. Write `default.conf`:
   - `listen 443 ssl;`
   - `server_name <login>.42.fr;`
   - `ssl_protocols TLSv1.2 TLSv1.3;`
   - certificate/key paths;
   - `root /var/www/html;`
   - static file handling and `try_files`;
   - PHP location with `fastcgi_pass wordpress:9000;`, `include fastcgi_params;`,
     `fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;`;
   - `client_max_body_size`.
3. Add `depends_on: wordpress: condition: service_healthy`.
4. Mount `wp_data` read-only in NGINX (or read-write if you prefer; read-only is safer).
5. Install `curl` in the image for the healthcheck, or use `wget`.

### Acceptance tests

```bash
docker compose up -d --build
docker compose ps
curl -k -I https://<login>.42.fr
curl -k https://<login>.42.fr | head
openssl s_client -connect <login>.42.fr:443 -servername <login>.42.fr </dev/null 2>/dev/null | grep -E 'Protocol|Cipher'
nmap -p 443 <VM_IP>
nmap -p 80 <VM_IP>          # must be closed/filtered
```

- [ ] `https://<login>.42.fr` loads WordPress.
- [ ] TLS handshake succeeds with a self-signed cert.
- [ ] Protocol is TLSv1.2 or TLSv1.3.
- [ ] Port `80` is closed.
- [ ] No other service ports are published.
- [ ] `curl -k https://<login>.42.fr/wp-admin/` reaches the login page.
- [ ] `docker compose exec nginx nginx -t` passes.

### Common pitfalls

- Certificate CN/SAN does not match the domain → browser warnings beyond the expected
  self-signed warning; generate SAN correctly.
- `fastcgi_pass` uses `127.0.0.1:9000` → wrong, PHP is in another container. Use
  `wordpress:9000`.
- Missing `SCRIPT_FILENAME` → "File not found" from php-fpm.
- `try_files` missing → permalinks return 404.
- Publishing port 80 "just in case" → violates the only-443 rule.
- NGINX cannot read `wp_data` → 403; check permissions.

---

## Phase 5 — Makefile, restart, persistence

### Goal

One command builds and starts everything; data survives teardown; crashes self-heal.

### Do this

1. Write the root `Makefile`. Recommended targets:

   | Target | Behavior |
   | :--- | :--- |
   | `all` | Build + start detached |
   | `up` | Start without rebuilding |
   | `build` | Build images |
   | `down` | Stop and remove containers + network, keep volumes |
   | `re` | `down` then `all` |
   | `clean` | `down` + remove unused images (optional) |
   | `fclean` | `clean` + remove volumes + host data (destructive, confirm) |
   | `logs` | Follow logs |
   | `ps` | Show status |

2. Use a single `COMPOSE` variable pointing at the Compose file so every target is
   consistent.
3. Add `restart: always` (or `unless-stopped`) to every service.
4. Run the full persistence and restart tests.

### Acceptance tests

```bash
make
docker compose -f srcs/docker-compose.yml ps
# create a post in WordPress, then:
make down
make
# the post must still exist
docker volume ls | grep -E 'db_data|wp_data'
docker volume inspect <project>_db_data
docker compose -f srcs/docker-compose.yml exec nginx sh -c 'kill -9 1'
sleep 3
docker compose -f srcs/docker-compose.yml ps
```

- [ ] `make` from a clean state works.
- [ ] Content survives `make down` + `make`.
- [ ] Volumes still exist after `down`.
- [ ] A killed container restarts automatically.
- [ ] `make fclean` is clearly documented as destructive.

### Common pitfalls

- `docker compose down -v` inside `make down` → destroys the database. Don't.
- Forgetting `--build` in `all` → stale images after Dockerfile changes.
- Makefile recipes using spaces instead of tabs.
- Different Compose file paths between targets.

---

## Phase 6 — Hardening and required documentation

### Goal

The project is safe to submit and can be rebuilt by a stranger.

### Do this

1. Remove every secret from the repo and from image layers.
2. Scan for forbidden patterns and credentials.
3. Write `README.md`, `USER_DOC.md`, `DEV_DOC.md` (use
   [13-final-deliverables.md](13-final-deliverables.md)).
4. Write the four required comparisons in the README.
5. Test from a clean clone in a fresh directory.
6. Run the full checklist in [11-testing-and-defense.md](11-testing-and-defense.md).

### Acceptance tests

```bash
git status --short
git ls-files | grep -E '(\.env$|secrets/|\.key$|\.pem$)' && echo "LEAK"
grep -RIn --exclude-dir=.git --exclude-dir=docs --exclude='*.example' -E 'PASSWORD=.+|password=.+' . | head
grep -RIn --exclude-dir=.git --exclude-dir=docs -E 'tail -f|sleep infinity|while true|network_mode: host|links:' . | head
docker compose -f srcs/docker-compose.yml config | grep -E 'latest|network_mode|links'
```

- [ ] No output from the leak scans.
- [ ] No forbidden patterns.
- [ ] Docs are complete and in English.
- [ ] A peer can follow `DEV_DOC.md`.

---

## Phase 7 — Bonuses (only after all of the above)

Pick in this order:

1. **Redis object cache** — high value, low risk.
2. **Adminer** — low effort, useful demo.
3. **Service of your choice: TypeScript status dashboard** — best learning and a strong
   defense story.
4. **TypeScript static showcase site** — if you still have time.

See [09-bonus-services.md](09-bonus-services.md) for the decision matrix and
[10-typescript-web.md](10-typescript-web.md) for the TypeScript structure.

### Acceptance tests (generic)

- [ ] Each bonus service has its own Dockerfile and image.
- [ ] Each bonus is isolated in its own container.
- [ ] Bonus HTTP services are internal-only or proxied through NGINX on 443.
- [ ] Mandatory tests still pass after adding bonuses.
- [ ] You can justify the service of choice in under 60 seconds.
- [ ] Bonus data (if any) uses a named volume.

---

## Suggested day-by-day plan

| Day | Focus | Outcome |
| :---: | :--- | :--- |
| 1 | Phase 0 + 1 | VM ready, Compose model valid |
| 2 | Phase 2 | MariaDB healthy and persistent |
| 3 | Phase 3 | WordPress installs and has 2 users |
| 4 | Phase 4 + 5 | HTTPS works, Makefile, restart/persistence |
| 5 | Phase 6 | Secrets cleaned, docs written, full test pass |
| 6–7 | Phase 7 | Redis + Adminer + TypeScript dashboard |

If a day's acceptance tests fail, **stop and fix** rather than moving on. The mandatory
part must be perfect before bonuses are even looked at.
