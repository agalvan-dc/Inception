# 13 — Final Deliverables: README, USER_DOC, DEV_DOC

These three files must be at the **repository root** (not only in `docs/`). The subject
requires them. Use this document as an outline; write them in your own words and keep them
accurate to your implementation.

All three must be in **English** and Markdown.

---

## `README.md`

### Mandatory first line

The very first line must be italicized and read exactly:

```markdown
*This project has been created as part of the 42 curriculum by <login1>[, <login2>[, <login3>[...]]].*
```

Replace `<login1>` with your 42 login. If you work alone, one login. Do not add a title
before it.

### Required sections

```markdown
*This project has been created as part of the 42 curriculum by <login>.*

# Inception

## Description

## Instructions

## Resources

## Project description
```

You may add sections, but these must exist.

### Description — what to include

- What the project is: a Docker Compose infrastructure on a VM.
- The three mandatory services and their roles.
- The two named volumes and the network.
- The goal: learn system administration with Docker, isolation, persistence, secrets.
- A one-paragraph architecture summary.
- Mention the bonus service(s), clearly separated from the mandatory part.

### Instructions — what to include

- Prerequisites: a Linux VM, Docker Engine, Docker Compose plugin, `make`.
- How to configure `/etc/hosts` for `<login>.42.fr`.
- How to create `.env` from `.env.example`.
- How to create the secret files (do **not** include real values).
- How to create `/home/<login>/data` directories.
- `make` to build and start.
- `make down` to stop.
- `make fclean` warning (destructive).
- URL: `https://<login>.42.fr`.
- How to find credentials locally.
- A short troubleshooting pointer.

Do not paste real passwords. Show placeholders and file paths.

### Resources — what to include

Classic references:

- Docker documentation: <https://docs.docker.com/>
- Docker Compose: <https://docs.docker.com/compose/>
- NGINX documentation: <https://nginx.org/en/docs/>
- PHP-FPM: <https://www.php.net/manual/en/install.fpm.php>
- WordPress documentation: <https://wordpress.org/documentation/>
- MariaDB documentation: <https://mariadb.com/kb/en/documentation/>
- Alpine Linux: <https://alpinelinux.org/>
- Debian: <https://www.debian.org/doc/>
- TLS: <https://www.openssl.org/docs/>
- Docker volumes: <https://docs.docker.com/engine/storage/volumes/>
- Docker networking: <https://docs.docker.com/engine/network/>
- Docker secrets: <https://docs.docker.com/engine/swarm/secrets/>
- PID 1 / signals: <https://docs.docker.com/engine/containers/run/#foreground>
- 42 Inception subject (in the repository)

AI usage description (required by the subject): specify **which tasks** and **which parts**
used AI. Example structure:

```markdown
### AI usage

- Used AI to review my understanding of PID 1 and entrypoint signal handling.
- Used AI to draft checklists and troubleshooting tables in `docs/`; I verified every
  command and rewrote the final documentation myself.
- Used AI to suggest TypeScript project structure for the bonus; I wrote the code and
  tested it.
- I did not use AI to generate credentials and did not paste any real secret into a tool.
```

Be honest and specific. The subject explicitly asks for it.

### Project description — the four mandatory comparisons

This section must explain the use of Docker and the sources included in the project, and
must compare:

1. **Virtual Machines vs Docker**
2. **Secrets vs Environment Variables**
3. **Docker Network vs Host Network**
4. **Docker Volumes vs Bind Mounts**

Use [03-docker-concepts.md](03-docker-concepts.md) as source material, but write it in
your own words and tie each comparison to **your** implementation. Example structure:

```markdown
## Project description

Inception runs a three-service web stack inside a virtual machine...

### Virtual Machines vs Docker
...

### Secrets vs Environment Variables
...

### Docker Network vs Host Network
...

### Docker Volumes vs Bind Mounts
...

### Design choices
- Alpine/Debian base images, pinned.
- Only NGINX publishes 443.
- php-fpm separated from NGINX.
- DB and site data in named volumes under /home/<login>/data.
- Passwords in Docker secrets; config in .env.
- Restart policy.
- Bonus services and why.
```

### Sources included

Explain the repository layout briefly:

- `Makefile`
- `srcs/docker-compose.yml`
- `srcs/.env.example`
- `srcs/requirements/{nginx,wordpress,mariadb}`
- `secrets/` (ignored)
- `docs/` (optional)
- bonus folders

### README checklist

- [ ] First line is the exact italic sentence.
- [ ] Description present.
- [ ] Instructions present (setup, build, run, stop).
- [ ] Resources present, including AI usage description.
- [ ] Project description explains Docker and sources.
- [ ] All four comparisons present.
- [ ] No credentials or secrets.
- [ ] English.
- [ ] Links work.

---

## `USER_DOC.md`

Audience: an end user or administrator who does not know the repository.

### Required content

1. **What this stack provides**
   - The website (WordPress).
   - The administration panel.
   - The database (internal).
   - The bonus services (if any) and what they do.
2. **How to start the project**
   - `make`
   - What to expect (containers start, first boot takes time).
   - How to check status.
3. **How to stop the project**
   - `make down`
   - Difference between stop and destructive reset.
4. **How to access the website**
   - `https://<login>.42.fr`
   - Self-signed certificate warning (accept for local evaluation).
5. **How to access the administration panel**
   - `https://<login>.42.fr/wp-admin/`
   - Admin username (not the password).
6. **Where credentials are stored**
   - `secrets/*.txt` locally, gitignored.
   - Never in the repository or docs.
   - How to change a password (high-level, with the caveat that DB/WP must be updated).
7. **How to check that services are running**
   - `docker compose ps`
   - `docker compose logs`
   - healthcheck status
   - a simple browser/curl check.
8. **Common operations**
   - Restart a service.
   - View logs.
   - Back up/restore (if implemented).
   - Reset (with a clear warning).
9. **Troubleshooting basics**
   - Site not loading: check DNS, containers, logs.
   - DB error: check MariaDB health.
   - Certificate warning: expected.

### Example outline

```markdown
# User Documentation

## 1. Services provided
## 2. Starting the stack
## 3. Stopping the stack
## 4. Accessing the website
## 5. Accessing the administration panel
## 6. Credentials
## 7. Checking service health
## 8. Common operations
## 9. Troubleshooting
## 10. Bonus services
```

### USER_DOC checklist

- [ ] Clear, simple language.
- [ ] Start/stop commands.
- [ ] Website and admin URLs.
- [ ] Credentials location (no actual passwords).
- [ ] Health-check commands.
- [ ] Destructive actions clearly marked.
- [ ] English.

---

## `DEV_DOC.md`

Audience: a developer who must rebuild the project from scratch.

### Required content

1. **Prerequisites**
   - VM, Docker Engine, Compose plugin, `make`, Git.
   - Architecture notes (AMD64/ARM64) if relevant.
2. **Environment setup from scratch**
   - Clone the repository.
   - Create `.env` from `.env.example`.
   - Create `secrets/*.txt` (commands, no real values).
   - Create `/home/<login>/data/{mariadb,wordpress}`.
   - `/etc/hosts` entry.
3. **Build and launch**
   - `make` / `make build` / `make up`.
   - What the Makefile does.
   - Compose file path.
4. **Container management commands**
   - `ps`, `logs`, `exec`, `restart`, `stop`, `down`.
   - `docker compose config`.
   - `docker compose build --no-cache`.
5. **Volume and data management**
   - `docker volume ls/inspect`.
   - Host paths.
   - Backup/restore.
   - Difference between `down` and `down -v`.
6. **Where the data is stored and how it persists**
   - `db_data` → `/var/lib/mysql` → `/home/<login>/data/mariadb`.
   - `wp_data` → `/var/www/html` → `/home/<login>/data/wordpress`.
   - First-boot initialization vs restart behavior.
7. **Service architecture**
   - Diagram.
   - Ports (only 443 public).
   - Network and DNS.
   - Startup order and healthchecks.
8. **Secrets and configuration**
   - `.env` vs secrets.
   - How entrypoints read secrets.
   - Rotation.
9. **Troubleshooting / debugging**
   - Logs, exec, `nginx -t`, `wp` commands, DB ping.
   - Clean reset (destructive warning).
10. **Bonus services**
    - How to build/run them.
    - Ports/proxying.
    - Why they exist.

### Example outline

```markdown
# Developer Documentation

## 1. Prerequisites
## 2. Repository layout
## 3. Initial setup
## 4. Build and run
## 5. Makefile targets
## 6. Container commands
## 7. Volumes and persistence
## 8. Architecture and ports
## 9. Configuration and secrets
## 10. Debugging
## 11. Bonus services
## 12. Clean reset
```

### DEV_DOC checklist

- [ ] A stranger can rebuild from scratch.
- [ ] No real secrets.
- [ ] All commands tested.
- [ ] Data paths and persistence explained.
- [ ] Destructive commands marked.
- [ ] Architecture diagram included.
- [ ] English.

---

## Consistency checklist for all three files

- [ ] Same domain everywhere: `<login>.42.fr`.
- [ ] Same login everywhere.
- [ ] Same service names.
- [ ] Same volume names and host paths.
- [ ] Same Makefile targets.
- [ ] Same bonus description.
- [ ] No contradictions between README, USER_DOC, DEV_DOC, and the actual code.
- [ ] No secrets.
- [ ] English.

---

## Suggested final repository check

```bash
# Required root files
ls -l README.md USER_DOC.md DEV_DOC.md Makefile

# Required first line
head -n 1 README.md

# No secrets tracked
git ls-files | grep -E '(\.env$|secrets/|\.key$|\.pem$)' && echo "LEAK" || echo "CLEAN"

# Compose valid
docker compose -f srcs/docker-compose.yml config >/dev/null && echo "COMPOSE OK"

# Full run
make fclean && make
```

If `make fclean` is destructive, do this only when you have a backup or are ready to
reinstall. At minimum, test `make down && make` without `-v`.
