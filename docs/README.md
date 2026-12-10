# Inception — Working Documentation

This folder is your **build guide, study guide, and defense preparation** for the 42
*Inception* project. It explains *what* to build, *why* each piece exists, and *how to
verify* it — without writing the implementation for you.

> **You write the code.** The documents describe contracts, decisions, commands, and
> acceptance tests. Use the outlines as a checklist, not as copy-paste source files.

---

## Reading order

| # | Document | What it gives you |
| :-: | :--- | :--- |
| 1 | [00-overview.md](00-overview.md) | Project goals, mandatory checklist, hard rules, definition of done |
| 2 | [01-architecture.md](01-architecture.md) | Containers, network, volumes, ports, request flow, startup order |
| 3 | [02-project-structure.md](02-project-structure.md) | Canonical tree, every file's purpose, naming rules |
| 4 | [03-docker-concepts.md](03-docker-concepts.md) | The four comparisons the README must contain + PID 1, layers, restart policies |
| 5 | [04-build-roadmap.md](04-build-roadmap.md) | Phased implementation plan with acceptance tests after every phase |
| 6 | [05-secrets-and-env.md](05-secrets-and-env.md) | What goes in `.env`, what goes in Docker secrets, how services read them |
| 7 | [06-nginx-tls.md](06-nginx-tls.md) | NGINX + TLS 1.2/1.3 contract, certificates, FastCGI, verification |
| 8 | [07-wordpress-php-fpm.md](07-wordpress-php-fpm.md) | WordPress + php-fpm build/runtime contract, wp-cli, users, permissions |
| 9 | [08-mariadb.md](08-mariadb.md) | MariaDB initialization, users, grants, volume, healthchecks |
| 10 | [09-bonus-services.md](09-bonus-services.md) | Bonus catalog, **recommended service of choice**, justifications, port plan |
| 11 | [10-typescript-web.md](10-typescript-web.md) | TypeScript learning path, static site and status API structure |
| 12 | [11-testing-and-defense.md](11-testing-and-defense.md) | Full validation checklist and 30+ defense questions with answers |
| 13 | [12-troubleshooting.md](12-troubleshooting.md) | Symptom → cause → fix for the failures you will actually hit |
| 14 | [13-final-deliverables.md](13-final-deliverables.md) | Outlines for the required root `README.md`, `USER_DOC.md`, `DEV_DOC.md` |
| 15 | [14-vagrant.md](14-vagrant.md) | Multi-architecture Vagrant VM on Fedora/Ubuntu (AMD64 + ARM64) |
| 16 | [15-vagrant-virtualbox.md](15-vagrant-virtualbox.md) | Ubuntu + VirtualBox VM without sudo, stored on sgoinfre |

---

## The one-paragraph summary

Build a small web infrastructure on a virtual machine using **Docker Compose**:
**NGINX** terminates TLS on port `443`, **WordPress + php-fpm** runs the site,
**MariaDB** stores the data. WordPress files and the database live in two **named
volumes** backed by `/home/<login>/data`, and all containers talk over a dedicated
**Docker network**. Every image is built from your own Dockerfile on Alpine or Debian.
Then add optional bonuses — the recommended one is a small **TypeScript monitoring /
status dashboard** that watches the mandatory services.

---

## Placeholders used in these docs

| Placeholder | Replace with | Example |
| :--- | :--- | :--- |
| `<login>` | Your 42 login (also your VM username) | `agalvan-` |
| `<login>.42.fr` | Your local domain | `agalvan-.42.fr` |
| `/home/<login>/data` | Host data directory (on the machine running Docker) | `/home/agalvan-/data` |
| `<VM_IP>` | IP of the Linux VM running Docker | `192.168.121.60` |

> The example login `agalvan-` ends with a hyphen. Quote it in shell commands
> (`INCEPTION_LOGIN='agalvan-'`) so the trailing hyphen is unambiguous. The
> resulting domain is `agalvan-.42.fr`.

---

## Status legend

- **MANDATORY** — required to pass.
- **REQUIRED DOC** — required file at the repository root.
- **BONUS** — only evaluated if the mandatory part is perfect.
- **RECOMMENDED** — my suggestion, not a subject requirement.

---

## Quick sanity checklist (print this)

```text
[ ] VM created, Docker + Compose installed, user in docker group
[ ] /etc/hosts maps <login>.42.fr -> <VM_IP>
[ ] srcs/.env exists, gitignored, no passwords
[ ] secrets/*.txt exist, gitignored, correct permissions
[ ] docker-compose.yml defines 3 services + 1 network + 2 named volumes
[ ] Every service has build: + image: + restart: + networks:
[ ] NGINX publishes ONLY 443, TLSv1.2/1.3 only
[ ] WordPress container has php-fpm and NO nginx
[ ] MariaDB container has NO nginx
[ ] DB + WordPress named volumes store data in /home/<login>/data
[ ] WordPress has 2 users; admin login does not contain admin/administrator
[ ] Makefile at root builds and starts everything
[ ] Restart-on-crash works
[ ] Credentials cannot be found in git
[ ] README.md, USER_DOC.md, DEV_DOC.md written at root
[ ] Bonus: service of choice built with its own Dockerfile and justified
```
