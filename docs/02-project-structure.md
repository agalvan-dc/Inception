# 02 — Project Structure

## Canonical tree

Use this as the target. It matches the subject's expected layout and keeps every
configuration file under `srcs/`.

```text
inception/
├── Vagrantfile                       # multi-arch VM: Debian 12, AMD64/ARM64, Docker
├── Makefile                          # MANDATORY: build/start/stop/clean everything
├── README.md                         # MANDATORY DOC: first line + 4 required sections
├── USER_DOC.md                       # MANDATORY DOC: end-user / admin guide
├── DEV_DOC.md                        # MANDATORY DOC: developer / rebuild guide
├── .gitignore                        # must ignore .env, secrets, data, certs
├── .dockerignore                     # optional global ignore (see notes)
├── .env.example                      # template with placeholders, NO real secrets
├── docker-compose.yml                # optional root shim OR move it; see note below
├── secrets/                          # NOT committed
│   ├── db_root_password.txt
│   ├── db_password.txt
│   ├── wp_admin_password.txt
│   ├── wp_user_password.txt
│   └── wp_salts.txt                  # optional but recommended
├── srcs/
│   ├── docker-compose.yml            # the real Compose file
│   ├── .env                          # real non-secret config, NOT committed
│   ├── .env.example                  # committed template
│   └── requirements/
│       ├── nginx/
│       │   ├── Dockerfile
│       │   ├── .dockerignore
│       │   ├── conf/
│       │   │   ├── nginx.conf
│       │   │   └── default.conf       # or sites-enabled/default.conf
│       │   └── tools/
│       │       ├── entrypoint.sh
│       │       └── generate-cert.sh   # optional; or generate at build time
│       ├── wordpress/
│       │   ├── Dockerfile
│       │   ├── .dockerignore
│       │   ├── conf/
│       │   │   ├── php-fpm.conf       # or www.conf
│       │   │   └── php.ini
│       │   └── tools/
│       │       ├── entrypoint.sh
│       │       └── install-wordpress.sh
│       ├── mariadb/
│       │   ├── Dockerfile
│       │   ├── .dockerignore
│       │   ├── conf/
│       │   │   └── my.cnf             # bind-address, charset, etc.
│       │   └── tools/
│       │       ├── entrypoint.sh
│       │       └── init.sql           # templated or applied at first boot
│       └── bonus/                     # optional; one subfolder per bonus service
│           ├── redis/
│           │   ├── Dockerfile
│           │   └── conf/redis.conf
│           ├── adminer/
│           │   └── Dockerfile
│           └── status/                # recommended TypeScript service
│               ├── Dockerfile
│               ├── package.json
│               ├── tsconfig.json
│               ├── src/
│               │   ├── server.ts
│               │   ├── checks.ts
│               │   └── types.ts
│               └── public/            # built frontend assets (or separate web/)
│                   └── index.html
└── docs/                             # this guide (not required by the subject)
```

> The subject's example tree puts `docker-compose.yml`, `.env`, and `requirements/`
> inside `srcs/`, and `secrets/` at the repository root. Your current repository has an
> **empty `docker-compose.yml` at the root** and service folders already under `srcs/`.
> Pick one layout and stay consistent: either move the real Compose file to
> `srcs/docker-compose.yml` (recommended, matches the example) and let the Makefile use
> `-f srcs/docker-compose.yml`, or keep it at the root and reference it explicitly.
> Do not maintain two different Compose files.

---

## File-by-file contract

### Root files

| File | Purpose | Key rules |
| :--- | :--- | :--- |
| `Vagrantfile` | Creates the VM | Multi-arch Debian 12; installs Docker + Compose; see [14-vagrant.md](14-vagrant.md) |
| `Makefile` | Single entry point | `make` builds and starts; use `docker compose -f ... up -d --build`; targets must be idempotent |
| `README.md` | Public project page | First line exactly the italic sentence from the subject; Description, Instructions, Resources; the 4 comparisons |
| `USER_DOC.md` | Non-technical usage | Services, start/stop, website + admin panel, credentials location, health checks |
| `DEV_DOC.md` | Rebuild from scratch | Prerequisites, env/secrets, build/launch, container/volume commands, data persistence |
| `.gitignore` | Keep secrets out of Git | Ignore `srcs/.env`, `secrets/*.txt`, `*.pem`, `*.key`, `data/`, `node_modules/`, build outputs |
| `.dockerignore` | Smaller build context | Ignore `.git`, docs, secrets, node_modules, host data |
| `.env.example` | Template | Placeholders only; safe to commit |
| `docs/` | This guide | Optional; not evaluated as a deliverable |

### `srcs/docker-compose.yml`

The single source of truth for the infrastructure. It must declare:

- **3 mandatory services**: `nginx`, `wordpress`, `mariadb`.
- For each service: `build:` (context + Dockerfile), `image:` (same name as service,
  explicit tag, never `latest`), `restart:`, `networks:`, `depends_on:` where useful.
- `secrets:` top-level definitions pointing to `../secrets/*.txt`.
- `volumes:` top-level definitions for `db_data` and `wp_data`.
- `networks:` top-level definition for `inception`.
- Only `nginx` has a `ports:` entry (`443:443`).
- No `links:`, no `network_mode: host`, no bind mounts for the two data volumes.

### `srcs/.env`

Non-secret configuration only. Example keys:

```dotenv
DOMAIN_NAME=<login>.42.fr
MYSQL_DATABASE=wordpress
MYSQL_USER=wp_app
WP_TITLE=Inception
WP_ADMIN_USER=<not-containing-admin>
WP_ADMIN_EMAIL=<you>@student.42.fr
WP_SECOND_USER=<second-user>
WP_SECOND_EMAIL=<second>@student.42.fr
```

Passwords **never** go here. `.env` is gitignored; `.env.example` is committed.

### `srcs/requirements/nginx/`

| File | Contract |
| :--- | :--- |
| `Dockerfile` | Alpine/Debian base, install `nginx` + `openssl`, copy config, expose 443, entrypoint + `CMD` running NGINX in foreground |
| `conf/nginx.conf` | Global settings: `user`, `worker_processes`, `events`, `http` include |
| `conf/default.conf` | `server` block: `listen 443 ssl`, `ssl_protocols TLSv1.2 TLSv1.3`, cert paths, `root /var/www/html`, PHP location → `wordpress:9000` |
| `tools/entrypoint.sh` | Optional: ensure certificate exists, then `exec "$@"` |
| `tools/generate-cert.sh` | Optional: self-signed cert with CN/SAN `<login>.42.fr` |

### `srcs/requirements/wordpress/`

| File | Contract |
| :--- | :--- |
| `Dockerfile` | Alpine/Debian base, PHP + php-fpm + required extensions, wp-cli, copy config and scripts, expose 9000, entrypoint + `CMD` running php-fpm in foreground |
| `conf/php-fpm.conf` | Listen on `9000`, correct user/group, clear environment settings |
| `conf/php.ini` | Upload limits, memory limit, timezone (optional but useful) |
| `tools/entrypoint.sh` | Wait for DB, populate `wp_data` if empty, run install idempotently, then `exec "$@"` |
| `tools/install-wordpress.sh` | `wp core install`, users, URL, permissions; must be safe to run twice |

### `srcs/requirements/mariadb/`

| File | Contract |
| :--- | :--- |
| `Dockerfile` | Alpine/Debian base, install `mariadb` + client, create data dir, copy config/scripts, expose 3306, entrypoint |
| `conf/my.cnf` | `bind-address=0.0.0.0`, `skip-networking=0`, charset, socket |
| `tools/entrypoint.sh` | Initialize data dir if empty, apply SQL idempotently, `exec` the server |
| `tools/init.sql` | `CREATE DATABASE IF NOT EXISTS`, `CREATE USER IF NOT EXISTS`, `GRANT` (password injected at runtime, not hardcoded) |

### `srcs/requirements/bonus/`

One folder per extra service, each with its own `Dockerfile`. See
[09-bonus-services.md](09-bonus-services.md) and
[10-typescript-web.md](10-typescript-web.md).

---

## Naming rules that evaluators check

| Thing | Rule | Example |
| :--- | :--- | :--- |
| Compose service | Lowercase, descriptive | `wordpress`, `mariadb`, `nginx` |
| Image | Same name as service, explicit local tag | `image: nginx:inception` |
| Container | Predictable; `container_name` optional | `inception-nginx` |
| Named volume | Clear | `db_data`, `wp_data` |
| Network | Clear | `inception` |
| Domain | `<login>.42.fr` | `agalvan-.42.fr` |
| WordPress admin | No `admin`/`administrator` substring | `site_owner` |
| Secrets | `.txt` files under `secrets/` | `db_password.txt` |

**Image name vs tag.** The requirement is that the image has the same *name* as its
service. `image: nginx:inception` keeps the repository name `nginx` and adds a local tag
so you never produce a `latest` tag. Base images in `FROM` must also be pinned:
`FROM alpine:3.24` (or whatever the penultimate stable is when you build), never
`FROM alpine:latest`.

---

## What must never be committed

- `srcs/.env` with real values.
- Anything under `secrets/` except a `.gitkeep` or `.example`.
- TLS private keys (`*.key`, `*.pem` containing keys).
- `node_modules/`, `dist/`, `build/`, `.next/`, `coverage/`.
- Host data directories, database dumps, WordPress uploads.
- Editor/OS files.

Suggested `.gitignore` shape:

```gitignore
srcs/.env
secrets/*
!secrets/.gitkeep
!secrets/*.example
*.key
*.pem
node_modules/
dist/
build/
coverage/
data/
.DS_Store
```

Verify before submitting:

```bash
git status --short
git ls-files | grep -E '(\.env$|secrets/|\.key$|\.pem$)' && echo "STOP: secret tracked"
grep -RIn --exclude-dir=.git --exclude='*.example' -E 'password|passwd|secret' . | head
```

---

## Current repository vs target

| Current | Target |
| :--- | :--- |
| Empty `Makefile` at root | Implement it |
| Empty `docker-compose.yml` at root | Move to `srcs/` or reference it from Makefile consistently |
| `srcs/{nginx,mariadb,wordpress,redis,ftp}/Dockerfile` all empty | Fill mandatory three first; keep bonus folders for later |
| Empty `.env.example`, `.gitignore`, `.dockerignore` | Fill them before the first real commit |
| Empty `README.md`, `USER_DOC.md`, `DEV_DOC.md` | Distill from docs/13-final-deliverables.md at the end |
| `inception_subject.md` | Keep for reference; it is not a deliverable |
| `Vagrantfile` | Keep if you use Vagrant; it installs Docker in the VM |

Do not delete the `Vagrantfile` or the subject file; they are useful context. Do not
start coding the bonus `redis` and `ftp` folders until the mandatory stack passes every
test in [11-testing-and-defense.md](11-testing-and-defense.md).
