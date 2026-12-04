# 11 — Testing and Defense Preparation

Run this checklist on a **clean state** before the defense. Test from the machine that
will be used during the evaluation, not only from inside the VM.

---

## 0. Pre-flight

```bash
pwd                              # repository root
git status --short               # know what is uncommitted
docker --version
docker compose version
docker compose -f srcs/docker-compose.yml config >/dev/null && echo "COMPOSE OK"
```

- [ ] You know the VM IP and the domain mapping.
- [ ] Docker works without `sudo`.
- [ ] The Compose file is the one the Makefile uses.
- [ ] You have a local copy of the credentials (outside Git) for the demo.

---

## 1. Clean build

```bash
make fclean        # only if it is safe and you intend to wipe data
make
docker compose -f srcs/docker-compose.yml ps
```

Expected: three containers `Up` (healthy), no restart loop.

- [ ] `make` completes without manual steps.
- [ ] All containers are healthy.
- [ ] No error in the logs in the first minute.

```bash
docker compose -f srcs/docker-compose.yml logs --tail=50
```

---

## 2. Image and service rules

```bash
docker compose -f srcs/docker-compose.yml images
docker images | grep -E 'nginx|wordpress|mariadb'
```

- [ ] Each service has an image whose name matches the service.
- [ ] No image is tagged `latest`.
- [ ] Images were built locally (not pulled from Docker Hub).

```bash
docker compose -f srcs/docker-compose.yml config | grep -nE 'latest|network_mode|links|image:'
```

- [ ] No `latest`.
- [ ] No `network_mode: host`.
- [ ] No `links`.
- [ ] Only `nginx` has `ports`.

---

## 3. Network

```bash
docker network ls | grep inception
docker network inspect <project>_inception
docker compose -f srcs/docker-compose.yml exec nginx getent hosts wordpress
docker compose -f srcs/docker-compose.yml exec nginx getent hosts mariadb
docker compose -f srcs/docker-compose.yml exec wordpress getent hosts mariadb
```

- [ ] All three containers are on the same user-defined network.
- [ ] Service names resolve inside the network.
- [ ] Only `nginx` publishes a host port.
- [ ] No container uses host networking.

```bash
# From the host: only 443 should be open (plus SSH if the VM exposes it)
nmap -p 1-10000 <VM_IP>
ss -lntp | grep -E ':443|:80|:3306|:9000'
```

- [ ] `443` open.
- [ ] `80`, `3306`, `9000` closed on the host.
- [ ] No unexpected published port.

---

## 4. TLS

```bash
curl -k -I https://<login>.42.fr
openssl s_client -connect <login>.42.fr:443 -servername <login>.42.fr </dev/null 2>/dev/null \
  | grep -E 'Protocol|Cipher|Verify return code'
openssl s_client -tls1_1 -connect <login>.42.fr:443 </dev/null
openssl x509 -in /path/to/nginx.crt -noout -text | grep -A1 'Subject Alternative Name'
nmap --script ssl-enum-ciphers -p 443 <VM_IP>
```

- [ ] HTTPS works (self-signed warning expected with a browser).
- [ ] Protocol is TLSv1.2 or TLSv1.3.
- [ ] TLS 1.1 fails.
- [ ] Certificate SAN matches `<login>.42.fr`.
- [ ] No HTTP listener on port 80.

```bash
docker compose -f srcs/docker-compose.yml exec nginx nginx -t
```

- [ ] Configuration syntax is valid.

---

## 5. WordPress

```bash
curl -k https://<login>.42.fr | head
curl -k -I https://<login>.42.fr/wp-admin/
docker compose -f srcs/docker-compose.yml exec wordpress wp core is-installed --allow-root --path=/var/www/html && echo INSTALLED
docker compose -f srcs/docker-compose.yml exec wordpress wp user list --allow-root --path=/var/www/html
docker compose -f srcs/docker-compose.yml exec wordpress wp option get siteurl --allow-root --path=/var/www/html
docker compose -f srcs/docker-compose.yml exec wordpress wp db check --allow-root --path=/var/www/html
```

- [ ] Home page loads over HTTPS.
- [ ] `/wp-admin/` reaches the login page.
- [ ] `wp core is-installed` succeeds.
- [ ] Exactly the intended users exist; one is an administrator.
- [ ] The admin login contains no `admin`/`administrator` substring.
- [ ] `siteurl` and `home` are `https://<login>.42.fr`.
- [ ] Database check passes.

```bash
docker compose -f srcs/docker-compose.yml exec wordpress wp user list --field=user_login --allow-root --path=/var/www/html | grep -iE 'admin|administrator' && echo "FORBIDDEN USERNAME" || echo "OK"
```

- [ ] No forbidden substring in any admin login.

---

## 6. MariaDB

```bash
docker compose -f srcs/docker-compose.yml exec mariadb mariadb-admin ping
docker compose -f srcs/docker-compose.yml exec mariadb mariadb -u root -p"$(cat secrets/db_root_password.txt)" -e 'SHOW DATABASES;'
docker compose -f srcs/docker-compose.yml exec mariadb mariadb -u wp_app -p"$(cat secrets/db_password.txt)" wordpress -e 'SHOW TABLES;'
docker compose -f srcs/docker-compose.yml exec mariadb mariadb -u root -p"$(cat secrets/db_root_password.txt)" -e "SELECT user, host FROM mysql.user;"
```

- [ ] Server responds to ping.
- [ ] Database exists.
- [ ] App user can query only its database.
- [ ] Root is local-only; app user is not root.
- [ ] No database port published.

---

## 7. Volumes and persistence

```bash
docker volume ls | grep -E 'db_data|wp_data'
docker volume inspect <project>_db_data
docker volume inspect <project>_wp_data
ls -la /home/<login>/data
ls -la /home/<login>/data/mariadb | head
ls -la /home/<login>/data/wordpress | head
```

- [ ] Both named volumes exist.
- [ ] They point to `/home/<login>/data/...`.
- [ ] The host directories contain data.
- [ ] No bind-mount syntax in the service `volumes:` list for these two.

### Persistence test (do this during the defense if asked)

1. Log in to WordPress and create a post titled `persistence-test`.
2. `make down`
3. `make`
4. Open the post. It must still exist.
5. The user accounts must still exist.

- [ ] Posts survive `down` + `up`.
- [ ] Users survive.
- [ ] Media/uploads survive.
- [ ] `down` did not use `-v`.

### Destructive reset (know it, do not run unless asked)

```bash
make fclean    # or: docker compose down -v
```

- [ ] You can explain that this removes volumes and data.
- [ ] You know how to recreate the host directories.

---

## 8. Restart on crash

```bash
docker compose -f srcs/docker-compose.yml ps
docker compose -f srcs/docker-compose.yml exec nginx sh -c 'kill -9 1'
sleep 3
docker compose -f srcs/docker-compose.yml ps
```

Repeat for `wordpress` and `mariadb`.

- [ ] Each container comes back automatically.
- [ ] Data is intact after restart.
- [ ] You can explain the restart policy.

---

## 9. Secrets and Git hygiene

```bash
git ls-files | grep -E '(\.env$|secrets/|\.key$|\.pem$)' && echo "LEAK" || echo "CLEAN"
git status --short
grep -RIn --exclude-dir=.git --exclude-dir=docs --exclude='*.example' \
  -E 'PASSWORD=|password=|passwd=|secret=' . | head
grep -RIn --exclude-dir=.git --exclude-dir=docs \
  -E 'tail -f|sleep infinity|while true|network_mode: host|links:' . | head
docker compose -f srcs/docker-compose.yml config | grep -E 'PASSWORD|password|secret' | head
```

- [ ] No secrets tracked by Git.
- [ ] No passwords in Compose or Dockerfiles.
- [ ] No forbidden keep-alive patterns.
- [ ] Secrets are mounted under `/run/secrets`.
- [ ] You can explain `.env` vs secrets.

```bash
docker compose -f srcs/docker-compose.yml exec wordpress sh -c 'ls -l /run/secrets'
```

- [ ] Only the required secrets are present in each container.

---

## 10. Process model

```bash
docker compose -f srcs/docker-compose.yml exec nginx ps -o pid,ppid,comm,args
docker compose -f srcs/docker-compose.yml exec wordpress ps -o pid,ppid,comm,args
docker compose -f srcs/docker-compose.yml exec mariadb ps -o pid,ppid,comm,args
```

- [ ] The daemon is PID 1 in each container.
- [ ] No `tail -f`, `sleep`, or shell wrapper is PID 1.
- [ ] `docker stop` is fast and clean (no `SIGKILL` timeout).

```bash
time docker compose -f srcs/docker-compose.yml stop nginx
```

- [ ] Stop completes in a few seconds.

---

## 11. Makefile

```bash
make help        # if you provide it
make
make down
make
make re
```

- [ ] `make` builds and starts.
- [ ] `make down` stops without deleting volumes.
- [ ] `make re` rebuilds and restarts.
- [ ] Targets use the same Compose file.
- [ ] Recipes use tabs, not spaces.
- [ ] `make fclean` is documented as destructive.

---

## 12. Documentation

- [ ] `README.md` first line is italic and exact.
- [ ] README has Description, Instructions, Resources.
- [ ] README explains Docker and the sources included.
- [ ] README compares VM vs Docker, secrets vs env, network vs host, volumes vs bind mounts.
- [ ] `USER_DOC.md` covers services, start/stop, access, credentials, health checks.
- [ ] `DEV_DOC.md` covers setup, build, container/volume commands, data persistence.
- [ ] All docs are English and Markdown.
- [ ] A peer can rebuild from `DEV_DOC.md` alone.

---

## 13. Final `git` check

```bash
git status
git log --oneline -5
git ls-files | sort
```

- [ ] The repository contains only source, configs, docs, and templates.
- [ ] No `.env`, secrets, keys, or data.
- [ ] The latest commit is the version you want evaluated.

---

# Defense question bank

Practice answering each in 30–90 seconds. The goal is understanding, not memorization.

## Architecture

1. **Draw your infrastructure.**
   Browser → NGINX :443 → php-fpm :9000 → MariaDB :3306; two volumes; one bridge
   network; only NGINX published.

2. **Why three containers instead of one?**
   Separation of concerns, smaller attack surface, independent restarts, and the subject
   requires it.

3. **Why does MariaDB have no published port?**
   Only NGINX needs host exposure. WordPress reaches MariaDB by service name on the
   internal network. Publishing 3306 would expose the DB.

4. **How does NGINX find WordPress?**
   Docker's embedded DNS on the user-defined network resolves `wordpress` to the container
   IP; `fastcgi_pass wordpress:9000`.

5. **What happens if MariaDB dies?**
   The container restarts per policy. WordPress may show a DB error until it recovers;
   healthchecks and `depends_on` help at startup. Data is safe in `db_data`.

6. **What happens if you delete a container?**
   The writable layer is lost; named volumes survive; the image is unchanged; Compose can
   recreate the container.

## Docker concepts

7. **VM vs Docker?**
   VM virtualizes hardware with its own kernel; containers share the host kernel and use
   namespaces/cgroups for isolation. Containers are lighter and faster; VMs have a stronger
   boundary.

8. **Image vs container?**
   Image is a read-only template; container is a running instance with a writable layer.

9. **Named volume vs bind mount?**
   Named volume is managed by Docker and referenced by name; bind mount maps an arbitrary
   host path. The subject requires named volumes for DB and site data.

10. **Why does your named volume point to `/home/<login>/data`?**
    The subject requires the data there. I use the `local` driver with `driver_opts` so it
    remains a named volume while its backing store is that host directory.

11. **Secrets vs environment variables?**
    Env vars are visible in inspect/config/process env; secrets are runtime files under
    `/run/secrets`, not in image layers, and can be permission-controlled. Passwords go in
    secrets; non-sensitive config in `.env`.

12. **Why not `network_mode: host`?**
    It removes network isolation and is forbidden. A user-defined bridge gives DNS and
    isolation.

13. **What is `restart: always` doing?**
    Docker restarts the container after a crash or daemon restart, unless it was explicitly
    stopped (with `unless-stopped`).

14. **Why is `latest` forbidden?**
    It is not reproducible; the same Dockerfile can build different things over time.
    Pin versions for reproducibility and security.

15. **Why no `tail -f`?**
    It makes the wrong process PID 1, breaks signal handling and graceful shutdown, and
    hides crashes. The daemon must run in the foreground and be PID 1.

## NGINX / TLS

16. **Why only port 443?**
    The subject requires NGINX to be the only entry point on 443. Additional ports only for
    bonuses, and only when justified.

17. **Why TLS 1.2/1.3 only?**
    TLS 1.0/1.1 are deprecated and insecure. Modern clients support 1.2/1.3.

18. **How does the FastCGI request work?**
    NGINX matches the PHP location, sends the request to `wordpress:9000` with
    `SCRIPT_FILENAME` and the other FastCGI params; php-fpm executes WordPress and returns
    the response.

19. **Why self-signed?**
    Local domain, no public CA. It still encrypts traffic; browsers warn. The certificate
    SAN matches the domain.

20. **What is `try_files` for?**
    Pretty permalinks do not map to files; `try_files` falls back to `index.php` so
    WordPress can route the request.

## WordPress / MariaDB

21. **Why php-fpm and not Apache?**
    Lightweight FastCGI process manager, pairs with NGINX, separates web server from
    application server, and the subject requires WordPress + php-fpm without NGINX.

22. **How did you install WordPress without the official image?**
    Built the image from Alpine/Debian, installed PHP-FPM and wp-cli, downloaded core, and
    ran an idempotent install in the entrypoint using secrets.

23. **How many users are there?**
    Two MariaDB users (root local, app user restricted to the DB) and two WordPress users
    (administrator + second role). The admin login does not contain `admin`.

24. **Why the admin username restriction?**
    It is a subject requirement to avoid trivial admin discovery. I used a non-obvious
    login such as `site_owner`.

25. **How do you initialize an empty database?**
    Entrypoint checks for the system tables; if absent, initializes the data directory,
    applies idempotent SQL for DB/user/grants, then starts the server. On later starts it
    skips initialization.

26. **Where is the data?**
    DB in `db_data` → `/var/lib/mysql`; site in `wp_data` → `/var/www/html`; both backed by
    `/home/<login>/data`.

27. **What happens on restart?**
    Volumes persist; entrypoints detect the existing install and skip re-initialization;
    services return to the same state.

## Security

28. **What is exposed to the host?**
    Only 443. Bonus HTTP services are proxied through NGINX; no DB or php-fpm port.

29. **Where are the credentials?**
    In `secrets/*.txt`, gitignored, mounted under `/run/secrets`, read by entrypoints. Not
    in images, Compose env, or Git.

30. **Can you show that no secret is committed?**
    `git ls-files | grep -E '(\.env$|secrets/|\.key$|\.pem$)'` returns nothing.

31. **What would you improve for production?**
    Real CA certificates, a secret manager (Vault/Swarm), least-privilege DB user tuning,
    log aggregation, backups with restore tests, monitoring, a WAF, and non-root runtime
    users where possible.

## Bonus

32. **Why this service of choice?**
    Use the 60-second script in [09-bonus-services.md](09-bonus-services.md): operational
    visibility, Docker DNS, no credentials/socket, proxied via 443.

33. **Why not Portainer?**
    Docker socket access is root-equivalent; a web UI compromise would control the host.

34. **Why TypeScript?**
    Type safety for network responses, strict null handling, and a modern build pipeline;
    it also teaches frontend and backend fundamentals.

35. **Does the bonus break the mandatory rules?**
    No: own Dockerfile, own container, internal-only or proxied, no new public port, and the
    mandatory checklist still passes.

---

# Live modification drills

The evaluator may ask for a small change. Practice these:

| Drill | What to change | Verify |
| :--- | :--- | :--- |
| Add a WordPress user | `wp user create` with a role | `wp user list` |
| Change the site title | `wp option update blogname` | Home page title |
| Add a security header | NGINX `add_header` | `curl -k -I` |
| Change the TLS protocol list | NGINX `ssl_protocols` | `openssl s_client` |
| Add a DB user | `CREATE USER` + `GRANT` | Login from container |
| Add a static file | Put a file in `wp_data` or the showcase | `curl` the URL |
| Change the domain | `.env`, cert SAN, WordPress options, `/etc/hosts` | HTTPS works |
| Stop a service | `docker compose stop mariadb` | Observe 502/DB error, then restart |
| Inspect a volume | `docker volume inspect` | Correct host path |
| Add a healthcheck | Compose `healthcheck` | `docker compose ps` shows healthy |

---

# Self-scoring

| Area | Weight | Your score |
| :--- | :---: | :---: |
| Mandatory infrastructure | 40% | |
| Security and secrets | 15% | |
| Documentation | 15% | |
| Defense understanding | 20% | |
| Bonus | 10% | |

If any mandatory item is missing, fix it before touching bonuses. A perfect mandatory
stack with one well-justified bonus is a strong result.
