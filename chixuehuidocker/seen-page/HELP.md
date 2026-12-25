# seen-page 操作运维手册（Windows PowerShell）

本文档只保留可直接执行的部署命令，按执行顺序编排。目录与架构介绍见 [README.md](README.md)
（简体中文）/ [README.en.md](README.en.md)（English）。

> 前提：本机已安装 Docker Desktop、Git、JDK（Maven 使用后端仓库自带的 `mvnw.cmd`）、Node（IDE 内置版本），且
> `D:\Users\CXH\data\secret\.env.secret.txt` 中存在 `SEEN_VERSION` 及数据库 / MinIO / Redis 等环境变量。

## 一、环境加载

在 PowerShell 中执行，加载私密环境变量、配置 Node 与 `JAVA_HOME`，并校验版本后切换到本目录：

```powershell
Get-Content D:\Users\CXH\data\secret\.env.secret.txt | ForEach-Object {
    $l = $_.Trim()
    if ($l -and !$l.StartsWith('#')) {
        $i = $l.IndexOf('=')
        $k = $l.Substring(0, $i).Trim()
        $v = $l.Substring($i + 1).Trim()
        [Environment]::SetEnvironmentVariable($k, $v, 'Process')
    }
}
echo "QAZCXH_163_COM_MAIL_PASSWORD=$env:QAZCXH_163_COM_MAIL_PASSWORD"
echo "ZHI_PU_AI_API_KEY=$env:ZHI_PU_AI_API_KEY"
echo "SPRING_PROFILES_ACTIVE=$env:SPRING_PROFILES_ACTIVE"
echo "SEEN_VERSION=$env:SEEN_VERSION"

# 将 IDE 内置 Node 加入 PATH 并校验（版本号按本机实际安装调整）
$env:PATH += ';' + $env:USERPROFILE + '\AppData\Roaming\JetBrains\IntelliJIdea2026.3\node\versions\26.13.1\'
npm -v

# 配置 JAVA_HOME 并校验（路径按本机实际安装调整）
$env:JAVA_HOME = 'C:\Users\chixu\.jdks\openjdk-27.0.1.1'
echo "已设置JAVA_HOME：$env:JAVA_HOME"
& "$env:JAVA_HOME\bin\java.exe" -version

# 校验 SEEN_VERSION 已设置，后续后端、前端、Compose 均以它为准
if ([string]::IsNullOrWhiteSpace($env:SEEN_VERSION)) { throw "SEEN_VERSION 未设置，请检查 .env.secret.txt" }

cd ~\IdeaProjects\ricewines\home-deploy\chixuehuidocker\seen-page
```

## 二、下载和构建后端

克隆后端仓库、切到与 `SEEN_VERSION` 对应的 release tag 后执行 Maven 构建：

```powershell
New-Item -ItemType Directory -Path $HOME\run -Force | Out-Null
cd ~/run
if (Test-Path seen-backend) { Remove-Item -Recurse -Force seen-backend }
git clone https://github.com/seenings/seen-backend.git
cd ~/run/seen-backend

# 必须切到与 SEEN_VERSION 对应的 release tag（SEEN_VERSION=0.1.106 → v0.1.106）
# 否则构建出的 jar 版本号与 docker-compose.yaml 里的 ${SEEN_VERSION} 对不上，容器挂载会失败
$tag = "v$env:SEEN_VERSION"
git checkout $tag
if ($LASTEXITCODE -ne 0) { throw "tag $tag 不存在，请检查 SEEN_VERSION=$env:SEEN_VERSION" }

./mvnw.cmd clean install "-Dmaven.javadoc.skip=true" "-Dmaven.source.skip=true"
```

## 三、下载和构建前端

核对 npm 仓库版本 → 下载指定版本 → 解压并二次校验 → 安装依赖并构建：

```powershell
npm pack seen-font-end@$env:SEEN_VERSION ; 
New-Item -ItemType Directory -Path "$HOME\run\seen-font-end" -Force | Out-Null;
tar -C $HOME\run\seen-font-end\ -xzvf ./seen-font-end-$env:SEEN_VERSION.tgz ; Remove-Item seen-font-end-$env:SEEN_VERSION.tgz -Force;
# 部署工程seen-font-end
cd $HOME\run\seen-font-end\package ; npm install ; npm run build;
```

## 四、拉取镜像并停掉旧容器

```powershell
cd ~\IdeaProjects\ricewines\home-deploy\chixuehuidocker\seen-page
docker compose pull
docker compose down
```

## 五、启动

确保外部网络 `shared` 已存在（已存在则直接复用，不会报错）：

```powershell
if (-not (docker network ls --format '{{.Name}}' | Select-String -SimpleMatch 'shared')) { docker network create shared }
```

启动全部容器：

```powershell
docker compose up -d
```

## 六、验证部署结果

```powershell
# 查看容器状态，确认中间件、13 个后端服务与 nginx 均为 Up
docker compose ps

# 校验前端首页（Nginx 9080）与后端网关（9081）
curl.exe -s -o NUL -w "frontend=%{http_code}`n" http://localhost:9080/
curl.exe -s -o NUL -w "gateway=%{http_code}`n" http://localhost:9081/
```

浏览器访问 `http://<宿主机IP>:9080/`，页面正常加载且接口请求走 `/seen/` 返回正常即部署成功。

## 七、停止

```powershell
cd ~\IdeaProjects\ricewines\home-deploy\chixuehuidocker\seen-page
docker compose down
```

> 说明：`docker compose down` 只删除容器与网络（`shared` 为外部网络不受影响），不会删除 `D:\Users\CXH\data\` 下的
> MySQL、MinIO 数据目录。

## 八、线上数据库时区换算（P2.2，✅ 已完成 2026-12-25）

> **⚠️ 红线：线上 / 预发库严禁清库重灌。** 库中含真实用户、聊天、照片、玫瑰币与协议时态数据，禁止执行
> `DROP DATABASE` / `DROP SCHEMA`、重灌 `init.sql` / `sql/data/*.sql`、`TRUNCATE` 或全表 `DELETE`。
> 换算只允许通过随 `seen-service` 启动执行的 Flyway 迁移脚本完成，详见
> [seen-backend/TIMEZONE.md](../../../../seenings/seen-backend/TIMEZONE.md) 第 6 节 P2.2。

### 1. 一键执行脚本

```powershell
# 先构建含 V2 迁移的 jar：mvn -o -pl seen-service -am package -DskipTests
# 再执行（自动完成：停写 -> 逻辑备份 + 冷备 -> 部署 jar -> 启动 seen-service 触发 V2 换算 -> 校验 -> 恢复服务）
.\scripts\p2-utc-convert.ps1
```

换算脚本位于 `seen-backend/seen-service/src/main/resources/db/migration-p2/V2__p2_utc_legacy_data_convert.sql`：
覆盖线上库全部 71 个业务 `datetime` 列（排除 Flyway 自身的 `flyway_schema_history.installed_on`），
逐列 `DATE_SUB(col, INTERVAL 8 HOUR) WHERE col IS NOT NULL`；由 Flyway 的 `flyway_schema_history`
保证**只执行一次**，重启 `seen-service` 不会重复扣减。

### 2. 本次执行结果（2026-12-25 22:09 CST）

- 备份：`backup/seen_before_utc_20261225.sql`（约 210 KB）、`backup/mysql_cold_20261225/`（约 226 MB）；
- Flyway：`V2__p2_utc_legacy_data_convert.sql` 执行成功，`flyway_schema_history` 新增 `version=2, success=1`；
- 抽样校验：`chat_history.send_time` 最大值 `2026-12-25 03:45:59` → `2026-12-24 19:45:59`；
  `user_agreement_consent.valid_from` `2026-12-20 15:19:03` → `2026-12-20 07:19:03`；
  `city/school.update_time` `2021-05-23 09:48:52` → `01:48:52`；各表行数不变；
- 13 个 Java 服务已全部恢复运行。

### 3. 回滚

反向 SQL 为 `DATE_ADD(col, INTERVAL 8 HOUR)`，或直接还原 `backup/` 下的逻辑备份 / 冷备目录；
回滚后需删除 `flyway_schema_history` 中 `version=2` 的记录（或降级 jar）以避免版本冲突。

---

池老师出品
