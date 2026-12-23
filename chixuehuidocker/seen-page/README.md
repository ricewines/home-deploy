# seen-page 部署说明

> **池老师出品** — 转觅（SEEN）项目在家庭/个人服务器环境下的容器化部署目录：由 Docker Compose 统一编排中间件、后端微服务与 Nginx 前端静态服务。

简体中文 | [English](README.en.md)

> **文档约定**：本文件与 [README.en.md](README.en.md) 为双语对照文档，章节编号、段落、表格行与链接一一对应；修改其中一份时必须同步修改另一份。本文件只做目录与架构介绍，环境加载、下载构建、镜像拉取、启动与停止等可执行命令见 [HELP.md](HELP.md)（English: [HELP.en.md](HELP.en.md)）。

## 1 概述

本目录用于把 seen 项目整套运行环境落到本机 Docker：

- **中间件**：MySQL、MinIO（对象存储）、Redis、Zookeeper，数据目录挂载到宿主机 `D:\Users\CXH\data\`；
- **后端服务**：Spring Cloud 微服务，共 13 个容器，全部复用宿主机构建好的可执行 jar（按 `${SEEN_VERSION}` 匹配文件名）；
- **前端服务**：Nginx 托管 `seen-font-end` 的 `dist` 构建产物，并把 `/seen/` 反向代理到 `seen-gateway`；
- **网络**：所有容器接入外部网络 `shared`。

## 2 目录结构

```text
seen-page/
├── docker-compose.yaml          # 全部服务的编排定义
├── nginx.conf                   # Nginx 站点配置（前端静态资源 + /seen/ 反向代理）
├── common-chixuehuidocker.yml   # 后端 chixuehuidocker profile 的公共配置
├── HELP.md                      # 操作运维手册（简体中文）
├── HELP.en.md                   # Operations manual (English)
├── README.md                    # 目录与架构介绍（简体中文，本文件）
└── README.en.md                 # Directory and architecture introduction (English)
```

| 文件 | 作用 |
|---|---|
| `docker-compose.yaml` | 定义中间件、后端 13 个服务与 Nginx 的镜像、端口、挂载、环境变量与网络 |
| `nginx.conf` | 静态资源根目录 `/run/html/seen-font-end/package/dist/`，`/seen/` 转发至 `http://seen-gateway:8080` |
| `common-chixuehuidocker.yml` | 后端公共配置：数据库连接、Redis、Zookeeper、MinIO 端点、日志路径，由容器挂载加载 |
| [HELP.md](HELP.md) | 环境加载 → 后端构建 → 前端构建 → 拉取镜像 → 启动 → 停止的完整命令 |

## 3 部署架构

### 3.1 中间件容器

| 容器 | 镜像 | 宿主机端口 | 持久化/说明 |
|---|---|---|---|
| `chixuehuidocker-mysql` | `mysql:26.7` | `13306→3306` | `D:\Users\CXH\data\mysql:/var/lib/mysql` |
| `chixuehuidocker-minio` | `pgsty/minio` | `19000→9000`、`19001→9001` | `D:\Users\CXH\data\minio\data`、`licenses`、`certs` |
| `chixuehuidocker-redis` | `redis:8.12` | `16379→6379` | 无持久化挂载 |
| `chixuehuidocker-zookeeper` | `zookeeper:3.10` | `12181→2181`、`18080→8080` | 服务注册中心 |

### 3.2 后端服务容器

所有后端容器使用同一 JRE 基础镜像 `bellsoft/liberica-runtime-container:jre-25-slim-musl`，启动命令为 `java -jar app.jar --spring.profiles.active=chixuehuidocker`，并通过卷挂载把宿主机 Maven 构建产物映射为 `/app.jar`：

| 容器 | 挂载的 jar（相对于 `~/run/seen-backend`） | 宿主机端口 |
|---|---|---|
| `seen-gateway` | `seen-gateway/target/seen-gateway-${SEEN_VERSION}.jar` | `9081→8080` |
| `seen-service` | `seen-service/target/seen-service-${SEEN_VERSION}.jar` | `9082→8080` |
| `seen-calc` | `seen-micro/seen-calc/target/seen-calc-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-socket` | `seen-micro/seen-socket/target/seen-socket-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-article` | `seen-micro-database/seen-article/target/seen-article-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-busi` | `seen-micro-database/seen-busi/target/seen-busi-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-chat` | `seen-micro-database/seen-chat/target/seen-chat-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-coin` | `seen-micro-database/seen-coin/target/seen-coin-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-file` | `seen-micro-database/seen-file/target/seen-file-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-middle` | `seen-micro-database/seen-middle/target/seen-middle-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-other` | `seen-micro-database/seen-other/target/seen-other-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-school` | `seen-micro-database/seen-school/target/seen-school-${SEEN_VERSION}.jar` | 仅内网 |
| `seen-user` | `seen-micro-database/seen-user/target/seen-user-${SEEN_VERSION}.jar` | 仅内网 |

后端容器的公共要点：

1. 通过 `env_file` 读取 `D:\Users\CXH\data\secret\.env.secret.txt` 中的数据库、MinIO、Redis 等密钥；
2. 把本目录挂载到 `/deploy/chixuehuidocker`，供容器读取 `common-chixuehuidocker.yml`；
3. 全部接入 `shared` 网络，通过容器名互相访问（如 `chixuehuidocker-mysql:3306`、`chixuehuidocker-redis:6379`、`chixuehuidocker-zookeeper:2181`）。

### 3.3 前端服务容器

| 容器 | 镜像 | 宿主机端口 | 挂载 |
|---|---|---|---|
| `chixuehuidocker-seen-nginx` | `nginx:1.31` | `9080→80` | `~/run:/run/html:ro`；本目录 `nginx.conf` 挂载到 `/etc/nginx/conf.d/default.conf` |

访问路径：

- 前端页面：`http://<宿主机IP>:9080/`（或 `/seen-page/`），静态根目录为 `/run/html/seen-font-end/package/dist/`，即宿主机 `~/run/seen-font-end/package/dist`；
- 接口请求：`/seen/` 由 Nginx 转发至 `http://seen-gateway:8080`（`client_max_body_size 100M`）。

### 3.4 版本驱动关系

`SEEN_VERSION` 是整套部署的唯一版本锚点，同时决定三处版本：

| 位置 | 版本来源 |
|---|---|
| 后端 jar 文件名 | `~/run/seen-backend` 切到 `v${SEEN_VERSION}` 标签后 Maven 构建出的 `${artifact}-${SEEN_VERSION}.jar` |
| 前端 npm 包 | `npm pack seen-font-end@${SEEN_VERSION}` 下载的已发布版本 |
| Docker Compose 挂载路径 | 环境变量 `${SEEN_VERSION}` 拼接 jar 路径 |

因此部署前必须保证后端标签版本、前端 npm 包版本与 `SEEN_VERSION` 三者一致，具体核对命令见 [HELP.md](HELP.md)。

## 4 部署流程概览

完整可执行命令见 [HELP.md](HELP.md)，顺序固定为：

1. 加载本机环境变量（`SEEN_VERSION` 等）并校验 Node / Java；
2. 克隆后端仓库、切到 `v${SEEN_VERSION}` 标签并执行 Maven 构建；
3. 核对并下载 `seen-font-end@${SEEN_VERSION}`，解压后安装依赖并构建前端；
4. `docker compose pull` 拉取镜像并停掉旧容器；
5. 确保 `shared` 网络存在后 `docker compose up -d` 启动；
6. 需要停止时执行 `docker compose down`。

---

池老师出品
