# 03 — Docker Concepts You Must Be Able to Defend

This document is the theory behind the implementation. Each section ends with a short
answer you can say out loud during the defense.

---

## 1. Virtual Machines vs Docker

### Virtual machines

A VM virtualizes **hardware**. A hypervisor (VirtualBox, libvirt/KVM, VMware) gives the
guest a full virtual CPU, RAM, disk, and firmware. The guest runs its own kernel and its
own init system, then a full userland. Boot times are tens of seconds; RAM overhead is
hundreds of MB per VM.

### Containers

A container virtualizes the **operating system**, not the hardware. All containers share
the host kernel. Docker uses Linux namespaces (isolation of PIDs, network, mounts, users,
IPC, UTS) and cgroups (CPU/memory limits) plus capabilities/seccomp/AppArmor for
security. A container is just one or more processes on the host, started from an image,
with a restricted view of the system. Start times are milliseconds to a few seconds.

### Comparison

| Aspect | Virtual Machine | Docker container |
| :--- | :--- | :--- |
| Virtualizes | Hardware | Operating system |
| Kernel | Own guest kernel | Shared host kernel |
| Boot time | Slow (seconds to minutes) | Fast (milliseconds to seconds) |
| Size | GBs | MBs |
| Isolation | Strong (hardware boundary) | Good (namespaces/cgroups), but weaker than a VM |
| Density | Few per host | Many per host |
| Image/artifact | Disk image | Layered image |
| Typical use | Full OS, different kernels, strong isolation | Packaged services, reproducible deployments |

In Inception, the **VM is the 42 requirement** (the whole project runs inside it), and
**Docker is the deployment model** inside that VM. You are not replacing the VM; you are
using containers to run each service independently.

**Say this:** "A VM virtualizes hardware and runs its own kernel; a container shares the
host kernel and isolates processes with namespaces and cgroups. Containers are lighter
and faster, but a VM gives a stronger security boundary. Inception uses a VM as the
host and containers for service isolation and reproducibility."

---

## 2. Image, container, volume, network

| Object | What it is | Analogy |
| :--- | :--- | :--- |
| **Image** | Read-only, layered filesystem + metadata (entrypoint, env, ports) | Class / template |
| **Container** | A running (or stopped) instance of an image + a writable layer | Object / instance |
| **Volume** | Docker-managed persistent storage, mounted into containers | External disk |
| **Network** | A virtual bridge + DNS namespace for container communication | Private LAN |

Key consequences:

- Deleting a container **does not delete a named volume**. That is why WordPress
  survives `docker compose down` (without `-v`).
- Rebuilding an image **does not delete a volume**. That is why your install script must
  be idempotent: the database and `wp-config.php` may already exist.
- A container's writable layer is ephemeral. Never store data you care about only there.

---

## 3. Secrets vs Environment Variables

### Environment variables

- Passed via `environment:` or `env_file:` in Compose.
- Visible with `docker inspect`, `docker compose config`, `/proc/<pid>/environ`, and in
  crash dumps or logs if the app prints its environment.
- Easy to use; good for **non-sensitive configuration** (domain, database name, title).
- `.env` is also used by Compose for **variable interpolation** (`${VAR}`), which is a
  separate mechanism from passing variables into a container.

### Docker secrets

- Defined at the top level of the Compose file and mounted read-only inside the
  container at `/run/secrets/<name>` (by default).
- Not present in the image and not visible in `docker inspect` as a value.
- Read by the entrypoint/application from the file at runtime.
- In a single-host Compose setup they are files, not a full secret manager; the real
  benefit is separation from the image and from environment dumps.
- For stronger storage, Docker Swarm secrets or an external manager (Vault) can be used;
  that is beyond the mandatory scope but a good bonus talking point.

### Comparison

| Aspect | Environment variable | Docker secret |
| :--- | :--- | :--- |
| Visibility | `inspect`, config, process env | File under `/run/secrets`, readable by container user |
| In image layers? | No, but easy to leak | No |
| Rotation | Restart with new value | Update file/secret, restart |
| Best for | Non-sensitive config | Passwords, keys, tokens, salts |
| Subject requirement | Mandatory to use env vars + `.env` | Strongly recommended for credentials |

### Recommended split for Inception

| Value | Where |
| :--- | :--- |
| `DOMAIN_NAME`, `MYSQL_DATABASE`, `MYSQL_USER`, `WP_TITLE`, admin email/login | `srcs/.env` (non-secret) |
| MariaDB root password | `secrets/db_root_password.txt` |
| MariaDB application password | `secrets/db_password.txt` |
| WordPress admin password | `secrets/wp_admin_password.txt` |
| WordPress second-user password | `secrets/wp_user_password.txt` |
| WordPress salts (optional) | `secrets/wp_salts.txt` |

**Say this:** "Environment variables are convenient but visible in `docker inspect` and
process environments. Docker secrets are mounted as files at runtime, so they never enter
an image layer and are not exposed by inspection. I keep only non-sensitive config in
`.env` and all passwords in secrets."

---

## 4. Docker Network vs Host Network

### Default bridge network

- Containers get an IP on `docker0`.
- Name resolution by container name is **not** provided on the default bridge (legacy).
- Containers can reach the host and the internet through NAT.

### User-defined bridge network (what you should use)

- Docker runs an embedded DNS server; containers resolve each other by **service name**
  or network alias.
- Isolation: only containers on the same network can reach each other by default.
- You can attach/detach containers without recreating them.

### Host network (`network_mode: host`)

- The container shares the host's network namespace: no separate IP, no port mapping,
  and it can bind host ports directly.
- Removes network isolation; a compromised container can reach everything the host can.
- **Forbidden by the subject.**

### Comparison

| Aspect | User-defined Docker network | Host network |
| :--- | :--- | :--- |
| Isolation | Yes, dedicated namespace | None |
| DNS by service name | Yes | N/A |
| Port publishing | Explicit `ports:` | Direct host bind |
| Security | Better | Worse |
| Subject | Required | Forbidden |
| Use case | Microservices, this project | High-performance or host-specific tools |

**Say this:** "A user-defined bridge gives each container its own network namespace and
provides DNS so `wordpress` can reach `mariadb:3306` by name. Host networking would merge
the container with the host and remove isolation, which is why the subject forbids it."

---

## 5. Docker Volumes vs Bind Mounts

### Bind mount

```yaml
volumes:
  - ./wordpress:/var/www/html   # host path -> container path
```

- Directly exposes a host directory.
- Depends on the host's directory structure and permissions.
- Useful for development (live editing) and configuration files.
- Backup/migration is tied to the host path.

### Named volume

```yaml
volumes:
  - wp_data:/var/www/html       # Docker volume name -> container path
```

- Docker manages the storage location (usually under `/var/lib/docker/volumes/`).
- Portable across containers; survives container removal.
- Can be inspected, backed up, and restored with Docker commands.
- The subject requires named volumes for the database and the website files.

### Named volume with a host path (`driver_opts`)

The subject also requires the data to be under `/home/<login>/data`. The standard way to
have both is a named volume using the `local` driver with `driver_opts`:

```yaml
volumes:
  wp_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: /home/<login>/data/wordpress
```

This is **still a named volume** (`docker volume ls` shows `wp_data`) whose backing store
is a host directory. It is not the Compose bind-mount syntax, and the subject's intent
(persistent, Docker-managed storage visible on the host) is satisfied.

### Comparison

| Aspect | Bind mount | Named volume |
| :--- | :--- | :--- |
| Managed by | You / host path | Docker |
| Location | Any host path | Docker's volume dir (or `driver_opts` device) |
| Portability | Tied to host layout | Portable by name |
| Backup | Host tools | `docker run --rm -v ...` or host path if device is set |
| Live edit | Convenient | Not convenient |
| Subject | Forbidden for the two data volumes | Required |
| Inception use | Config files (read-only) are fine | `db_data`, `wp_data` |

**Say this:** "A bind mount maps an arbitrary host path and depends on the host layout; a
named volume is managed by Docker and survives container deletion. Inception requires
named volumes for the database and website, so I use named volumes. To satisfy the
`/home/<login>/data` requirement I back them with `driver_opts` on the local driver,
which keeps them Docker-managed named volumes."

---

## 6. PID 1, `exec`, and why keep-alive hacks are forbidden

When a container starts, the process specified by `ENTRYPOINT`/`CMD` becomes **PID 1**
inside that container's PID namespace. PID 1 has special behavior:

- It must reap orphaned child processes (otherwise zombies accumulate).
- Default signal handling differs: many shells ignore `SIGTERM` when running as PID 1.
- `docker stop` sends `SIGTERM` to PID 1, waits, then sends `SIGKILL`.

A shell entrypoint like:

```sh
#!/bin/sh
service nginx start
tail -f /var/log/nginx/access.log
```

keeps the container alive with `tail`, but `tail` is PID 1. `docker stop` signals `tail`,
not NGINX. NGINX keeps running until `SIGKILL`, logs may be lost, and shutdown is dirty.
The same problem applies to `sleep infinity`, `while true`, and interactive `bash`.

Correct pattern:

```sh
#!/bin/sh
set -eu
# ... bounded initialization, waits, idempotent setup ...
exec "$@"
```

`exec` replaces the shell with the real daemon, so:
- the daemon is PID 1 and receives signals directly;
- the exit code of the daemon is the container exit code (Docker can restart on crash);
- no extra shell process is left behind.

For services that must run in the foreground:

| Service | Foreground command |
| :--- | :--- |
| NGINX | `nginx -g 'daemon off;'` |
| php-fpm | `php-fpm -F` (binary name depends on version) |
| MariaDB | `mariadbd --user=mysql` (or the package's equivalent) |

If you want robust signal forwarding and zombie reaping, use `tini`:

```dockerfile
RUN apk add --no-cache tini
ENTRYPOINT ["/sbin/tini", "--"]
```

**Say this:** "The container's main process is PID 1 and must receive signals directly. I
finish every entrypoint with `exec` so the daemon replaces the shell. Keep-alive hacks
like `tail -f` or `sleep infinity` would make the wrong process PID 1, break graceful
shutdown, and hide crashes from the restart policy."

---

## 7. Images, layers, and build cache

- A Dockerfile creates a **layer per instruction** (roughly).
- Layers are cached and reused if the instruction and its inputs are unchanged.
- Order matters: install packages before copying frequently changing source to keep
  caches useful.
- Multi-stage builds let you compile (for example TypeScript) in a builder stage and copy
  only the output into the final runtime stage, keeping the image small.
- `docker compose build --no-cache` forces a clean rebuild when debugging stale layers.

For Inception:

- Pin the base image tag.
- Install packages in one `RUN` with `--no-cache` where available.
- Copy configuration after package installation.
- Copy entrypoint scripts with executable permissions (`COPY --chmod=755` or `chmod`).
- Do not copy secrets into the image.

---

## 8. Build-time arguments vs environment variables vs secrets

| Mechanism | When available | Visible in image history? | Use for |
| :--- | :--- | :--- | :--- |
| `ARG` | Build time | Yes (`docker history`) | Build options (version, UID) — never passwords |
| `ENV` | Build + runtime | Yes (`docker inspect`) | Non-sensitive defaults |
| `environment:` / `env_file:` | Runtime | Yes (`docker inspect`) | Non-sensitive config |
| Docker secret | Runtime only | No | Passwords, keys, tokens |
| Bind-mounted config | Runtime | No (if not copied) | `nginx.conf`, `my.cnf` |

**Never** use `ARG PASSWORD` or `ENV PASSWORD`. Even if you delete it in a later layer,
the value remains in the image history.

---

## 9. Healthchecks and startup order

- `healthcheck:` runs a command inside the container on an interval and marks the
  container `healthy` or `unhealthy` in `docker compose ps`.
- `depends_on` controls startup **order**, but by default only waits for the container to
  start, not for the service inside to be ready.
- `depends_on: condition: service_healthy` waits for a healthcheck to pass. Use it for
  `wordpress` → `mariadb`.
- Healthchecks are not a substitute for retry logic in the entrypoint (MariaDB can take
  time to initialize on first boot), but they make startup deterministic.

Good healthcheck targets:

| Service | Check |
| :--- | :--- |
| MariaDB | `mariadb-admin ping` (socket or localhost) |
| WordPress | `wp core is-installed` or a PHP-FPM ping endpoint |
| NGINX | HTTPS request to localhost with certificate verification disabled |

---

## 10. Restart policies

| Policy | Behavior |
| :--- | :--- |
| `no` | Never restart (default) |
| `on-failure[:max]` | Restart only on non-zero exit |
| `always` | Always restart, including after Docker daemon restart |
| `unless-stopped` | Always restart unless you explicitly stopped it |

Inception requires restart after a crash. `always` or `unless-stopped` both satisfy it.
`unless-stopped` is friendlier during development: `docker compose stop` stays stopped
after a daemon restart. Pick one and be able to explain it.

Test it:

```bash
docker compose ps
docker compose exec nginx sh -c 'kill -9 1'
sleep 3
docker compose ps           # container should be running again (Restarting/Up)
```

Killing PID 1 with `SIGKILL` simulates a crash. The restart policy should bring it back.

---

## 11. `.env` file vs `env_file:` vs `environment:`

These are three different things and evaluators love this question.

### `srcs/.env`

Compose automatically reads a file named `.env` next to the Compose file for
**interpolation**:

```yaml
environment:
  DOMAIN_NAME: ${DOMAIN_NAME}
```

The value is substituted into the Compose model. It is not automatically passed to the
container unless you also list it under `environment:` or use `env_file:`.

### `env_file:`

```yaml
services:
  wordpress:
    env_file:
      - .env
```

Every variable in the file is injected into the container's environment. Convenient, but
it can leak non-needed variables into every container; prefer explicit `environment:`
for clarity and least privilege.

### `environment:`

```yaml
services:
  wordpress:
    environment:
      WORDPRESS_DB_HOST: mariadb:3306
      WORDPRESS_DB_NAME: ${MYSQL_DATABASE}
```

Explicit, readable, and easy to audit. Values are visible in `docker inspect` — fine for
non-sensitive config.

**Say this:** "`.env` is for Compose interpolation and non-secret values; `env_file`
injects a whole file into a container; `environment` injects explicit variables. I use
`.env` for shared non-secret config and read passwords from Docker secrets at runtime."

---

## 12. Docker Compose model

- `compose` reads `docker-compose.yml` into a model, resolves `${VAR}`, validates it, then
  creates networks, volumes, and containers.
- `docker compose config` renders the final model. Use it to catch interpolation errors
  and to prove there are no secrets or forbidden keys.
- `docker compose up -d --build` builds images, creates missing resources, and starts
  containers in dependency order.
- `docker compose down` removes containers and the network; **volumes survive** unless
  you add `-v`.
- `docker compose down -v` removes named volumes — destructive. Use it only when you
  intentionally want a clean database.

---

## 13. Container users and file permissions

- Images often default to `root` for the master process. The application should drop to
  a dedicated user (`www-data`, `mysql`, `nginx`).
- Bind-mounted host directories keep host ownership. Named volumes inherit ownership
  from the image when first initialized, but host-backed `driver_opts` directories are
  created with host ownership — you must `chown` them to the container UID/GID.
- php-fpm and NGINX must both read `wp_data`. WordPress (php-fpm) must write to it.
- MariaDB must own `db_data` entirely; incorrect ownership causes "Permission denied" on
  the data directory.

Find the UID/GID instead of guessing:

```bash
docker compose exec wordpress id www-data
docker compose exec mariadb id mysql
```

---

## 14. Quick reference: concepts → Inception decisions

| Concept | Decision in this project |
| :--- | :--- |
| Isolation | One container per service |
| Base image | Penultimate stable Alpine or Debian, pinned |
| Networking | One user-defined bridge, service-name DNS |
| Exposure | Only NGINX publishes `443` |
| Persistence | Two named volumes backed by `/home/<login>/data` |
| Secrets | Passwords as files under `/run/secrets` |
| Non-secret config | `srcs/.env` |
| Process model | Daemon in foreground, `exec` in entrypoint |
| Restart | `restart: always` or `unless-stopped` |
| Startup order | Healthchecks + `depends_on: condition: service_healthy` |
| Bonus | Own Dockerfile per service, internal-only where possible |
