# 07 — WordPress + php-fpm

This container runs the application. It contains **php-fpm and WordPress only** — no
NGINX and no MariaDB. NGINX forwards PHP requests to it over the Docker network.

---

## Responsibilities

| Responsibility | In this container? | Notes |
| :--- | :---: | :--- |
| Run PHP via php-fpm | Yes | Listen on `9000` |
| Hold WordPress code | Yes | In `wp_data` volume |
| Write uploads/plugins/themes | Yes | Needs write access to `wp_data` |
| Connect to MariaDB | Yes | `mariadb:3306` |
| Terminate TLS | No | NGINX |
| Serve static files directly | No | NGINX can read `wp_data`, but php-fpm can also serve; NGINX is preferred |
| Store the database | No | MariaDB |

---

## Dockerfile contract

| Item | Requirement |
| :--- | :--- |
| Base | Penultimate stable Alpine or Debian, pinned |
| PHP | PHP-FPM matching the base distro (e.g. `php83-fpm` on Alpine, `php-fpm` on Debian) |
| Extensions | `mysqli` (or `pdo_mysql`), `curl`, `mbstring`, `xml`, `zip`, `gd` or `imagick`, `opcache` |
| Tools | `wp-cli` (download the phar from the official release) |
| Config | `php-fpm.conf` listening on `9000`; `php.ini` with sane limits |
| Code | WordPress core downloaded at build or first boot |
| Port | `EXPOSE 9000` |
| Process | `CMD ["php-fpm", "-F"]` (binary name depends on distro/version) |
| Entrypoint | Ends with `exec "$@"` |

### Why these extensions?

WordPress core needs `mysqli`; the editor and media handling benefit from `gd`/`imagick`
and `zip`; `curl` is used for HTTP requests; `mbstring` and `xml` are needed by many
plugins and by the importer; `opcache` improves PHP performance. Install only what you
need, but a missing extension produces confusing admin errors.

### Why no NGINX here?

The subject explicitly forbids it. More importantly, php-fpm is an application server,
not a web server: it speaks the FastCGI protocol, not HTTP. NGINX translates HTTP to
FastCGI. Mixing both would duplicate responsibilities and violate the architecture.

---

## php-fpm configuration

Key settings:

| Setting | Value / guidance |
| :--- | :--- |
| `listen` | `9000` (TCP, so NGINX in another container can reach it) |
| `listen.allowed_clients` | Leave default or allow the Docker subnet; do not expose publicly |
| `user` / `group` | `www-data` (Alpine and Debian both commonly use it) |
| `pm` | `dynamic` or `ondemand`; `dynamic` is fine |
| `pm.max_children` | Small, e.g. 5–10 for a 1–2 GB VM |
| `pm.start_servers` | 2 |
| `pm.min_spare_servers` | 1 |
| `pm.max_spare_servers` | 3 |
| `clear_env` | `no` if you rely on container env vars; otherwise pass values via `env[...]` |
| `catch_workers_output` | `yes` for easier debugging |
| `access.log` / `error.log` | To stdout/stderr or files; keep logs visible |

**Important:** if `clear_env = yes` (the default in some packages), php-fpm clears the
environment, so variables you set in Compose may not be visible to PHP. Either set
`clear_env = no` or declare the variables with `env[NAME] = $NAME` in the pool config.
Choose one and document it.

---

## WordPress installation strategy

There are two common approaches. Both are valid; pick one and make it idempotent.

### Option A — install at image build

- Download WordPress core during `docker build` into `/var/www/html`.
- At runtime, the named volume is initialized from the image content on first mount.
- Entrypoint only creates `wp-config.php` and runs `wp core install` if needed.

Pros: faster first boot, reproducible core version.
Cons: the volume is populated from the image only if it is empty; updates live in the
volume, not the image, so a rebuild does not update an existing site.

### Option B — install at first boot

- Image contains only php-fpm and wp-cli.
- Entrypoint downloads WordPress into the empty volume, creates config, installs.

Pros: the volume is the single source of truth; easy to reset.
Cons: requires network access at first boot; slower; must handle failures/retries.

For Inception, Option A (core in the image) plus a runtime install is usually the most
robust. The important part is the **idempotent guard**.

### Idempotent install flow

```text
entrypoint:
  1. read secrets
  2. wait for MariaDB to accept connections (bounded retries)
  3. if /var/www/html/wp-config.php does not exist:
        create it with DB host/user/name/password/salts
  4. if `wp core is-installed` fails:
        wp core install --url=https://<domain> --title=... \
          --admin_user=... --admin_password=... --admin_email=...
        create second user
  5. ensure ownership/permissions
  6. exec php-fpm
```

Why the guard matters: on every restart, the volume already contains an installed site.
Running `wp core install` again fails ("WordPress is already installed") or can overwrite
settings. Check first.

---

## Database settings

WordPress needs:

| Constant / CLI flag | Value |
| :--- | :--- |
| `DB_HOST` | `mariadb:3306` |
| `DB_NAME` | `${MYSQL_DATABASE}` |
| `DB_USER` | `${MYSQL_USER}` |
| `DB_PASSWORD` | contents of `secrets/db_password.txt` |
| `table_prefix` | `wp_` (default) |

`localhost` is wrong: PHP runs in a different container, so `localhost` would point to
the WordPress container itself. Always use the Compose service name.

---

## Users and the "administrator" rule

The subject says: *"In your WordPress database, there must be two users, one of them
being the administrator. The administrator's username can't contain admin/Admin or
administrator/Administrator."*

To satisfy every interpretation, create:

1. **Two MariaDB users**:
   - `root` (local only, administrative);
   - the application user `${MYSQL_USER}` (only the privileges WordPress needs).
2. **Two WordPress users**:
   - the administrator, with a login such as `site_owner`, `agalvan-`, or `editor42`;
   - a second user with a lower role (`author`, `editor`, `subscriber`).

### Forbidden admin usernames

Case-insensitive substring check. Do **not** use:

- `admin`, `Admin`, `ADMIN`
- `administrator`, `Administrator`
- `admin-123`, `myadmin`, `superadmin`
- any string containing `admin` or `administrator`

Good examples: `site_owner`, `agalvan-`, `webmaster42`, `editor_in_chief`.

### Creating the users

Use wp-cli in the entrypoint after `wp core install`:

```text
wp user create <second_user> <email> --role=<role> --user_pass=<secret>
```

The administrator is created by `wp core install` with `--admin_user`,
`--admin_password`, `--admin_email`. Read the password from
`/run/secrets/wp_admin_password.txt`.

Verify:

```bash
docker compose exec wordpress wp user list --allow-root --path=/var/www/html
docker compose exec wordpress wp user get <admin> --field=roles --allow-root --path=/var/www/html
```

Expected: two users, one with role `administrator`.

---

## URLs

Set both `siteurl` and `home` to the public HTTPS URL:

```text
https://<login>.42.fr
```

If WordPress thinks it is on `http://localhost`, the browser will redirect to a URL that
does not work. Fix with:

```bash
docker compose exec wordpress wp option update siteurl 'https://<login>.42.fr' --allow-root --path=/var/www/html
docker compose exec wordpress wp option update home 'https://<login>.42.fr' --allow-root --path=/var/www/html
```

Also set `WP_HOME`/`WP_SITEURL` constants in `wp-config.php` if you prefer, but the
database options are the canonical values. Pick one approach and be consistent.

---

## Permissions and the shared volume

`wp_data` is mounted in two containers:

- `wordpress`: read-write, because WordPress writes uploads, plugins, themes, and
  `wp-config.php`;
- `nginx`: read-only, because it only serves static files.

### Ownership

The php-fpm worker user (`www-data`) must own or be able to write the files. The NGINX
worker user must be able to read them.

Typical approach:

```bash
# Inside the WordPress container, after populating the volume:
chown -R www-data:www-data /var/www/html
find /var/www/html -type d -exec chmod 755 {} \;
find /var/www/html -type f -exec chmod 644 {} \;
```

Caveats:

- If NGINX runs as a different UID/GID, read access is usually fine with `755/644`, but
  verify.
- Do not use `777`. It is a red flag in a defense.
- If you use a host-backed volume (`driver_opts`), the host directory ownership must
  match the container UID/GID. Check with `id www-data` inside the container and
  `chown` the host directory accordingly.

### `wp-config.php`

If it is generated at runtime, it lives in the volume and persists. It contains the DB
password — it is inside the volume, not in Git, but it is readable by the container. Set
`chmod 640` and owner `www-data` if possible. Do not serve it as plain text (NGINX should
always pass `.php` to php-fpm; a `location = /wp-config.php { deny all; }` is optional).

---

## Healthcheck

Options:

1. `wp core is-installed --allow-root --path=/var/www/html` — proves WordPress + DB are
   ready, but invokes PHP and may be slow.
2. A small PHP-FPM ping endpoint (`ping.path` in the pool config) — proves php-fpm is
   alive, not that WordPress/DB are ready.
3. A PHP file that checks the DB connection — more code.

For `depends_on: condition: service_healthy`, option 1 is the most meaningful. Configure
a reasonable interval and `start_period` because the first install can take a while.

---

## Verification

```bash
docker compose ps
docker compose logs -f wordpress

docker compose exec wordpress php -v
docker compose exec wordpress php -m | grep -Ei 'mysqli|curl|mbstring|xml|zip|gd|opcache'
docker compose exec wordpress wp core is-installed --allow-root --path=/var/www/html && echo INSTALLED
docker compose exec wordpress wp user list --allow-root --path=/var/www/html
docker compose exec wordpress wp option get siteurl --allow-root --path=/var/www/html
docker compose exec wordpress wp db check --allow-root --path=/var/www/html
docker compose exec wordpress sh -c 'ls -la /var/www/html | head'
docker compose exec wordpress sh -c 'test -r /run/secrets/db_password && echo SECRET_OK'
```

From NGINX (after Phase 4):

```bash
docker compose exec nginx sh -c 'nc -zv wordpress 9000'
```

From the host, once NGINX is up:

```bash
curl -k https://<login>.42.fr/wp-login.php | head
```

---

## Common errors and fixes

| Symptom | Likely cause | Fix |
| :--- | :--- | :--- |
| `Error establishing a database connection` | Wrong host/credentials, DB not ready | Check `mariadb:3306`, secrets, health |
| Container restarts in a loop | Entrypoint fails (missing secret, DB wait timeout) | `docker compose logs wordpress` |
| `wp core install` says already installed | Missing idempotency guard | Check `wp core is-installed` first |
| Admin redirects to `localhost` | Wrong `siteurl`/`home` | Update options to the HTTPS domain |
| Uploads fail / plugin install fails | Volume permissions | Fix ownership, check `client_max_body_size` |
| `502` from NGINX | php-fpm not listening on `9000` | Check pool config, `php-fpm -F`, `ss -lntp` |
| `File not found` | Missing `SCRIPT_FILENAME` in NGINX | Fix FastCGI params |
| PHP extensions missing | Incomplete package list | Install and rebuild |
| `clear_env` hides env vars | php-fpm cleared environment | Set `clear_env = no` or `env[...]` |
| Two admins / duplicate users on restart | User creation not guarded | Check existence before creating |

---

## Defense questions

**Q: Why does WordPress run with php-fpm instead of Apache?**
A: php-fpm is a dedicated FastCGI process manager, lighter than Apache, and pairs with
NGINX for TLS and static files. It also matches the subject's requirement to separate the
web server from the application server.

**Q: Where is the WordPress code stored?**
A: In the `wp_data` named volume, mounted at `/var/www/html` in the WordPress container
and read-only in NGINX. It persists across container removal and rebuilds.

**Q: How is the admin password protected?**
A: It is stored in `secrets/wp_admin_password.txt`, mounted at
`/run/secrets/wp_admin_password` and read by the entrypoint. It is never in the image,
Compose environment, or Git.

**Q: Why not store uploads in the image?**
A: Images are immutable and replaced on rebuild. User content must persist in a volume;
otherwise every deploy would lose media and plugins.

**Q: How do you know the install is complete?**
A: The healthcheck runs `wp core is-installed`; only then does NGINX's `depends_on`
consider WordPress ready. The logs also show the install steps.
