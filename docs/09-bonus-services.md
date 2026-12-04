# 09 — Bonus Services and Recommendations

Bonuses are **only evaluated if the mandatory part is perfect**. Do not start any bonus
until every checklist item in [11-testing-and-defense.md](11-testing-and-defense.md)
passes. A broken bonus does not compensate for a broken mandatory requirement.

This document ranks the options, recommends one "service of your choice", and gives you
the justification you will need during the defense.

---

## Recommendation summary

| Priority | Bonus | Effort | Risk | Why |
| :---: | :--- | :---: | :---: | :--- |
| 1 | **Redis object cache** | Medium | Low | High performance value, small code surface |
| 2 | **Adminer** | Low | Low | Useful DB UI, quick to demo |
| 3 | **TypeScript status dashboard** (service of choice) | Medium | Medium | Best learning value + strong defense story |
| 4 | **TypeScript static showcase** | Medium | Low | Satisfies the static-site bonus, reinforces TS |
| 5 | **FTP server** | Medium | Medium | Classic 42 bonus, but security-sensitive |
| — | Backups / Vault / Prometheus / fail2ban | High | High | Only if you have spare days and can defend the complexity |

**My recommendation:** implement **Adminer** (fast, safe, useful) and **Redis** (high
impact), then choose the **TypeScript status dashboard** as your "service of your choice".
Add the **TypeScript static showcase** only if the first three are stable.

Why this combination:

- Adminer gives you an easy, visible bonus and a useful administration tool.
- Redis is the most valuable listed bonus for WordPress performance.
- The status dashboard is genuinely useful, demonstrates observability, and teaches you
  TypeScript in a meaningful way (not just a static page).
- The static showcase is a separate, low-risk bonus if time remains.

---

## The recommended "service of your choice": TypeScript status dashboard

### What it is

A small Node.js + TypeScript service, in its own container, that periodically checks the
health of the mandatory stack and exposes:

- a JSON endpoint (`/api/status`) with per-service status, latency, and timestamp;
- a small web page that displays the status in real time;
- optional: a simple history/uptime counter in memory or in Redis.

It performs **read-only probes**:

| Target | Probe |
| :--- | :--- |
| `mariadb` | TCP connect to `mariadb:3306` (no credentials needed) |
| `wordpress` | TCP connect to `wordpress:9000` |
| `nginx` | HTTPS GET to `https://nginx/` with certificate verification disabled |
| `redis` (if present) | TCP connect to `redis:6379` |

No database credentials, no write access, no Docker socket.

### Why this is a good choice

1. **Operational value.** The mandatory stack has `restart: always`; monitoring proves
   whether the services are actually available, not just whether the container is running.
2. **It exercises the architecture.** It reaches every container by Docker DNS, proving the
   network works, and it goes through NGINX, proving TLS and routing work.
3. **It is small and safe.** A few hundred lines of TypeScript, no privileged access, no
   Docker socket, no database credentials.
4. **It teaches TypeScript properly.** HTTP server, async/await, typed responses, timeouts,
   error handling, build pipeline, Docker multi-stage build.
5. **It has a clear defense story.** You can explain what it monitors, why, how it is
   secured, and what it proves about the stack.

### Why not a ready-made monitoring image?

The subject forbids pulling ready-made application images and requires a Dockerfile per
service. Building Uptime Kuma from source is possible but heavy (Node build, database,
large image) and adds risk for little extra credit. A custom dashboard is smaller,
fully understood, and easier to defend.

### Why not Adminer or FTP as the "service of choice"?

They are already in the official bonus list, so they are not "a service of your choice".
You can still implement them as additional bonuses. The status dashboard is outside the
list, which is exactly what the subject asks for.

### Why not Portainer?

Portainer mounts the Docker socket. A compromised web UI would effectively give root
control over the host's Docker daemon. That is a poor security trade-off in a project
whose main theme is isolation. If you want container management, explain why you rejected
Portainer and chose a read-only status dashboard instead.

### Architecture

```text
Browser --443--> nginx --/status/--> status:3000
                                     |
                                     +-- TCP --> mariadb:3306
                                     +-- TCP --> wordpress:9000
                                     +-- HTTPS (self-signed) --> nginx:443
                                     +-- TCP --> redis:6379 (optional)
```

- The status container is on the `inception` network.
- It publishes **no host port**; NGINX proxies `/status/` to `status:3000`.
- If you prefer a separate port, publish `3000:3000` only for the bonus and explain the
  trade-off. Proxying through 443 is safer and keeps the "only 443 public" property.

### API contract (you write the code)

| Method | Path | Response |
| :--- | :--- | :--- |
| `GET` | `/api/status` | `{ "checkedAt": "...", "services": [{ "name": "mariadb", "up": true, "latencyMs": 3 }, ...] }` |
| `GET` | `/api/health` | `{ "status": "ok" }` (for Docker healthcheck) |
| `GET` | `/` | Static status page |

Rules:

- Every probe has a timeout (e.g. 2 seconds) and a try/catch.
- A failing probe returns `up: false` and an error code, not a crash.
- Cache the last result for a few seconds; do not probe on every browser request.
- Never return secrets or stack traces to the client.
- Bind to `0.0.0.0:3000` inside the container.

### Dockerfile contract

- Own Dockerfile, own service, own container.
- Base: Alpine or Debian, pinned; install Node.js/npm from the distribution packages if
  you want to avoid a ready-made `node` image. A multi-stage build is fine.
- Build TypeScript (`npm ci && npm run build`), then run the compiled JavaScript.
- Non-root user for the runtime process if practical.
- Healthcheck hitting `/api/health`.
- No secrets in the image.

### Defense script (60 seconds)

> "I added a status dashboard as the service of my choice. It is a TypeScript service in
> its own container. Every ten seconds it probes MariaDB, php-fpm and NGINX over the
> Docker network, and it exposes the result as JSON and as a small web page. It has no
> database credentials and no Docker socket, and it publishes no host port: NGINX proxies
> `/status/` to it over the existing TLS entry point. I chose it because the mandatory
> stack already restarts containers automatically, but restarting is not the same as being
> available. The dashboard gives real operational visibility, and it also proves that
> service discovery, the internal network, and the NGINX proxy work. I rejected Portainer
> because mounting the Docker socket would give a web UI root-equivalent control over the
> host."

---

## Bonus 1 — Redis object cache

### What it is

A Redis container used by WordPress as an object cache. WordPress stores expensive query
results and transients in memory instead of hitting MariaDB on every request.

### Why it is valuable

- Clear performance improvement on repeated page loads.
- Small, well-understood service.
- Demonstrates adding a new container, network attachment, and PHP extension without
  breaking the architecture.

### Implementation outline

1. `bonus/redis/Dockerfile` from Alpine/Debian with `redis` and a pinned config.
2. `redis` service on `inception`, **no host port**.
3. Optional named volume if you want cache persistence; Redis cache can be ephemeral, so
   a volume is not required. Explain the choice.
4. Install the PHP Redis extension in the WordPress image (`phpredis` / `php-redis`).
5. Install a WordPress object-cache plugin (for example Redis Object Cache) **or** provide
   `wp-content/object-cache.php` via wp-cli. Installing a plugin from the admin UI is
   acceptable for the demo; document it.
6. Add `WP_REDIS_HOST=redis`, `WP_REDIS_PORT=6379`, and a key prefix/salt in
   `wp-config.php`.
7. Enable the cache and verify with the plugin's status or `redis-cli ping`.

### Verification

```bash
docker compose exec redis redis-cli ping          # PONG
docker compose exec wordpress php -m | grep -i redis
docker compose exec wordpress wp redis status --allow-root --path=/var/www/html
```

### Defense points

- Redis is internal-only; no host port.
- Cache is not the source of truth; MariaDB still owns the data.
- If Redis dies, WordPress should fall back gracefully (object cache plugin behavior).
- A volume is optional because the cache can be rebuilt; explain your choice.

### Risks

- Missing PHP extension → plugin cannot connect.
- Wrong host/port → cache silently disabled.
- A stale object cache after a database restore can show old data; flush it if needed.

---

## Bonus 2 — Adminer

### What it is

A single-file PHP database administration tool. It gives you a web UI to inspect
MariaDB without exposing port 3306.

### Why it is valuable

- Fast to build, easy to demo.
- Useful for the evaluation: show the WordPress tables directly.
- Reinforces the "database is internal" model: the UI connects over the Docker network.

### Implementation outline

1. `bonus/adminer/Dockerfile` from Alpine/Debian with PHP and the required extensions.
2. Download `adminer.php` from the official release at build time (not a Docker image).
3. Serve it with PHP's built-in server (`php -S 0.0.0.0:8080 adminer.php`) in the
   foreground, or with a small php-fpm + web server setup. For a bonus, the built-in
   server is acceptable; document that it is not production-grade.
4. Attach to `inception`, **no direct DB port**.
5. Access options:
   - Proxy `/adminer/` through NGINX to `adminer:8080`; Adminer's path handling can be
     finicky, test it.
   - Or publish `8080:8080` for the bonus and explain the extra port.
   - Or use a subdomain `adminer.<login>.42.fr` via an NGINX `server` block on 443; add
     the hosts entry. This keeps only 443 public.
6. Log in with `${MYSQL_USER}` / DB password, server `mariadb`, database
   `${MYSQL_DATABASE}`.

### Verification

```bash
curl -k -I https://<login>.42.fr/adminer/     # if proxied
# or
curl -I http://<VM_IP>:8080/                  # if published
```

### Defense points

- Adminer connects over the internal network; MariaDB remains unpublished.
- It is an administrative tool; in production you would restrict or remove it.
- If proxied, it inherits TLS from NGINX.

### Risks

- Exposing a DB admin UI publicly is dangerous; keep it internal, behind auth, or remove
  it after the demo.
- Built-in PHP server is for development, not production; say so.

---

## Bonus 3 — TypeScript static showcase

### What it is

A static website (portfolio, project presentation, resume) built with TypeScript and a
static site generator/bundler, served by NGINX. It is not PHP, so it satisfies the
"static website in a language other than PHP" bonus.

### Why it is valuable

- Directly matches the bonus wording.
- Teaches TypeScript in a low-risk, frontend-focused way.
- No new runtime service if served by the existing NGINX.

### Implementation outline

1. Build the site with **Vite + TypeScript** (recommended) or Astro.
2. `npm run build` produces `dist/` with static HTML/CSS/JS.
3. Serve it either:
   - from the existing `nginx` container under `/showcase/` (copy `dist` into the image or
     a volume; add a `location /showcase/` block), or
   - from a separate static-server container with its own Dockerfile and a bonus port.
4. If using client-side routing, add a fallback to `index.html` for the showcase path.
5. Do not put secrets in the frontend; everything is public.

See [10-typescript-web.md](10-typescript-web.md) for the structure and learning path.

### Defense points

- The mandatory WordPress site remains the main app; the showcase is an additional static
  site.
- No PHP, no server-side runtime if served statically.
- Built with TypeScript, demonstrating type safety and a modern build pipeline.
- If served by the existing NGINX, it adds no public port and no new attack surface.

### Risks

- Do not accidentally replace the WordPress site at `/`.
- If you use a separate container, make sure it does not publish a port that conflicts
  with 443.

---

## Bonus 4 — FTP server

### What it is

An FTP server (vsftpd or similar) pointing at the WordPress volume, so you can manage
files with an FTP client.

### Why it is valuable

- Classic 42 bonus.
- Demonstrates a second data-access path to the same volume.
- Useful for uploading themes/plugins without wp-cli.

### Implementation outline

1. `bonus/ftp/Dockerfile` from Alpine/Debian with `vsftpd` (or `proftpd`).
2. Configure a dedicated FTP user, chroot to `/var/www/html`, write permissions matching
   php-fpm.
3. Mount `wp_data` into the container.
4. Passive mode: publish a port range (e.g. `21000-21010`) and set
   `pasv_address`/`pasv_min_port`/`pasv_max_port` correctly. This is the part that usually
   fails behind NAT.
5. Use a secret for the FTP password.
6. Do not use anonymous access; do not use plain FTP over the internet. For a local VM it
   is acceptable, but say why it is not production-safe.

### Verification

```bash
ftp <VM_IP> 21
# or
curl -v ftp://<user>:<password>@<VM_IP>/
```

### Defense points

- FTP is plaintext; in production you would use SFTP/FTPS. For a local evaluation it is a
  deliberate, documented trade-off.
- The FTP user is chrooted to the WordPress directory and has the minimum permissions
  needed.
- The password is a Docker secret, not an image layer.

### Risks

- Passive ports and firewall/NAT are the most common failure.
- Wrong ownership breaks WordPress writes.
- Exposing FTP publicly is a security risk; keep it local and justify it.

---

## Other bonus ideas (only if you have spare time)

| Idea | Value | Effort | Risk | Verdict |
| :--- | :--- | :---: | :---: | :--- |
| Automated MariaDB backups + restore test | High | Medium | Medium | Good if you actually test restore |
| Vault for secrets | High thematic value | High | High | Impressive but heavy; only with experience |
| Prometheus + Grafana | High observability | High | High | Overkill next to the TS dashboard |
| Dozzle (log viewer) | Medium | Low | Low | Nice, but another web UI |
| fail2ban / CrowdSec | Medium security | Medium | Medium | Hard to demonstrate in a local VM |
| Watchtower auto-updates | Low | Low | High | Risky; can break the stack mid-defense |
| Portainer | Medium | Low | High | Docker socket = root-equivalent; avoid |
| Uptime Kuma | High | Medium/High | Medium | Ready-made image ban; building from source is heavy |

---

## Port and exposure plan

Recommended, keeping only 443 public:

| Service | Host port | Internal port | Access |
| :--- | :---: | :---: | :--- |
| `nginx` | `443` | `443` | Public HTTPS |
| `status` (bonus) | none | `3000` | `https://<login>.42.fr/status/` via NGINX |
| `adminer` (bonus) | none (preferred) | `8080` | `https://adminer.<login>.42.fr/` via NGINX, or `/adminer/` |
| `redis` (bonus) | none | `6379` | Internal only |
| `ftp` (bonus) | `21` + passive range | `21` | Only if you choose FTP |
| `mariadb` | **none** | `3306` | Internal only |
| `wordpress` | **none** | `9000` | Internal only |

If you publish bonus ports, open only what you need, document the reason, and mention the
trade-off during the defense.

---

## Implementation order

1. Freeze the mandatory stack: tag a working commit.
2. Add Redis: build, attach, install PHP extension + plugin, verify, commit.
3. Add Adminer: build, proxy or publish, verify, commit.
4. Add the status dashboard: build, proxy, verify, commit.
5. Add the static showcase: build, serve under `/showcase/`, verify, commit.
6. Re-run the full mandatory checklist after **every** bonus.

Use a separate Git branch or commit per bonus so you can revert quickly if one breaks the
stack before the defense.

---

## Defense checklist for bonuses

- [ ] Each bonus service has its own Dockerfile and its own container.
- [ ] Each bonus service has an image name matching its service.
- [ ] No bonus service uses `latest` or a ready-made application image.
- [ ] Bonus HTTP services are internal-only or proxied through NGINX on 443.
- [ ] Bonus data (if any) uses a named volume.
- [ ] Passwords for bonus services are Docker secrets.
- [ ] The mandatory stack still passes every test.
- [ ] You can justify the service of choice in 60 seconds.
- [ ] You can explain what you would do differently in production.
