# 08 — MariaDB

MariaDB stores WordPress data: posts, pages, users, options, plugin data. It runs in its
own container with **no NGINX and no PHP**, and it is reachable only from the Docker
network.

---

## Responsibilities

| Responsibility | In this container? | Notes |
| :--- | :---: | :--- |
| Run the MariaDB server | Yes | Foreground process, PID 1 |
| Persist data | Yes | `db_data` → `/var/lib/mysql` |
| Create database and users | Yes | First boot / idempotent init |
| Accept connections from WordPress | Yes | `0.0.0.0:3306` inside the network |
| Serve HTTP / TLS | No | NGINX |
| Run WordPress | No | WordPress container |

---

## Dockerfile contract

| Item | Requirement |
| :--- | :--- |
| Base | Penultimate stable Alpine or Debian, pinned |
| Packages | MariaDB server + client (`mariadb`, `mariadb-client` on Alpine; `mariadb-server`, `mariadb-client` on Debian) |
| Data dir | `/var/lib/mysql`, owned by `mysql` |
| Config | `my.cnf` with `bind-address=0.0.0.0`, `skip-networking=0`, charset |
| Entrypoint | Initialize only if needed, apply SQL, `exec` server |
| Port | `EXPOSE 3306` |
| Process | `mariadbd --user=mysql` (verify the binary name for your distro) |
| Healthcheck | `mariadb-admin ping` |

### Alpine vs Debian package names

Package names and binary names vary by distribution and version. Verify inside the image:

```bash
docker run --rm -it <base-image> sh
# Alpine:
apk search mariadb | head
# Debian:
apt-cache search mariadb | head
```

Common names:

| Thing | Alpine | Debian |
| :--- | :--- | :--- |
| Server package | `mariadb` | `mariadb-server` |
| Client package | `mariadb-client` | `mariadb-client` |
| Server binary | `mariadbd` | `mariadbd` (older: `mysqld`) |
| Client binary | `mariadb` | `mariadb` (older: `mysql`) |
| Admin tool | `mariadb-admin` | `mariadb-admin` |

Do not blindly copy commands from tutorials that assume the official `mariadb` image;
you are building your own image.

---

## Configuration (`my.cnf`)

Minimum relevant settings:

| Setting | Value | Why |
| :--- | :--- | :--- |
| `bind-address` | `0.0.0.0` | Accept connections from the WordPress container |
| `skip-networking` | `0` | Ensure TCP is enabled |
| `port` | `3306` | Default |
| `socket` | distribution default | Local admin access |
| `character-set-server` | `utf8mb4` | Full Unicode, including emoji |
| `collation-server` | `utf8mb4_unicode_ci` | Consistent sorting |
| `innodb_buffer_pool_size` | modest (e.g. 128M) | Fit the VM RAM |
| `max_connections` | modest (e.g. 50) | Enough for one WordPress site |

Security note: `bind-address=0.0.0.0` is safe **only because the container publishes no
host port**. Do not add `ports: "3306:3306"`.

---

## First-boot initialization

The data directory is a volume. On the first start it is empty; on later starts it
contains a working database. Your entrypoint must distinguish the two cases and must be
safe to run repeatedly.

### Recommended flow

```text
entrypoint:
  1. read root and app passwords from /run/secrets/
  2. if /var/lib/mysql/mysql (system tables) does not exist:
        initialize the data directory (mariadb-install-db / mysql_install_db)
  3. start the server temporarily (or use an init file) and wait for the socket
  4. apply idempotent SQL:
        CREATE DATABASE IF NOT EXISTS ...
        CREATE USER IF NOT EXISTS ...@'%' IDENTIFIED BY ...
        ALTER USER ... IDENTIFIED BY ...       -- keep password in sync with secret
        GRANT ... ON db.* TO ...@'%'
  5. shut down the temporary server (if you started one)
  6. exec the real server in the foreground
```

### Idempotent SQL

Use `IF NOT EXISTS` so restarts do not fail:

```sql
CREATE DATABASE IF NOT EXISTS wordpress
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS 'wp_app'@'%' IDENTIFIED BY '<password>';
ALTER USER 'wp_app'@'%' IDENTIFIED BY '<password>';
GRANT ALL PRIVILEGES ON wordpress.* TO 'wp_app'@'%';
FLUSH PRIVILEGES;
```

The password must come from the secret at runtime, not be hardcoded in `init.sql`.
Options:

- Render the SQL at runtime with `sed`/`envsubst` from a template, then apply it.
- Pass it to the client via a defaults file or an environment variable, and use
  `CREATE USER ... IDENTIFIED BY` with the value interpolated by a script.
- Use `mariadb --execute` with the password in a here-document (avoid `-p` on the command
  line, which exposes it in `ps`).

### First-boot marker

If you start a temporary server to apply the SQL, create a marker file after success
(e.g. `/var/lib/mysql/.initialized`) so later restarts skip the temporary-server dance.
The marker lives in the volume and survives restarts. If the SQL is fully idempotent, a
marker is optional but makes startup faster and clearer.

### `--init-file` alternative

Some MariaDB versions support `--init-file=/path/to/file.sql`, executed at every server
start. If you use it, every statement must be idempotent, and the file may contain the
password after runtime rendering. Verify support in your version before relying on it.

---

## Users and privileges

The subject says the database must contain **two users**, one of them an administrator.
Interpretation-safe setup:

| User | Host | Purpose | Privileges |
| :--- | :--- | :--- | :--- |
| `root` | `localhost` (and optionally `127.0.0.1`) | Administration | All, but not reachable from other containers |
| `${MYSQL_USER}` (e.g. `wp_app`) | `%` | WordPress application | All on `${MYSQL_DATABASE}` only |

Additionally, create **two WordPress users** inside WordPress (see
[07-wordpress-php-fpm.md](07-wordpress-php-fpm.md)); this covers the interpretation where
"users" means WordPress accounts.

### Administrator username rule

If the evaluator asks about the MariaDB administrator: `root` does not contain `admin` or
`administrator`, so it is fine. If they mean the WordPress administrator, use a login such
as `site_owner` (never `admin`).

### Avoid

- `GRANT ALL ON *.* TO 'wp_app'@'%'` — the app user should only access its database.
- `'wp_app'@'%'` without a password.
- Root accessible from `%`.
- `mysql_native_password` hacks; use the default authentication plugin supported by your
  PHP client.

---

## Healthcheck

Simplest check inside the container:

```yaml
healthcheck:
  test: ["CMD", "mariadb-admin", "ping", "-h", "127.0.0.1"]
  interval: 10s
  timeout: 5s
  retries: 5
  start_period: 30s
```

Notes:

- `mariadb-admin ping` returns success even if authentication fails in some versions; it
  proves the server is accepting connections.
- If the root account uses unix socket authentication, a socket-based check works
  without a password:

  ```bash
  mariadb-admin --socket=/run/mysqld/mysqld.sock ping
  ```

- Do not put the root password in the healthcheck command (visible in `docker inspect`).
- `start_period` matters: first boot initialization can take 20–40 seconds.

---

## Persistence

The data directory is `/var/lib/mysql`, mounted from the `db_data` named volume. The
volume is backed by `/home/<login>/data/mariadb` (see
[01-architecture.md](01-architecture.md)).

### Verify

```bash
docker compose exec mariadb ls -la /var/lib/mysql | head
docker volume ls | grep db_data
docker volume inspect <project>_db_data
ls -la /home/<login>/data/mariadb | head
```

### Test persistence

1. Create a post in WordPress.
2. `docker compose down` (without `-v`).
3. `docker compose up -d`.
4. The post must still exist.
5. `docker compose down -v` is destructive: it removes the volume. Use only for a clean
   reset, and remember the host-backed directory may also need cleanup depending on the
   driver behavior.

### Reset from scratch

```bash
docker compose down -v
# With driver_opts, also remove the host directory contents:
sudo rm -rf /home/<login>/data/mariadb/*
docker compose up -d --build
```

Be careful: this deletes the database. Confirm with the user/evaluator before running.

---

## Backup and restore

### Logical backup

```bash
docker compose exec -T mariadb sh -c \
  'mariadb-dump --single-transaction --routines --triggers -u root -p"$MARIADB_ROOT_PASSWORD" "$MARIADB_DATABASE"' \
  > backup-$(date +%F).sql
```

If the password is in a secret, read it from the file instead of relying on an env var.

### Restore

```bash
docker compose exec -T mariadb sh -c \
  'mariadb -u root -p"$MARIADB_ROOT_PASSWORD" "$MARIADB_DATABASE"' \
  < backup-2026-12-04.sql
```

### Physical backup

Copy the data directory while the server is stopped, or use `mariadb-backup`. For a
project of this size, a logical dump is enough and easier to explain.

A backup service can be a bonus, but it must be reliable (scheduling, retention, restore
test). Do not claim a backup bonus you have not restored from.

---

## Verification

```bash
docker compose ps
docker compose logs -f mariadb

# Server is running
docker compose exec mariadb mariadb-admin ping

# Root can connect
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e 'SELECT VERSION();'

# Database exists
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e 'SHOW DATABASES;'

# App user can connect and use the database
docker compose exec mariadb mariadb -u "$MYSQL_USER" -p"$(cat ../secrets/db_password.txt)" "$MYSQL_DATABASE" -e 'SHOW TABLES;'

# Users and grants
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e "SELECT user, host FROM mysql.user;"
docker compose exec mariadb mariadb -u root -p"$(cat ../secrets/db_root_password.txt)" -e "SHOW GRANTS FOR '$MYSQL_USER'@'%';"

# From WordPress, prove network connectivity and DB access
docker compose exec wordpress wp db check --allow-root --path=/var/www/html
```

---

## Common errors and fixes

| Symptom | Likely cause | Fix |
| :--- | :--- | :--- |
| `Can't connect to server` from WordPress | `bind-address=127.0.0.1` | Set `0.0.0.0` |
| `Access denied for user` | Wrong password/secret or host grant | Re-check secret, `ALTER USER`, grant `'%'` |
| Container restarts in a loop | Init script fails (permissions, existing user) | Logs, make SQL idempotent |
| `Permission denied` on `/var/lib/mysql` | Data dir owner is root | `chown -R mysql:mysql` |
| Data disappears after `down` | `down -v` used | Use `down` without `-v` |
| Host directory empty | Volume not using `driver_opts` correctly | Inspect volume, check device path |
| Server starts but WordPress can't see DB | `skip-networking` enabled | Set `skip-networking=0` |
| Init runs twice and errors | Non-idempotent SQL | `IF NOT EXISTS`, marker, `ALTER USER` |
| Healthcheck never passes | `start_period` too short / auth issue | Increase, use socket ping |
| `Too many connections` | `max_connections` too low or PHP pool too big | Tune both |

---

## Defense questions

**Q: Why does MariaDB have no published port?**
A: Only NGINX needs to be reachable from the host. WordPress reaches MariaDB through the
Docker network by service name. Publishing `3306` would expose the database to the host
and increase the attack surface.

**Q: Where is the data?**
A: In the `db_data` named volume mounted at `/var/lib/mysql`, backed by
`/home/<login>/data/mariadb`. It survives container removal and rebuilds.

**Q: How do you initialize an empty database without the official image?**
A: The entrypoint checks whether the system tables exist; if not, it initializes the data
directory, applies idempotent SQL to create the database and users, then `exec`s the
server in the foreground. On later starts it skips initialization.

**Q: Why not use the official `mariadb` image?**
A: The subject forbids pulling ready-made application images; only Alpine/Debian bases
are allowed. Building the image yourself also demonstrates that you understand what the
official entrypoint does.

**Q: How is the root password protected?**
A: It is stored in `secrets/db_root_password.txt`, mounted at `/run/secrets`, and read by
the entrypoint. It is not in the image, Compose environment, or Git. Root is restricted
to local connections.
