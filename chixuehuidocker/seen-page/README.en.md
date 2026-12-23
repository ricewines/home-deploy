# seen-page Deployment Guide

> **Produced by 池老师** — Containerised deployment directory of the "转觅" (SEEN) project for a home/personal server: Docker Compose orchestrates the middleware, backend microservices and the Nginx frontend static service.

[简体中文](README.md) | English

> **Document convention**: This file and [README.md](README.md) are bilingual counterparts. Section numbers, paragraphs, table rows and links correspond one-to-one; whenever either file is changed, the other must be updated in sync. This file is the directory and architecture introduction only — for executable commands such as loading environment variables, downloading and building, pulling images, starting and stopping, see [HELP.en.md](HELP.en.md) (Chinese: [HELP.md](HELP.md)).

## 1 Overview

This directory brings the whole seen runtime environment onto the local Docker host:

- **Middleware**: MySQL, MinIO (object storage), Redis and Zookeeper, with data directories mounted from `D:\Users\CXH\data\`;
- **Backend services**: Spring Cloud microservices, 13 containers in total, all reusing the executable jars built on the host (file names matched by `${SEEN_VERSION}`);
- **Frontend service**: Nginx serves the `dist` build output of `seen-font-end` and reverse-proxies `/seen/` to `seen-gateway`;
- **Network**: every container joins the external network `shared`.

## 2 Directory Structure

```text
seen-page/
├── docker-compose.yaml          # orchestration definition of all services
├── nginx.conf                   # Nginx site config (frontend static files + /seen/ reverse proxy)
├── common-chixuehuidocker.yml   # shared config of the backend chixuehuidocker profile
├── HELP.md                      # operations manual (Simplified Chinese)
├── HELP.en.md                   # operations manual (English)
├── README.md                    # directory and architecture introduction (Simplified Chinese)
└── README.en.md                 # directory and architecture introduction (English, this file)
```

| File | Purpose |
|---|---|
| `docker-compose.yaml` | Defines images, ports, mounts, environment variables and networks of the middleware, the 13 backend services and Nginx |
| `nginx.conf` | Static root `/run/html/seen-font-end/package/dist/`, `/seen/` forwarded to `http://seen-gateway:8080` |
| `common-chixuehuidocker.yml` | Backend shared config: datasource, Redis, Zookeeper, MinIO endpoint and log path, loaded through a container mount |
| [HELP.en.md](HELP.en.md) | Complete commands: load environment → build backend → build frontend → pull images → start → stop |

## 3 Deployment Architecture

### 3.1 Middleware Containers

| Container | Image | Host port | Persistence / notes |
|---|---|---|---|
| `chixuehuidocker-mysql` | `mysql:26.7` | `13306→3306` | `D:\Users\CXH\data\mysql:/var/lib/mysql` |
| `chixuehuidocker-minio` | `pgsty/minio` | `19000→9000`, `19001→9001` | `D:\Users\CXH\data\minio\data`, `licenses`, `certs` |
| `chixuehuidocker-redis` | `redis:8.12` | `16379→6379` | no persistent mount |
| `chixuehuidocker-zookeeper` | `zookeeper:3.10` | `12181→2181`, `18080→8080` | service registry |

### 3.2 Backend Service Containers

All backend containers share the same JRE base image `bellsoft/liberica-runtime-container:jre-25-slim-musl`, start with `java -jar app.jar --spring.profiles.active=chixuehuidocker`, and bind-mount the host Maven build output as `/app.jar`:

| Container | Mounted jar (relative to `~/run/seen-backend`) | Host port |
|---|---|---|
| `seen-gateway` | `seen-gateway/target/seen-gateway-${SEEN_VERSION}.jar` | `9081→8080` |
| `seen-service` | `seen-service/target/seen-service-${SEEN_VERSION}.jar` | `9082→8080` |
| `seen-calc` | `seen-micro/seen-calc/target/seen-calc-${SEEN_VERSION}.jar` | internal only |
| `seen-socket` | `seen-micro/seen-socket/target/seen-socket-${SEEN_VERSION}.jar` | internal only |
| `seen-article` | `seen-micro-database/seen-article/target/seen-article-${SEEN_VERSION}.jar` | internal only |
| `seen-busi` | `seen-micro-database/seen-busi/target/seen-busi-${SEEN_VERSION}.jar` | internal only |
| `seen-chat` | `seen-micro-database/seen-chat/target/seen-chat-${SEEN_VERSION}.jar` | internal only |
| `seen-coin` | `seen-micro-database/seen-coin/target/seen-coin-${SEEN_VERSION}.jar` | internal only |
| `seen-file` | `seen-micro-database/seen-file/target/seen-file-${SEEN_VERSION}.jar` | internal only |
| `seen-middle` | `seen-micro-database/seen-middle/target/seen-middle-${SEEN_VERSION}.jar` | internal only |
| `seen-other` | `seen-micro-database/seen-other/target/seen-other-${SEEN_VERSION}.jar` | internal only |
| `seen-school` | `seen-micro-database/seen-school/target/seen-school-${SEEN_VERSION}.jar` | internal only |
| `seen-user` | `seen-micro-database/seen-user/target/seen-user-${SEEN_VERSION}.jar` | internal only |

Common points of the backend containers:

1. Secrets such as database, MinIO and Redis credentials are read from `D:\Users\CXH\data\secret\.env.secret.txt` via `env_file`;
2. This directory is mounted at `/deploy/chixuehuidocker` so the container can read `common-chixuehuidocker.yml`;
3. All containers join the `shared` network and reach each other by container name (e.g. `chixuehuidocker-mysql:3306`, `chixuehuidocker-redis:6379`, `chixuehuidocker-zookeeper:2181`).

### 3.3 Frontend Service Container

| Container | Image | Host port | Mounts |
|---|---|---|---|
| `chixuehuidocker-seen-nginx` | `nginx:1.31` | `9080→80` | `~/run:/run/html:ro`; `nginx.conf` of this directory mounted at `/etc/nginx/conf.d/default.conf` |

Access paths:

- Frontend pages: `http://<host-ip>:9080/` (or `/seen-page/`), static root `/run/html/seen-font-end/package/dist/`, i.e. host path `~/run/seen-font-end/package/dist`;
- API requests: `/seen/` is forwarded by Nginx to `http://seen-gateway:8080` (`client_max_body_size 100M`).

### 3.4 Version Coupling

`SEEN_VERSION` is the single version anchor of the whole deployment and determines three places at once:

| Place | Version source |
|---|---|
| Backend jar file names | `${artifact}-${SEEN_VERSION}.jar` produced by Maven after `~/run/seen-backend` checks out tag `v${SEEN_VERSION}` |
| Frontend npm package | The published version downloaded by `npm pack seen-font-end@${SEEN_VERSION}` |
| Docker Compose mount paths | Jar paths assembled from the `${SEEN_VERSION}` environment variable |

Therefore, before deploying, the backend tag version, the frontend npm package version and `SEEN_VERSION` must be identical; see [HELP.en.md](HELP.en.md) for the verification commands.

## 4 Deployment Flow Overview

Executable commands are in [HELP.en.md](HELP.en.md); the order is fixed:

1. Load local environment variables (`SEEN_VERSION` etc.) and verify Node / Java;
2. Clone the backend repository, check out tag `v${SEEN_VERSION}` and run the Maven build;
3. Verify and download `seen-font-end@${SEEN_VERSION}`, extract, install dependencies and build the frontend;
4. `docker compose pull` to fetch images and stop the old containers;
5. Ensure the `shared` network exists, then `docker compose up -d` to start;
6. Run `docker compose down` to stop when needed.

---

Produced by 池老师
