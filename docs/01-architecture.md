# 01 — Architecture

## Target diagram

```text
                        Browser
                           |
                           | HTTPS :443 (TLS 1.2 / 1.3)
                           v
+-----------------------------------------------------------------------+
| VM (Docker host)                                                      |
|                                                                       |
|  +-----------------------------------------------------------------+  |
|  | Docker network: inception (bridge)                              |  |
|  |                                                                 |  |
|  |   +-----------+   3306 TCP   +----------------+   9000 TCP      |  |
|  |   |  mariadb  | <-----------> |   wordpress    | <------------+  |  |
|  |   |  MariaDB  |               | WP + php-fpm   |              |  |  |
|  |   +-----------+               +----------------+              |  |  |
|  |         ^                             ^                      |  |  |
|  |         |                             |                      |  |  |
|  |   [db_data]                      [wp_data]                  |  |  |
|  |         |                             |                      |  |  |
|  |         |                             +----------------------+  |  |
|  |         |                                                    |  |
|  |         |                          +----------------------+  |  |
|  |         |                          |        nginx         |--+  |
|  |         |                          |  TLS + static + proxy|     |
|  |         |                          +----------------------+     |
|  |         |                                    ^                 |
|  +---------|------------------------------------|-----------------+  |
|            |                                    |                    |
|            v                                    |                    |
|   /home/<login>/data/mariadb          /home/<login>/data/wordpress   |
|                                                                       |
+-----------------------------------------------------------------------+
                                    ^
                                    | published port 443 only
                                 [ WWW ]
```

The only published port is `443`. MariaDB `3306` and php-fpm `9000` are reachable only
inside the Docker network.

---

## Services and responsibilities

### `nginx`

- Terminates TLS (`443`, protocols `TLSv1.2` and `TLSv1.3` only).
- Serves static WordPress files directly from the shared `wp_data` volume.
- Forwards PHP requests to `wordpress:9000` over FastCGI.
- Is the **only** container with a published host port.
- Does not contain PHP or MariaDB.

### `wordpress`

- Contains **php-fpm** and the WordPress code.
- Talks to `mariadb:3306` using the service name (Docker DNS).
- Does **not** contain NGINX and does not publish a port.
- Owns writes to the `wp_data` volume (uploads, plugins, themes, generated files).
- Runs the first-boot installation (database schema, admin user, second user).

### `mariadb`

- Runs the MariaDB server only.
- Stores its data directory in the `db_data` volume.
- Does **not** contain NGINX or PHP and does not publish a port.
- Accepts connections from the `wordpress` container on `3306`.

---

## Network design

| Property | Value |
| :--- | :--- |
| Compose network name | `inception` (your choice, keep it consistent) |
| Driver | `bridge` (default) |
| Subnet | Let Docker choose unless you need a fixed one |
| DNS | Docker's embedded DNS resolves service names |
| Published ports | `443` on `nginx` only |
| Host network | Forbidden |

**Why a custom bridge network?** It isolates the stack from other Docker projects,
provides automatic name resolution (`wordpress` resolves to the container IP), and lets
you control which ports are exposed. The default bridge does not provide automatic DNS
resolution by name, and `network_mode: host` removes isolation entirely.

**Do not add** `ports:` to `mariadb` or `wordpress`. If you need to debug them, use
`docker compose exec` from inside the network — that also proves you understand it.

---

## Volume design

| Volume | Mounted in | Container path | Host path |
| :--- | :--- | :--- | :--- |
| `db_data` | `mariadb` | `/var/lib/mysql` | `/home/<login>/data/mariadb` |
| `wp_data` | `wordpress`, `nginx` (read) | `/var/www/html` | `/home/<login>/data/wordpress` |

The subject requires **named volumes**, not bind mounts, and requires the data to land
under `/home/<login>/data`. The standard way to satisfy both is a named volume using the
`local` driver with `driver_opts` pointing at a host directory:

```yaml
# Shape only — you write the final version.
volumes:
  db_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: /home/<login>/data/mariadb
```

This is still a **named volume**: Docker manages it, you reference it by name, and it
appears in `docker volume ls`. It is not a Compose bind mount (`./host:/container`).
Be ready to explain this distinction during the defense — some evaluators will ask.

**Create the host directories before the first `make`** (or your entrypoint/Makefile
must create them). They must be writable by the container users:

- MariaDB runs as `mysql` (UID/GID varies by base image).
- php-fpm/WordPress runs as `www-data` (UID/GID varies by base image).

Use `docker compose exec` to inspect the actual UID/GID rather than guessing.

---

## Port plan

| Port | Service | Exposure | Purpose |
| :---: | :--- | :--- | :--- |
| `443/tcp` | `nginx` | Host → public | Mandatory HTTPS entry point |
| `3306/tcp` | `mariadb` | Internal only | WordPress → database |
| `9000/tcp` | `wordpress` | Internal only | NGINX → php-fpm |
| `6379/tcp` | `redis` (bonus) | Internal only | WordPress object cache |
| `3000/tcp` | `status` (bonus) | Internal only, proxied by nginx | Monitoring dashboard |
| `8080/tcp` | `adminer` (bonus) | Optional host port or proxied | Database UI |
| `21/21000-21010` | `ftp` (bonus) | Optional | FTP access to WordPress files |

The subject allows extra ports **for bonuses**, but every extra published port is extra
attack surface. Prefer proxying bonus HTTP services through the existing NGINX on `443`
and keep only `443` public. Explain that choice during the defense.

---

## Request lifecycle

### A normal page request

1. Browser resolves `<login>.42.fr` to `<VM_IP>` (via `/etc/hosts`).
2. Browser opens TCP `443` to the `nginx` container.
3. NGINX completes the TLS handshake with the self-signed certificate.
4. NGINX checks for a static file in `wp_data`.
   - If it exists (CSS, JS, image), it returns it directly.
   - If it is a PHP request or a pretty permalink, it forwards over FastCGI to
     `wordpress:9000`.
5. php-fpm executes WordPress.
6. WordPress connects to `mariadb:3306` using the app user and password from a secret.
7. WordPress renders HTML; php-fpm returns it to NGINX; NGINX returns it over TLS.

### A first-boot request

1. `mariadb` starts, initializes the data directory if empty, creates the database and
   users, then becomes healthy.
2. `wordpress` waits for MariaDB health, populates `wp_data` if needed, runs
   `wp core install` idempotently, creates the second user, then starts php-fpm.
3. `nginx` waits for WordPress health (or starts and returns `502` until PHP is ready).
4. The first browser request reaches a fully installed site.

### A crash

- Docker's restart policy (`restart: always` or `unless-stopped`) restarts the container.
- `wp_data` and `db_data` survive because they are volumes, not container layers.
- MariaDB may need a few seconds to recover; healthchecks and `depends_on` handle order.

---

## Process model / PID 1

| Service | Main process | How it stays foreground |
| :--- | :--- | :--- |
| `nginx` | NGINX master | `daemon off;` |
| `wordpress` | php-fpm master | `-F` / `--nodaemonize` |
| `mariadb` | `mariadbd` | foreground by default |

Each entrypoint script must finish with `exec "$@"` (or `exec` the real daemon) so the
daemon becomes **PID 1** and receives `SIGTERM`/`SIGINT` directly. This is why
`tail -f`, `sleep infinity`, `while true`, and `bash` keep-alive hacks are forbidden:
they swallow signals, delay shutdown, and hide crashes from Docker.

If you need a tiny init for signal forwarding and zombie reaping, install `tini` and use
it as the entrypoint. It is allowed and easy to justify.

---

## Build-time vs runtime

| Concern | Build time (Dockerfile) | Runtime (entrypoint) |
| :--- | :--- | :--- |
| Install packages | Yes | No |
| Download WordPress core | Possible | Possible |
| Create DB schema | No (volume not mounted) | Yes |
| Generate TLS certificate | Possible (no secret) | Possible |
| Read passwords | **Never** | Yes, from `/run/secrets/*` |
| Install plugins/themes | Possible | Idempotent |
| Start daemon | No | Yes (`exec`) |

Rule of thumb: **anything that depends on a mounted volume or a secret must happen at
runtime**, because the volume and secrets are only available when the container starts.

---

## Security boundaries

- Only NGINX is exposed to the host.
- The database is never reachable from the host network.
- Passwords exist as files under `/run/secrets/`, not in image layers or Compose
  environment blocks.
- Containers run as dedicated service users where possible; avoid `root` for the
  application processes even though the master process may start as root.
- The TLS private key is not committed and is readable only by the NGINX process.
- Bonus services are internal-only whenever possible.

---

## Diagram to reproduce for the defense

Be able to draw this from memory and narrate it in under 60 seconds:

```text
Browser --443--> nginx --9000--> wordpress --3306--> mariadb
                   |                 |                  |
                   +---- wp_data ----+               db_data
```

Then add: "All three containers share one user-defined bridge network; only nginx
publishes a port; both data volumes are backed by `/home/<login>/data`; each container
restarts automatically and runs its daemon as PID 1."
