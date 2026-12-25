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

## 八、线上数据库时区换算（P2.2，⬜ 待执行）

> **⚠️ 红线：线上 / 预发库严禁清库重灌。** 库中含真实用户、聊天、照片、玫瑰币与协议时态数据，禁止执行
> `DROP DATABASE` / `DROP SCHEMA`、重灌 `init.sql` / `sql/data/*.sql`、`TRUNCATE` 或全表 `DELETE`。
> 只允许在停写窗口内按 [seen-backend/TIMEZONE.md](../../../../seenings/seen-backend/TIMEZONE.md) 第 6 节
> P2.2 **逐表、逐列**换算；清库重灌仅限无真实数据的本地开发库（见 `local-config/HELP.md` 第六节）。

### 1. 停写与备份

```powershell
# 停写：停掉全部 Java 服务容器，MySQL 容器保持运行
docker compose stop seen-service seen-gateway seen-user seen-chat seen-coin seen-file seen-school seen-article seen-busi seen-middle seen-other seen-calc seen-socket;

# 逻辑备份：在容器内用 --result-file 落盘后拷出，避免 PowerShell 重定向改写 UTF-8 中文
docker exec seen-page-chixuehuidocker-mysql-1 sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers --events --set-gtid-purged=OFF --databases seen --result-file=/tmp/seen_before_utc.sql';
New-Item -ItemType Directory -Force -Path .\backup | Out-Null;
docker cp seen-page-chixuehuidocker-mysql-1:/tmp/seen_before_utc.sql .\backup\seen_before_utc_$(Get-Date -Format yyyyMMdd).sql;
Get-Item .\backup\seen_before_utc_$(Get-Date -Format yyyyMMdd).sql | Select-Object FullName, Length;

# 冷备：停掉 MySQL 容器后整目录复制 D:\Users\CXH\data\mysql（路径见 docker-compose.yaml 挂载）
docker compose stop chixuehuidocker-mysql
robocopy D:\Users\CXH\data\mysql D:\Users\CXH\data\mysql_backup_utc_$(Get-Date -Format yyyyMMdd) /E /COPYALL
```

### 2. 盘点时间列并抽样确认换算方向

```powershell
@'
SELECT @@global.time_zone, @@session.time_zone, @@system_time_zone, NOW(), UTC_TIMESTAMP();
SELECT table_name, column_name, data_type, column_default
FROM information_schema.columns
WHERE table_schema = 'seen' AND data_type IN ('datetime', 'timestamp')
ORDER BY table_name, ordinal_position;
'@ | docker exec -i seen-page-chixuehuidocker-mysql-1 mysql -uroot -p"$env:CHIXUEHUIDOCKER_MYSQL_PASSWORD" seen
```

对每一列执行抽样，判断写入来源后再决定换算方向（**同一张表内不同列可能来源不同，禁止整表一刀切**）：

```sql
SELECT col, NOW(), UTC_TIMESTAMP() FROM t ORDER BY id DESC LIMIT 5;
```

- 由应用 `LocalDateTime.now()` 写入且当时 JVM 为北京时间的列 → `DATE_SUB(col, INTERVAL 8 HOUR)`；
- 由容器内 JVM（UTC）写入的列 → **不换算**；
- 由 `CURRENT_TIMESTAMP` 写入的列 → 取决于当时的 MySQL 会话时区；
- P1 上线后新写入的数据已是 UTC，必须带时间分界条件（如 `WHERE col < 'P1 上线时刻 UTC'`）只换算旧数据，避免新数据被多减 8 小时。

### 3. 逐列换算模板（需人工填入确认后的表名、列名与分界时刻，禁止直接批量执行）

```sql
-- 示例：仅对确认由北京时间写入且早于分界时刻的旧数据换算
UPDATE seen.<表名>
SET <时间列> = DATE_SUB(<时间列>, INTERVAL 8 HOUR)
WHERE <时间列> IS NOT NULL AND <时间列> < '2026-12-25 00:00:00';

-- 时态表：valid_from / valid_to 成对换算，valid_to IS NULL 的当前生效记录只换算 valid_from
UPDATE seen.user_agreement_consent
SET valid_from = DATE_SUB(valid_from, INTERVAL 8 HOUR),
    valid_to   = CASE WHEN valid_to IS NOT NULL THEN DATE_SUB(valid_to, INTERVAL 8 HOUR) ELSE NULL END
WHERE valid_from < '2026-12-25 00:00:00';
```

### 4. 校验、回滚与恢复

对照备份抽查各表行数、时间列 `MIN/MAX` 与跨零点记录；反向 SQL 为 `DATE_ADD(<时间列>, INTERVAL 8 HOUR)`，必要时直接还原 `seen_before_utc_YYYYMMDD.sql`。校验通过后再恢复服务：

```powershell
docker compose start chixuehuidocker-mysql
docker compose start seen-service seen-gateway seen-user seen-chat seen-coin seen-file seen-school seen-article seen-busi seen-middle seen-other seen-calc seen-socket
```

---

池老师出品
