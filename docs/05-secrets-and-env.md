# 05 — Secrets and Environment Variables

The subject requires **environment variables** and a **`.env` file**, and strongly
recommends **Docker secrets** for confidential values. Any credential committed to Git
fails the project. This document defines exactly what goes where.

---

## The rule in one sentence

> Non-sensitive configuration goes in `srcs/.env`; every password, key, token, and salt
> goes in a file under `secrets/` and is read at runtime from `/run/secrets/`.

---

## What is what

| Mechanism | Where it lives | Committed? | Visible in `docker inspect`? | Use for |
| :--- | :--- | :---: | :---: | :--- |
| `srcs/.env` | Repo working tree | **No** | Only if passed via `environment`/`env_file` | Domain, DB name, usernames, titles, emails |
| `srcs/.env.example` | Repo | Yes | N/A | Documentation of required keys, placeholders |
| Compose `secrets:` | `secrets/*.txt` | **No** | No value | Passwords, salts, keys |
| Image `ENV`/`ARG` | Dockerfile | Yes | Yes | Non-sensitive build defaults only |
| Bind-mounted config | `srcs/requirements/.../conf` | Yes | N/A | `nginx.conf`, `my.cnf`, `php.ini` |

---

## Variables to define

### Non-secret values (`srcs/.env`)

| Variable | Example | Used by | Notes |
| :--- | :--- | :--- | :--- |
| `DOMAIN_NAME` | `agalvan-.42.fr` | nginx, wordpress | Must match certificate SAN and WordPress URL |
| `MYSQL_DATABASE` | `wordpress` | mariadb, wordpress | Database name |
| `MYSQL_USER` | `wp_app` | mariadb, wordpress | Application DB user (not root) |
| `WP_TITLE` | `Inception` | wordpress | Site title |
| `WP_ADMIN_USER` | `site_owner` | wordpress | Must not contain `admin`/`administrator` |
| `WP_ADMIN_EMAIL` | `you@student.42.fr` | wordpress | Admin email |
| `WP_SECOND_USER` | `editor42` | wordpress | Second WordPress user |
| `WP_SECOND_EMAIL` | `editor@student.42.fr` | wordpress | Second user email |
| `WP_SECOND_ROLE` | `author` | wordpress | `author`, `editor`, etc. |
| `TZ` | `Europe/Madrid` | all | Optional, helps logs |

Do **not** put `MYSQL_ROOT_PASSWORD`, `MYSQL_PASSWORD`, `WP_ADMIN_PASSWORD`, or salts in
this file.

### Secret files (`secrets/`)

| File | Content | Read by |
| :--- | :--- | :--- |
| `db_root_password.txt` | MariaDB root password | MariaDB entrypoint |
| `db_password.txt` | Application DB user password | MariaDB entrypoint, WordPress entrypoint |
| `wp_admin_password.txt` | WordPress administrator password | WordPress entrypoint |
| `wp_user_password.txt` | Second WordPress user password | WordPress entrypoint |
| `wp_salts.txt` | WordPress authentication salts (optional) | WordPress entrypoint |
| `credentials.txt` | Human-readable summary for the evaluator (optional) | Nobody automatically |

> `credentials.txt` is mentioned in the subject's example. If you create it, it must be
> **gitignored**. It is convenient for the defense to have the credentials in one local
> file, but it is also the easiest file to leak accidentally. Prefer keeping it outside
> the repository (for example `~/inception-credentials.txt`) or ignore it explicitly.

---

## Generating values

### Passwords

Use a cryptographically secure generator with enough entropy. Avoid `password123`.

```bash
mkdir -p secrets
umask 077
openssl rand -base64 32 | tr -d '\n' > secrets/db_root_password.txt
openssl rand -base64 32 | tr -d '\n' > secrets/db_password.txt
openssl rand -base64 24 | tr -d '\n' > secrets/wp_admin_password.txt
openssl rand -base64 24 | tr -d '\n' > secrets/wp_user_password.txt
chmod 600 secrets/*.txt
```

Notes:

- No trailing newline is convenient for `cat` into a variable, but some tools expect a
  newline. Be consistent in your entrypoints (strip whitespace when reading).
- `umask 077` prevents other local users from reading the files while they are created.
- Docker secrets are mounted read-only; the container user must be able to read them. If
  the process runs as a non-root user and the secret is `0400 root`, it cannot. Either
  keep the secret readable by the service user (`0400` owned by that UID) or read it in
  the entrypoint while still root and pass it to the daemon via a config file with tight
  permissions. Document your choice.

### WordPress salts

WordPress uses eight keys (``AUTH_KEY``, ``SECURE_AUTH_KEY``, ``LOGGED_IN_KEY``,
``NONCE_KEY``, ``AUTH_SALT``, ``SECURE_AUTH_SALT``, ``LOGGED_IN_SALT``, ``NONCE_SALT``).
You can generate them with:

```bash
curl -s https://api.wordpress.org/secret-key/1.1/salt/
```

Store the output in `secrets/wp_salts.txt`, or let `wp config create` generate them on
first boot and persist `wp-config.php` in the volume. If you generate once and store them,
rotating them logs everyone out — that is expected.

### `.env` creation

```bash
cp srcs/.env.example srcs/.env
# edit srcs/.env with your login, domain, usernames, emails
chmod 600 srcs/.env
```

---

## Wiring secrets in `docker-compose.yml`

### Top-level definitions

```yaml
# Shape only — you write the final file.
secrets:
  db_root_password:
    file: ../secrets/db_root_password.txt
  db_password:
    file: ../secrets/db_password.txt
  wp_admin_password:
    file: ../secrets/wp_admin_password.txt
  wp_user_password:
    file: ../secrets/wp_user_password.txt
  wp_salts:
    file: ../secrets/wp_salts.txt
```

Paths are relative to the Compose file. If the file is at `srcs/docker-compose.yml`, the
secrets are at `../secrets/`.

### Service attachment

```yaml
services:
  mariadb:
    secrets:
      - db_root_password
      - db_password

  wordpress:
    secrets:
      - db_password
      - wp_admin_password
      - wp_user_password
      - wp_salts
```

Attach only the secrets the service needs. The database does not need WordPress admin
passwords; WordPress does not need the MariaDB root password. Least privilege is easy to
explain and looks professional.

### Reading a secret in an entrypoint

The file appears at `/run/secrets/<name>`. Typical pattern:

```sh
# Pseudocode — adapt to your scripts.
DB_PASSWORD="$(cat /run/secrets/db_password)"
export DB_PASSWORD
# use it to create a user, write wp-config.php, etc.
# then unset it before exec if the daemon does not need it
unset DB_PASSWORD
exec "$@"
```

Avoid:

- `echo`ing secrets into logs.
- Passing them as command-line arguments (visible in `ps`).
- Writing them into an image layer.
- Leaving them in world-readable files.

---

## Wiring non-secret variables

### Option A — explicit `environment:` (recommended)

```yaml
services:
  wordpress:
    environment:
      DOMAIN_NAME: ${DOMAIN_NAME}
      WORDPRESS_DB_HOST: mariadb:3306
      WORDPRESS_DB_NAME: ${MYSQL_DATABASE}
      WORDPRESS_DB_USER: ${MYSQL_USER}
```

Advantages: auditable, only what is needed, no accidental leakage of unrelated variables.

### Option B — `env_file:`

```yaml
services:
  wordpress:
    env_file:
      - .env
```

Convenient but injects everything in `.env` into the container. Fine for a small project,
but explicit is better for the defense.

### Compose interpolation

`${DOMAIN_NAME}` in the Compose file is resolved from `srcs/.env` automatically (the file
next to the Compose file) or from the shell environment. This is **not** the same as
passing the variable into the container. If you use `${VAR}` in `environment:`, it is both
interpolated and passed. If you use it only in `build.args`, it is a build argument.

---

## `.env.example`

Commit a template that documents every required non-secret variable:

```dotenv
# Copy to .env and fill in. Do NOT put passwords here.
DOMAIN_NAME=<login>.42.fr
MYSQL_DATABASE=wordpress
MYSQL_USER=wp_app
WP_TITLE=Inception
WP_ADMIN_USER=site_owner
WP_ADMIN_EMAIL=you@student.42.fr
WP_SECOND_USER=editor42
WP_SECOND_EMAIL=editor@student.42.fr
WP_SECOND_ROLE=author
TZ=Europe/Madrid
```

Also document the secret files in `README.md` / `DEV_DOC.md` without showing values.

---

## Git hygiene

`.gitignore` must contain at least:

```gitignore
srcs/.env
secrets/*
!secrets/.gitkeep
!secrets/*.example
*.key
*.pem
```

If you want to commit examples, use `secrets/db_password.txt.example` and never real
values. A `.gitkeep` keeps the directory in Git without committing contents.

### Verification before every commit

```bash
git status --short
git diff --cached --name-only | grep -E '(\.env$|secrets/|\.key$|\.pem$)' && echo "STOP"
git grep -nE '(password|passwd|secret|token)' -- ':!docs' ':!*.example' | head
```

### If you already committed a secret

1. Rotate the secret immediately (generate a new one).
2. Remove it from the working tree.
3. Rewrite history only if necessary (`git filter-repo`), and coordinate with any remote.
4. Force-push only if you understand the consequences.

For a 42 project, the safest path is: never commit it in the first place, and rotate if
you do.

---

## Secrets vs environment variables — defense answer

**Question:** "Why did you use Docker secrets instead of environment variables for
passwords?"

**Answer:** "Environment variables are visible in `docker inspect`, in the Compose model,
and in `/proc/<pid>/environ`. Docker secrets are mounted as read-only files under
`/run/secrets` at runtime, so they never enter an image layer and are not exposed by
inspection. I keep non-sensitive configuration in `.env` because the subject requires it,
and I keep every password in a secret. Each service only receives the secrets it needs."

**Follow-up:** "Docker secrets in plain Compose are just files, not encrypted."
**Answer:** "Correct. In a single-host Compose setup the security benefit is separation
from the image and from environment dumps, plus the ability to control file permissions.
For stronger guarantees you would use Swarm secrets or an external manager such as Vault.
For this project, the goal is to avoid credentials in Git and in image layers."

---

## Common mistakes

| Mistake | Consequence | Fix |
| :--- | :--- | :--- |
| Password in `docker-compose.yml` | Visible in Git and `docker inspect` | Move to `secrets/` |
| Password in `Dockerfile` via `ARG`/`ENV` | Persists in image history | Remove, rebuild, read from secret |
| `.env` committed | Immediate risk of project failure | Gitignore, rotate, remove from history |
| Secret file missing | `docker compose config` fails | Create the file, document it |
| Secret unreadable by container user | Entrypoint fails with "Permission denied" | Fix ownership/mode or read as root |
| `echo "$PASSWORD"` in entrypoint | Leaks into logs | Remove debug output |
| Using `.env` for passwords because "it's local" | Still visible and easy to leak | Use secrets |

---

## Minimal checklist

- [ ] `srcs/.env` exists, is gitignored, contains no passwords.
- [ ] `srcs/.env.example` is committed and documents every key.
- [ ] Every password is in `secrets/*.txt`, gitignored, mode `600`.
- [ ] Compose attaches only the needed secrets to each service.
- [ ] Entrypoints read secrets from `/run/secrets/` and do not log them.
- [ ] `git ls-files` shows no secret, `.env`, key, or certificate.
- [ ] You can explain secrets vs env vars in under 45 seconds.
