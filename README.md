<div align="center">

<pre>
██╗ ███╗   ██╗  ██████╗ ███████╗ ██████╗  ████████╗ ██╗  ██████╗  ███╗   ██╗
██║ ████╗  ██║ ██╔════╝ ██╔════╝ ██╔══██╗ ╚══██╔══╝ ██║ ██╔═══██╗ ████╗  ██║
██║ ██╔██╗ ██║ ██║      █████╗   ██████╔╝    ██║    ██║ ██║   ██║ ██╔██╗ ██║
██║ ██║╚██╗██║ ██║      ██╔══╝   ██╔═══╝     ██║    ██║ ██║   ██║ ██║╚██╗██║
██║ ██║ ╚████║ ╚██████╗ ███████╗ ██║         ██║    ██║ ╚██████╔╝ ██║ ╚████║
╚═╝ ╚═╝  ╚═══╝  ╚═════╝ ╚══════╝ ╚═╝         ╚═╝    ╚═╝  ╚═════╝  ╚═╝  ╚═══╝
</pre>

**Docker** · **Docker Compose** · **NGINX** · **TLS** · **WordPress / PHP-FPM** · **MariaDB** · **Vagrant** · **system administration**

![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?style=flat-square&logo=docker&logoColor=white)
![NGINX](https://img.shields.io/badge/NGINX-TLS%201.2%2F1.3-009639?style=flat-square&logo=nginx&logoColor=white)
![Debian](https://img.shields.io/badge/base-debian%3Abookworm--slim-A81D33?style=flat-square&logo=debian&logoColor=white)
![42](https://img.shields.io/badge/42-Inception-000000?style=flat-square)
![Status](https://img.shields.io/badge/status-work%20in%20progress-orange?style=flat-square)

> Build a small **containerized web infrastructure** from scratch: **NGINX** terminating **TLS** on port **443**, **WordPress** on **PHP-FPM** behind it, **MariaDB** underneath — every image hand-written from a bare **Debian** base, orchestrated with **Docker Compose**, and developed inside a reproducible **Vagrant** VM.

</div>

## Table of Contents

- [Description](#description)
- [Project Status](#project-status)
- [Architecture](#architecture)
- [Services](#services)
- [Network, Ports and Volumes](#network-ports-and-volumes)
- [Configuration and Secrets](#configuration-and-secrets)
- [Usage](#usage)
- [The Development VM](#the-development-vm)
- [Repository Layout](#repository-layout)
- [Testing](#testing)
- [Resources](#resources)
- [AI Usage](#ai-usage)

## Description

**Inception** is the **system administration** project of the **42 curriculum**. The goal is to run a complete web stack where **each service lives in its own container**, built from a **hand-written Dockerfile** on top of a minimal base image — no ready-made service images, no `docker run` one-liners. **Docker Compose** wires the containers together on a private network, **named volumes** backed by host directories keep the data alive across rebuilds, and the only door to the outside is **NGINX on port 443 with TLS**.

The theory the project forces you to learn is the difference between an **image** (an immutable, layered filesystem plus metadata), a **container** (a running instance of that image, isolated by Linux **namespaces** and **cgroups**), and a **volume** (storage that outlives the container). On top of that sit the operational details that separate a demo from a deployment: **reverse proxying** static files vs. dynamic PHP over **FastCGI**, **TLS termination** with a self-signed certificate, **secrets** kept out of images and out of Git, **restart policies**, and a **Makefile** that makes the whole stack reproducible with one command.

Because the 42 workstations do not give students Docker privileges on the host, this repository also carries its own **development VM**: a **Vagrant** box (VirtualBox or libvirt) that provisions Docker Engine and the Compose plugin, forwards HTTPS to the host, and stores everything on the campus `sgoinfre` share — so the stack can be built, run and defended without `sudo` on the host.

## Project Status

> ⚠️ **Work in progress — read this before running anything.** This README describes the target architecture *and* states plainly which parts of it exist in the code today. Nothing below should be read as "the full stack already runs".

| Component | State in this repository |
|---|---|
| **NGINX** (`srcs/requirements/nginx/`) | ✅ **Implemented** — Dockerfile, `nginx.conf`, TLS server block and entrypoint are complete |
| **WordPress / PHP-FPM** (`srcs/requirements/wordpress/`) | 🚧 **Scaffold only** — `Dockerfile`, configs and entrypoint scripts are empty placeholder files; the service is **commented out** in `docker-compose.yml` |
| **MariaDB** (`srcs/requirements/mariadb/`) | 🚧 **Stub** — the Dockerfile stops after `FROM debian:bookworm-slim` and an unfinished `RUN apt-get`; config and init files are empty; the service is **commented out** in `docker-compose.yml` |
| **Bonus services** (`srcs/requirements/bonus/`) | 🚧 **Scaffold only** — directory layout for Adminer, Redis and a TypeScript status service exists, but every file is empty and none is wired into Compose |
| **Compose orchestration** | ✅ Network and both volumes are defined; only the `nginx` service is active |
| **Makefile + Vagrant VM** | ✅ **Implemented** — full target set for the stack and for the VM lifecycle |
| **Documentation** (`docs/`) | ✅ 17 working documents (overview, architecture, per-service notes, roadmap, troubleshooting…) |
| `USER_DOC.md` / `DEV_DOC.md` | 🚧 Empty placeholder files |

One concrete consequence: the NGINX server block already forwards PHP requests to `wordpress:9000`, but there is no `wordpress` service on the network yet, so the stack as committed cannot serve a working WordPress site. The sections below mark each piece as **implemented** or **planned** accordingly.

## Architecture

```mermaid
flowchart LR
    subgraph host["Host (42 workstation)"]
        B["Browser"]
    end
    subgraph vm["Vagrant VM — Docker Engine"]
        subgraph net["Compose network: inception (bridge)"]
            N["nginx ✅<br/>TLS termination<br/>static files<br/>:443 published"]
            W["wordpress 🚧<br/>PHP-FPM :9000<br/>(scaffold, commented out)"]
            M["mariadb 🚧<br/>:3306 internal<br/>(stub, commented out)"]
        end
        V1[("wordpress_data<br/>/home/agalvan-/data/wordpress")]
        V2[("mariadb_data<br/>/home/agalvan-/data/mariadb")]
    end
    B -- "HTTPS 443<br/>(or 127.0.0.1:8443 via VM)" --> N
    N -. "FastCGI wordpress:9000<br/>(configured, service pending)" .-> W
    W -. "MySQL protocol<br/>(planned)" .-> M
    N -- "read-only mount<br/>/var/www/html:ro" --> V1
    W -. "read-write<br/>/var/www/html" .-> V1
    M -. "/var/lib/mysql" .-> V2
```

Solid lines are wired in the current `docker-compose.yml`; dashed lines are the target design, already reflected in the NGINX configuration and in the commented-out Compose services, but not yet backed by working images.

The design rules behind the diagram:

- **One service per container**, each built from `debian:bookworm-slim` with only the packages it needs — the image is the deliverable, not a pulled artifact.
- **Single entry point**: only NGINX publishes a port (`443:443`). WordPress (9000) and MariaDB (3306) are meant to be reachable only from inside the `inception` bridge network, where containers resolve each other by **service name** through Compose's embedded DNS.
- **Data outlives containers**: WordPress files and the MariaDB data directory live in **named volumes with bind-backed storage** under `/home/agalvan-/data/`, so `make re` can rebuild every image without losing the site or the database.
- **Configuration is injected, not baked**: the domain arrives as an environment variable and is rendered into the NGINX config at container start; passwords are generated into `secrets/` and are never committed (see [Configuration and Secrets](#configuration-and-secrets)).

## Services

### NGINX — implemented ✅

Built from `debian:bookworm-slim` with `nginx`, `openssl`, `ca-certificates`, `curl` and `gettext-base` installed via `apt-get --no-install-recommends`, and the distribution's default site removed. The image copies in a custom `nginx.conf` and a server-block **template**, exposes `443`, and starts through `tools/entrypoint.sh`, which:

1. defaults `DOMAIN_NAME` to `agalvan-.42.fr` if unset,
2. generates a **self-signed RSA-2048 certificate** (365 days, SANs for the domain and its `www.` subdomain, key `chmod 600`) if none exists yet,
3. renders the template with `envsubst` (substituting only `${DOMAIN_NAME}`) into `/etc/nginx/conf.d/default.conf`,
4. `exec`s NGINX in the foreground (`daemon off;`), so it runs as PID 1 and receives signals directly.

The server block itself provides:

| Aspect | Configuration |
|---|---|
| Listen | `443 ssl` on IPv4 and IPv6 — no plain-HTTP listener |
| TLS | **TLSv1.2 and TLSv1.3 only**, ECDHE+AESGCM/CHACHA20 cipher list, server cipher preference, shared session cache |
| Security headers | `X-Frame-Options: SAMEORIGIN`, `X-Content-Type-Options: nosniff`, `Strict-Transport-Security` (1 year, subdomains), `server_tokens off` |
| Document root | `/var/www/html` (the `wordpress_data` volume, mounted **read-only**), `index.php` before `index.html` |
| Routing | `try_files $uri $uri/ /index.php?$args` — WordPress-style pretty permalinks |
| PHP | `location ~ \.php$` → **FastCGI** to `wordpress:9000`, with `SCRIPT_FILENAME` and `HTTPS on` parameters (service pending, see status) |
| Static assets | CSS/JS/images/fonts cached 30 days, access log off |
| Hardening | Hidden files (`location ~ /\.) denied, `client_max_body_size 64m`, logs to stdout/stderr |

### WordPress / PHP-FPM — planned 🚧

The directory layout is in place (`Dockerfile`, `conf/php-fmp.conf`, `conf/php.ini`, `tools/entrypoint.sh`, `tools/install-wordpress.sh`) but **every file is currently empty**, and the Compose service — build context, `depends_on: mariadb`, `env_file: .env`, read-write `wordpress_data` mount, `restart: unless-stopped` — is present only as a comment. The intended role: PHP-FPM listening on **9000** inside the network, serving the WordPress code from the shared volume that NGINX mounts read-only.

### MariaDB — planned 🚧

`srcs/requirements/mariadb/Dockerfile` contains only the base image line and an unfinished `RUN apt-get`; `conf/my.cnf`, `tools/entrypoint.sh` and `tools/init.sql` are empty, and the Compose service is commented out. The intended role: the database server on **3306** (internal only), data persisted in `mariadb_data` at `/var/lib/mysql`, initialised from the environment variables and secret files described below.

### Bonus — scaffold 🚧

`srcs/requirements/bonus/` sketches three extra services — **Adminer**, **Redis** (with `conf/redis.conf`) and a **TypeScript status service** (`package.json`, `tsconfig.json`, `src/server.ts`, `src/checks.ts`, `src/types.ts`, `public/index.html`). All files are empty placeholders; nothing is built or referenced by Compose yet.

## Network, Ports and Volumes

Everything below is declared in `srcs/docker-compose.yml` today:

| Item | Value |
|---|---|
| Network | `inception`, `bridge` driver |
| Published ports | `443:443` on the `nginx` service — the only host-published port in the file |
| Internal ports (configured/planned) | `wordpress:9000` (FastCGI, referenced by NGINX), MariaDB `3306` (planned, not yet declared) |
| Restart policy | `unless-stopped` on the active `nginx` service (and in the commented-out services) |
| Container/image names | `nginx` / `nginx` (fixed `container_name` and `image`) |

| Volume | Mounted at | Backing store on the host |
|---|---|---|
| `wordpress_data` | `/var/www/html` in NGINX (**read-only**); read-write in the planned WordPress service | bind-backed local volume → `/home/agalvan-/data/wordpress` |
| `mariadb_data` | `/var/lib/mysql` in the planned MariaDB service (declared, currently unused) | bind-backed local volume → `/home/agalvan-/data/mariadb` |

Both volumes use `driver: local` with `driver_opts: {type: none, o: bind, device: …}`, which gives them **named-volume lifecycle** (Compose creates/removes them) with **bind-mount storage** at a known path — the combination the 42 subject asks for.

## Configuration and Secrets

Configuration is split into **environment variables** (non-sensitive) and **secret files** (passwords), following the rule that neither belongs in a Dockerfile or in Git (`.env`, `*.key` and `*.pem` are git-ignored).

`make setup` prepares both:

- **`srcs/.env`** — copied from `srcs/.env.example` (currently just `DOMAIN_NAME=agalvan-.42.fr` and a placeholder `MYSQL_USER`), `chmod 600`, never overwritten if it exists. A fuller template at the repository root (`.env.example`) lists the variables the finished stack will need: `DOMAIN_NAME`, `MYSQL_DATABASE`, `MYSQL_USER`, `WP_TITLE`, `WP_ADMIN_USER`, `WP_ADMIN_EMAIL`, `WP_SECOND_USER`, `WP_SECOND_EMAIL`.
- **`secrets/`** — `db_root_password.txt`, `db_password.txt`, `wp_admin_password.txt` and `wp_user_password.txt` are generated with `openssl rand -base64 32` (directory `chmod 700`, files `chmod 600`, existing files left untouched), and `wp_salts.txt` is fetched from the WordPress secret-key API when `curl` is available. The committed `secrets/*.txt` files are empty placeholders.

`make check` (a prerequisite of `build`/`up`) refuses to start unless the Compose file and `srcs/.env` exist, the four password files are **non-empty**, and Docker is installed and reachable. Note that, at the current stage, the secrets are generated and checked but **not yet consumed** by any service: Compose does not declare a `secrets:` section, and only `DOMAIN_NAME` is passed into the NGINX container.

## Usage

All day-to-day operations go through the **Makefile**. The Compose targets expect to run where Docker is available — inside the development VM (`make ssh`, then `cd /vagrant && make`) or on any machine with Docker; `make deploy` does the whole thing from the host.

```console
$ make setup     # create srcs/.env and generate secrets/ (first run only)
$ make           # check + build images + start the stack, detached
$ make ps        # container status
$ make logs      # follow logs (SERVICES='nginx' to filter, or make logs-nginx)
$ make config    # print the resolved Compose configuration
$ make down      # stop and remove containers/networks, keep the volumes
```

| Target | Effect |
|---|---|
| `make` / `make all` | `check` + `build` + `up`, then print the site URL |
| `make build` | Build the images (`SERVICES=…` to limit) |
| `make up` | Start the stack detached (`docker compose up -d`) |
| `make down` / `make clean` | `docker compose down --remove-orphans`; volumes preserved |
| `make stop` / `make start` / `make restart` | Container lifecycle without removing anything |
| `make re` | `down` + `build` + `up`; data volumes preserved |
| `make ps` | `docker compose ps` |
| `make logs`, `make logs-<svc>` | Follow the last 200 log lines, all services or one |
| `make exec`, `make shell-<svc>` | Shell in a container (`SERVICE=…`, `CMD=…`; default service is `wordpress`, which does not exist yet — use `make shell-nginx`) |
| `make config` | Validate and print the resolved Compose file |
| `make setup` | Create `srcs/.env` and generate the secret files if missing |
| `make fclean` | ⚠️ **Destructive** — `docker compose down -v --remove-orphans`, removes the named volumes |
| `make help` | Full target list, including the VM targets |

Under the hood every Compose target expands to `docker compose -f srcs/docker-compose.yml --env-file srcs/.env …`, with `SRCS_DIR`, `COMPOSE_FILE`, `ENV_FILE`, `SECRETS_DIR` and `COMPOSE` all overridable from the command line.

## The Development VM

Two Vagrant definitions are provided; the Makefile defaults to the VirtualBox one:

| | `Vagrantfile.ubuntu` (default) | `Vagrantfile` |
|---|---|---|
| Provider | VirtualBox | libvirt |
| Box | `bento/ubuntu-22.04` (pinned version) | `roboxes-x64/debian12` / `roboxes-a64/debian12` by host architecture |
| Resources | 2 vCPU, 4096 MB RAM, 64 GB disk | 2 vCPU, 4096 MB RAM, 20 GB disk |
| Networking | Host-only `192.168.56.10` + `127.0.0.1:8443` forwarded to guest `443` | Host-only `192.168.56.10` |
| Shared folder | rsync of the repo to `/vagrant` | synced folder to `/vagrant` |
| Provisioning | Docker Engine + Compose plugin from Docker's official Ubuntu repository; `vagrant` user added to the `docker` group | Same, from Docker's Debian repository |

On the 42 workstations, VM state is kept under `/sgoinfre/students/<user>/inception-vm/` (boxes, machine folder and disk), and no host `sudo` is required. The main VM targets:

```console
$ make vm-up      # create/boot the VM and provision Docker
$ make deploy     # vm-up, then run `make all` inside /vagrant
$ make ssh        # shell in the VM
$ make hosts      # print the /etc/hosts line for agalvan-.42.fr
$ make vm-status  # VM state
$ make vm-halt    # stop the VM
$ make vm-destroy # ⚠️ destroy the VM and its disk (including /home/agalvan-/data inside it)
```

`make vm-clone`, `make vm-clone-remote`, `make vm-pull` and `make vm-sync` cover the different ways of getting the code into the VM (full local copy including `.git`, fresh GitHub clone, `git pull`, or one-way rsync), and `make vm-info` / `make vm-data` report Docker, data-directory and disk usage. Domain, IP, ports, memory, CPUs and disk size are all overridable variables (`INCEPTION_DOMAIN`, `VM_IP`, `HTTPS_PORT`, `VM_MEMORY`, `VM_CPUS`, `VM_DISK_GB`, …).

## Repository Layout

```text
.
├── Makefile                  # stack targets + VM targets
├── Vagrantfile.ubuntu        # VirtualBox VM (Makefile default)
├── Vagrantfile               # libvirt VM (Debian 12)
├── .env.example              # full variable template for the finished stack
├── docs/                     # 17 working documents: architecture, per-service
│                             #   notes, roadmap, testing, troubleshooting…
├── secrets/                  # generated password files (empty placeholders in Git)
├── USER_DOC.md               # placeholder (empty)
├── DEV_DOC.md                # placeholder (empty)
└── srcs/
    ├── docker-compose.yml    # nginx active; wordpress/mariadb commented out
    ├── .env.example          # template copied by `make setup`
    └── requirements/
        ├── nginx/            # ✅ Dockerfile, conf/, tools/entrypoint.sh
        ├── wordpress/        # 🚧 scaffold (empty files)
        ├── mariadb/          # 🚧 stub Dockerfile, empty conf/tools
        └── bonus/            # 🚧 adminer/, redis/, status/ scaffolds
```

## Testing

There is no automated test suite in this repository; `docs/11-testing-and-defense.md` collects the manual checks planned for the defence. What can be verified at the current stage:

```console
$ make config        # Compose file resolves; only nginx is active
$ make setup         # srcs/.env created, secrets generated with 600 perms
$ make build         # the NGINX image builds from debian:bookworm-slim
```

Checks that only become meaningful once WordPress and MariaDB land: HTTPS answering on 443 with TLSv1.2/1.3 and refusing plain HTTP, the site surviving `make re` and a VM reboot (volume persistence), containers restarting after a crash (`restart: unless-stopped`), MariaDB and PHP-FPM being unreachable from outside the `inception` network, and no password appearing in any image layer, Compose file or Git history.

## Resources

- [Docker Compose documentation](https://docs.docker.com/compose/) — services, networks, volumes and secrets
- [Dockerfile reference](https://docs.docker.com/reference/dockerfile/) — image building best practices
- [NGINX documentation](https://nginx.org/en/docs/) — server blocks, TLS and the FastCGI module
- [MariaDB Knowledge Base](https://mariadb.com/kb/en/documentation/) — server configuration and initialisation
- [WordPress developer resources](https://developer.wordpress.org/) — installation and `wp-config.php`
- [Vagrant documentation](https://developer.hashicorp.com/vagrant/docs) — providers, networking and provisioning
- [42 Norminette](https://github.com/42School/norminette) — the 42 coding standard (for the C projects; Inception is judged on the infrastructure)

## AI Usage

AI assistance was used to help draft and structure this README. Every claim about which services are implemented, which ports and volumes are declared, and which Makefile targets exist was checked against the code in this repository; planned components are explicitly marked as such.

*This project has been created as part of the 42 curriculum by agalvan-.*
