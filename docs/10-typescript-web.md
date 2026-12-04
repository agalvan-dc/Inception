# 10 — Building the TypeScript Website and Service

## First, an important clarification

The **mandatory website is WordPress**, and WordPress is PHP. You cannot replace it with
a TypeScript application and still pass the mandatory part. TypeScript applies to the
**bonus** work:

1. A **static showcase website** built with TypeScript (the "static website in a language
   other than PHP" bonus).
2. A **TypeScript status/monitoring service** (the "service of your choice" bonus).

Both are optional. Build the mandatory WordPress stack first.

---

## What you will learn

By building the two bonuses you will practice:

| Skill | Where it appears |
| :--- | :--- |
| TypeScript types, interfaces, unions | API response models, status objects |
| Strict null checks and narrowing | Parsing probe results and errors |
| Modules and imports | Splitting checks, routes, config |
| Async/await and Promises | Probes with timeouts |
| Error handling | A failing service must not crash the API |
| DOM APIs and events | Fetching status and rendering it |
| Build tooling | `tsc`, Vite, npm scripts |
| Docker multi-stage builds | Compile in one stage, run in another |
| Security basics | No secrets in the frontend, no Docker socket |

---

## Toolchain choices

| Need | Recommendation | Why |
| :--- | :--- | :--- |
| Runtime | Node.js LTS | Stable, widely documented |
| Language | TypeScript with `strict: true` | Maximum learning value, fewer runtime bugs |
| Frontend bundler | **Vite** | Fast, simple, excellent TS support |
| Static framework | Vite + vanilla TS (or Astro) | No server needed; easy to explain |
| Backend framework | **Fastify** (or Express) | Small, typed, good defaults |
| HTTP client | Native `fetch` (Node 18+) | No dependency needed |
| Testing (optional) | Vitest | Same ecosystem as Vite |
| Linting (optional) | ESLint + Prettier | Consistency; not required for the bonus |

Avoid Next.js/Remix for this bonus unless you already know them: they add server
rendering, routing, and deployment complexity that you do not need for a static showcase
or a tiny API.

> **Base image constraint:** the subject forbids pulling ready-made application images.
> Prefer `FROM alpine:<pinned>` (or Debian) and install `nodejs`/`npm` from the
> distribution packages. A `FROM node:22-alpine` base is a ready-made image and may be
> rejected; if you use it, be ready to defend it or switch to Alpine + packages. Multi-stage
> builds are allowed and encouraged.

---

## Project structure — static showcase

Recommended location: `srcs/requirements/bonus/showcase/`.

```text
showcase/
├── Dockerfile                 # build with Node, serve static output
├── .dockerignore
├── package.json
├── package-lock.json
├── tsconfig.json
├── vite.config.ts
├── index.html
├── public/                    # static assets copied as-is
│   ├── favicon.svg
│   └── images/
└── src/
    ├── main.ts                # entry point: DOM wiring
    ├── style.css
    ├── components/
    │   ├── header.ts
    │   ├── project-card.ts
    │   └── footer.ts
    ├── data/
    │   └── projects.ts        # typed content
    └── types/
        └── index.ts           # shared interfaces
```

### File responsibilities

| File | Responsibility |
| :--- | :--- |
| `index.html` | Root HTML; Vite injects the compiled module |
| `src/main.ts` | Entry point; imports styles/components, renders the page |
| `src/components/*.ts` | Small functions returning DOM elements or HTML strings |
| `src/data/projects.ts` | Typed content (projects, links, descriptions) |
| `src/types/index.ts` | Interfaces such as `Project`, `SocialLink` |
| `vite.config.ts` | Build config; base path if served under `/showcase/` |
| `tsconfig.json` | `strict`, `target`, `module`, `lib: ["DOM", "ES2022"]` |
| `Dockerfile` | Multi-stage: build assets, serve with a minimal static server |

### npm scripts to define

| Script | Purpose |
| :--- | :--- |
| `dev` | Local Vite dev server |
| `build` | Type-check + production build into `dist/` |
| `preview` | Preview the production build locally |
| `typecheck` | `tsc --noEmit` |

### Serving options

**Option A — copy the build into the mandatory NGINX image (recommended, no extra port).**

In the `nginx` Dockerfile, add a builder stage that runs `npm ci && npm run build` for the
showcase, then copy `dist/` into the NGINX image (for example `/var/www/showcase`). Add a
`location /showcase/` block that serves those files. The site is then available at
`https://<login>.42.fr/showcase/`.

Pros: only 443 is public, no extra container, no extra attack surface.
Cons: rebuilding the showcase requires rebuilding the NGINX image; it is not an
"additional service" with its own container.

**Option B — a dedicated `showcase` service (own Dockerfile and container).**

- Build the site in a builder stage.
- Serve `dist/` with a tiny static server in the final stage (for example `busybox httpd`
  or a minimal Node static server).
- Attach it to `inception`; do **not** publish a host port.
- Proxy it from the mandatory NGINX: `location /showcase/ { proxy_pass http://showcase:8080/; }`.

Pros: clear bonus service, isolated build, can be updated independently.
Cons: another container to secure and debug; path rewriting with `proxy_pass` must be
tested carefully.

**Option C — subdomain.** Serve the showcase at `showcase.<login>.42.fr` with an NGINX
`server` block on 443. This requires an `/etc/hosts` entry and a certificate SAN for the
subdomain, or a wildcard certificate. More moving parts; only if you want to show
subdomain routing.

Pick one and document it. Do not publish a second public port for a static site.

---

## Project structure — status API (service of your choice)

Recommended location: `srcs/requirements/bonus/status/`.

```text
status/
├── Dockerfile
├── .dockerignore
├── package.json
├── package-lock.json
├── tsconfig.json
├── src/
│   ├── server.ts              # Fastify/Express setup, listen on 3000
│   ├── config.ts              # targets, intervals, timeouts from env
│   ├── types.ts               # ServiceStatus, CheckResult, StatusResponse
│   ├── checks/
│   │   ├── index.ts           # run all probes in parallel
│   │   ├── tcp.ts             # TCP connect probe
│   │   ├── http.ts            # HTTPS GET probe
│   │   └── dns.ts             # optional DNS resolution check
│   ├── routes/
│   │   ├── health.ts          # GET /api/health
│   │   └── status.ts          # GET /api/status
│   └── lib/
│       ├── cache.ts           # cache results for N seconds
│       └── logger.ts          # structured logs to stdout
└── public/
    ├── index.html             # optional simple page
    ├── style.css
    └── app.js                 # compiled from a small TS frontend (optional)
```

### Type model (design it before coding)

Think in types first:

```text
type ServiceName = "nginx" | "wordpress" | "mariadb" | "redis";

interface CheckResult {
  up: boolean;
  latencyMs: number;
  checkedAt: string;   // ISO 8601
  error?: string;      // short, safe message
}

interface ServiceStatus extends CheckResult {
  name: ServiceName;
}

interface StatusResponse {
  checkedAt: string;
  services: ServiceStatus[];
}
```

This is a design sketch, not implementation. Define your own types and keep them strict.

### Probe design

| Target | Method | Notes |
| :--- | :--- | :--- |
| `mariadb` | TCP connect to `mariadb:3306` | No credentials; proves network + listener |
| `wordpress` | TCP connect to `wordpress:9000` | Proves php-fpm is listening |
| `nginx` | `GET https://nginx/` with `rejectUnauthorized: false` | Self-signed cert; local only |
| `redis` | TCP connect to `redis:6379` | Only if Redis bonus exists |

Rules:

- Wrap every probe in `try/catch`; convert failures into `up: false`.
- Use `AbortController` or a socket timeout; never let a probe hang forever.
- Run probes in parallel with `Promise.allSettled`.
- Cache the aggregate for 5–10 seconds.
- Do not expose internal IPs, stack traces, or secrets.
- Keep the API read-only.

### Endpoints

| Method | Path | Purpose |
| :--- | :--- | :--- |
| `GET` | `/api/health` | Liveness for the container healthcheck; always cheap |
| `GET` | `/api/status` | Current cached status of all services |
| `GET` | `/` | Optional small dashboard page |

### Serving through NGINX

Add to the mandatory NGINX `server` block:

```nginx
location /status/ {
    proxy_pass http://status:3000/;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Test trailing slashes carefully: `proxy_pass http://status:3000/;` strips `/status/`
before forwarding. Verify both `/status/` and `/status/api/status`.

### Dockerfile contract

- Multi-stage:
  1. builder: Alpine + `nodejs`/`npm`, copy `package*.json`, `npm ci`, copy source,
     `npm run build`;
  2. runtime: Alpine + `nodejs` (no build tools), copy `dist` (and production
     `node_modules` if needed), create/use a non-root user, `EXPOSE 3000`,
     `CMD ["node", "dist/server.js"]`.
- `NODE_ENV=production`.
- Healthcheck: `wget -q -O /dev/null http://127.0.0.1:3000/api/health` (verify `wget` is
  available) or a small Node script.
- No secrets in build args or image layers.
- `.dockerignore` excludes `node_modules`, `dist`, tests, and docs.

### Runtime configuration

Non-secret config via environment:

| Variable | Example | Purpose |
| :--- | :--- | :--- |
| `PORT` | `3000` | Listen port |
| `CHECK_INTERVAL_MS` | `10000` | Probe interval |
| `CHECK_TIMEOUT_MS` | `2000` | Per-probe timeout |
| `NGINX_URL` | `https://nginx/` | HTTP probe target |
| `REDIS_ENABLED` | `true` | Enable Redis probe |

Never put credentials in the frontend or in `VITE_*` variables. Everything prefixed with
`VITE_` is embedded in the public bundle.

---

## How the pieces fit together

```text
                 https://<login>.42.fr
                          |
                        nginx
                    /          \
        /showcase/              /status/
             |                    |
   static assets (dist)      status:3000
                                  |
                    +-------------+-------------+
                    |             |             |
               mariadb:3306  wordpress:9000  nginx:443
```

- The showcase is static; no backend.
- The status API is internal; NGINX proxies it.
- The mandatory WordPress site stays at `/`.
- Only 443 is published.

---

## Learning milestones (with acceptance tests)

### Milestone 1 — TypeScript basics

- Install Node LTS and create a scratch project.
- Write functions with typed parameters and return types.
- Use interfaces, unions, and narrowing.
- Enable `strict` in `tsconfig.json` and fix every error.

Acceptance: `npx tsc --noEmit` passes on a small file using interfaces and unions.

### Milestone 2 — Vite static page

- Scaffold a Vite + TS project.
- Render a header, a list of projects from a typed array, and a footer.
- Add CSS.
- Run `npm run build` and `npm run preview`.

Acceptance: `dist/` contains `index.html` and hashed JS/CSS; the preview looks correct.

### Milestone 3 — Typed API client

- Fetch a public JSON endpoint (or your own status API) with `fetch`.
- Type the response and handle errors and loading states.
- Render the result.

Acceptance: the page shows live data and a friendly error when the request fails.

### Milestone 4 — Status API

- Create a Fastify server in TypeScript.
- Implement `/api/health` and `/api/status`.
- Add TCP/HTTP probes with timeouts and caching.
- Run it locally with Node.

Acceptance: `curl localhost:3000/api/status` returns valid JSON; stopping a target makes
`up` become `false` without crashing the server.

### Milestone 5 — Dockerize

- Write the multi-stage Dockerfile.
- Build the image and run it on the `inception` network.
- Verify from another container.

Acceptance: `docker build` succeeds; the container is healthy; probes reach the mandatory
services by name.

### Milestone 6 — Integrate with NGINX

- Add the `location /status/` proxy.
- Rebuild NGINX, test `https://<login>.42.fr/status/`.
- Confirm only 443 is published.

Acceptance: the dashboard loads over HTTPS; `nmap` shows no new public port.

### Milestone 7 — Polish and defense

- Add a timeout, error states, and a last-updated timestamp.
- Write a short README section for the bonus.
- Practice the 60-second justification.

Acceptance: you can explain every file and every design decision.

---

## Security checklist for TypeScript bonuses

- [ ] No secrets in frontend code or `VITE_*` variables.
- [ ] No Docker socket mounted.
- [ ] No database credentials in the status service.
- [ ] Probes are read-only and time-bounded.
- [ ] API binds inside the Docker network; no public port.
- [ ] NGINX proxies the service; TLS terminates at NGINX.
- [ ] Errors returned to clients are generic (no stack traces).
- [ ] Dependencies are pinned (`package-lock.json`) and installed with `npm ci`.
- [ ] Runtime image does not include build tools or dev dependencies.
- [ ] Non-root runtime user where practical.

---

## Defense questions for the TypeScript work

**Q: Why TypeScript instead of JavaScript?**
A: Types catch integration mistakes at build time — for example, a probe result missing a
field or a wrong status shape. With `strict` mode, null/undefined handling is explicit,
which matters when network calls can fail.

**Q: Why not use a ready-made monitoring image?**
A: The subject requires building your own images and forbids pulling ready-made
application images. A small custom service is also easier to understand, secure, and
explain.

**Q: Why does the status service have no published port?**
A: It is internal. NGINX proxies `/status/` over the existing TLS entry point, so the
public attack surface stays at 443 only.

**Q: What happens if the database is down?**
A: The TCP probe fails, the service reports `up: false` with a short error, and the API
keeps serving. The dashboard shows the failure; the status container itself does not
crash.

**Q: How is the static site built and served?**
A: Vite compiles TypeScript and assets into `dist/`. The Dockerfile builds that in a
builder stage and the runtime serves the static files (either from the mandatory NGINX or
a minimal static server). There is no PHP and no server-side rendering.

---

## Resources for learning

- TypeScript Handbook — <https://www.typescriptlang.org/docs/handbook/intro.html>
- TypeScript `strict` guide — <https://www.typescriptlang.org/tsconfig#strict>
- Vite guide — <https://vite.dev/guide/>
- Node.js docs — <https://nodejs.org/docs/latest-v22.x/api/>
- Fastify docs — <https://fastify.dev/docs/latest/>
- MDN `fetch` — <https://developer.mozilla.org/en-US/docs/Web/API/Fetch_API>
- MDN DOM — <https://developer.mozilla.org/en-US/docs/Web/API/Document_Object_Model>
- Docker multi-stage builds — <https://docs.docker.com/build/building/multi-stage/>
- Node.js Docker best practices —
  <https://github.com/nodejs/docker-node/blob/main/docs/BestPractices.md>

---

## Suggested practice order

1. Build the static showcase first; it has no runtime and teaches TS + Vite quickly.
2. Build the status API second; it introduces async, networking, and error handling.
3. Integrate both behind NGINX last; by then the mandatory stack is stable.

Do not let the TypeScript work delay the mandatory project. A perfect mandatory stack with
no bonus scores better than a broken mandatory stack with an impressive dashboard.
