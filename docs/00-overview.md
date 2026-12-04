# 00 — Project Overview and Rules

## What Inception is really testing

The subject says "system administration", but the evaluation is mostly about **whether
you understand the stack you assembled**. You will be asked *why* a volume is not a bind
mount, *why* the database has no published port, *what* happens when PID 1 receives
`SIGTERM`, and *how* NGINX reaches PHP-FPM. Memorizing commands is not enough.

Your deliverables:

1. A working Docker Compose infrastructure on a **virtual machine**.
2. Your own **Dockerfiles** (no pulling ready-made application images).
3. Two **named volumes** storing data under `/home/<login>/data`.
4. A dedicated **Docker network**.
5. A root `Makefile`.
6. Root documentation: `README.md`, `USER_DOC.md`, `DEV_DOC.md`.
7. Optional **bonus services**, each with its own Dockerfile.

---

## Mandatory requirements checklist

### Infrastructure

- [ ] Everything runs inside a **VM**.
- [ ] `docker compose` is used (not plain `docker run`).
- [ ] Configuration files live under `srcs/`.
- [ ] `Makefile` is at the repository root and builds/starts the whole app.
- [ ] Each service runs in its **own dedicated container**.
- [ ] Each image has the **same name as its service**.
- [ ] Images are built from the **penultimate stable Alpine** or **Debian**.
- [ ] Each service has its **own Dockerfile**, called from `docker-compose.yml`.
- [ ] No ready-made application images are pulled. Only Alpine/Debian bases.
- [ ] The `latest` tag is **never** used.
- [ ] Containers **restart automatically** after a crash.

### Services

- [ ] **NGINX** container with **TLSv1.2 or TLSv1.3 only**.
- [ ] **WordPress + php-fpm** container, installed and configured, **no NGINX**.
- [ ] **MariaDB** container, **no NGINX**.
- [ ] NGINX is the **only entry point**, via port **443 only**.

### Storage and network

- [ ] Named volume for the **WordPress database**.
- [ ] Named volume for the **WordPress website files**.
- [ ] Both named volumes store data under `/home/<login>/data` on the host.
- [ ] No bind mounts for those two volumes in the Compose `volumes:` service syntax.
- [ ] A dedicated Docker network connects the containers.
- [ ] No `network: host`, no `--link`, no `links:`.
- [ ] The `network` key is present in `docker-compose.yml`.

### WordPress / MariaDB

- [ ] Database contains **two users**, one of them an administrator.
- [ ] Administrator username does **not** contain `admin`, `Admin`, `administrator`,
      or `Administrator` (case-insensitive substring — `admin-123` is forbidden).
- [ ] Domain `<login>.42.fr` resolves to your local IP.
- [ ] WordPress is reachable at `https://<login>.42.fr`.

### Security

- [ ] No password in any Dockerfile.
- [ ] Environment variables are used.
- [ ] A `.env` file stores environment variables.
- [ ] Confidential values use **Docker secrets** (strongly recommended).
- [ ] No credentials in the Git repository.
- [ ] `.env` and `secrets/` are gitignored.

### Documentation

- [ ] `README.md` first line is italic and exactly the required sentence.
- [ ] README has **Description**, **Instructions**, **Resources**.
- [ ] README project description compares:
  - Virtual Machines vs Docker
  - Secrets vs Environment Variables
  - Docker Network vs Host Network
  - Docker Volumes vs Bind Mounts
- [ ] `USER_DOC.md` explains services, start/stop, access, credentials, health checks.
- [ ] `DEV_DOC.md` explains setup, build, container/volume commands, data persistence.
- [ ] All docs are in English and Markdown.

### Forbidden shortcuts

- [ ] No `tail -f`, `sleep infinity`, `while true`, or `bash` used to keep a container alive.
- [ ] No infinite-loop entrypoint.
- [ ] No `latest` tag.
- [ ] No `network_mode: host`.
- [ ] No `links:`.
- [ ] No credentials committed.

---

## The "one container is not enough" model

Think of the stack as three responsibilities that must not be mixed:

| Responsibility | Service | Runs | Must NOT run |
| :--- | :--- | :--- | :--- |
| TLS termination + HTTP routing | `nginx` | NGINX | PHP, MariaDB |
| Application logic | `wordpress` | php-fpm + WordPress | NGINX, MariaDB |
| Persistence | `mariadb` | MariaDB server | NGINX, PHP |

This separation is a security and reliability decision, and you should say so during the
defense: each container has a smaller attack surface, can be restarted independently, and
has its own resource and permission boundary.

---

## How the evaluation usually goes

1. **Check the repo** for forbidden files, credentials, missing docs.
2. **Run `make`** from a clean state and wait.
3. **Open `https://<login>.42.fr`** and verify WordPress works.
4. **Inspect** `docker compose ps`, images, volumes, network.
5. **Ask you to explain** the architecture and the four mandatory comparisons.
6. **Break something** (stop a container, change a config, add a user) and watch you fix it.
7. **Only then** look at bonuses.

### Definition of done

You are done with the mandatory part when:

- `make` from a clean checkout produces a working HTTPS WordPress site.
- `make down` stops everything cleanly; `make` again preserves posts and users.
- Killing the main process of any container makes Docker restart it.
- `docker compose config` shows no secrets, no `latest`, no host network, no `links`.
- You can explain every line of your Compose file and Dockerfiles.
- A peer can follow `DEV_DOC.md` and rebuild the project from scratch.

---

## Effort and risk map

| Area | Effort | Risk | Notes |
| :--- | :---: | :---: | :--- |
| VM + Docker install | Low | Low | Do this first |
| MariaDB init | Medium | Medium | The most common failure point |
| WordPress + php-fpm | High | High | Permissions and first-boot install |
| NGINX + TLS | Medium | Medium | FastCGI path and certificate SAN |
| Volumes under `/home/<login>/data` | Low | Medium | Host directory permissions |
| Makefile | Low | Low | Keep targets idempotent |
| Secrets | Low | Low | Do it before the first commit |
| Required docs | Medium | Low | Write them as you build |
| Bonus: Redis | Medium | Low | High value for little code |
| Bonus: TypeScript dashboard | Medium | Medium | Great learning, must not break mandatory |

Build in the order in [04-build-roadmap.md](04-build-roadmap.md). Do not start NGINX
before MariaDB and WordPress work from inside their containers; debugging three broken
layers at once is how people lose days.
