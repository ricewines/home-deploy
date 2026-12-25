<#
.SYNOPSIS
    P2 旧数据换算一键执行脚本（线上/预发 seen-page）。
.DESCRIPTION
    停写 -> 逻辑备份 + 冷备 -> 部署含 Flyway V2 迁移的 seen-service jar -> 启动 seen-service 自动执行逐列换算 -> 校验 -> 恢复全部服务。
    换算逻辑在 seen-backend/seen-service/src/main/resources/db/migration-p2/V2__p2_utc_legacy_data_convert.sql，
    由 Flyway 的 flyway_schema_history 保证只执行一次，重启不会重复减 8 小时。
    严禁清库重灌；如需回滚，用同目录 backup/ 下的备份还原，或对已换算列执行 DATE_ADD(col, INTERVAL 8 HOUR)。
.NOTES
    @author 池老师
#>

$ErrorActionPreference = 'Stop'

# 1. 加载私密环境变量并切换到部署目录
Get-Content D:\Users\CXH\data\secret\.env.secret.txt | ForEach-Object {
    $l = $_.Trim()
    if ($l -and !$l.StartsWith('#')) {
        $i = $l.IndexOf('=')
        if ($i -gt 0) {
            $k = $l.Substring(0, $i).Trim()
            $v = $l.Substring($i + 1).Trim()
            [Environment]::SetEnvironmentVariable($k, $v, 'Process')
        }
    }
}
$deployDir = "$env:USERPROFILE\IdeaProjects\ricewines\home-deploy\chixuehuidocker\seen-page"
Set-Location $deployDir
if ([string]::IsNullOrWhiteSpace($env:SEEN_VERSION)) { throw 'SEEN_VERSION 未设置，请检查 .env.secret.txt' }
if ([string]::IsNullOrWhiteSpace($env:CHIXUEHUIDOCKER_MYSQL_PASSWORD)) { throw 'CHIXUEHUIDOCKER_MYSQL_PASSWORD 未设置' }

$stamp = Get-Date -Format yyyyMMdd_HHmmss
$backupDir = Join-Path $deployDir 'backup'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$dumpFile = Join-Path $backupDir "seen_before_utc_$stamp.sql"
$coldDir = Join-Path $backupDir "mysql_cold_$stamp"
$services = @('seen-service', 'seen-gateway', 'seen-user', 'seen-chat', 'seen-coin', 'seen-file',
              'seen-school', 'seen-article', 'seen-busi', 'seen-middle', 'seen-other', 'seen-calc', 'seen-socket')

# 2. 停写：停掉全部 Java 服务容器
Write-Host "[1/6] 停写：$($services.Count) 个 Java 服务" -ForegroundColor Cyan
docker compose stop @services

# 3. 逻辑备份：容器内 --result-file 落盘后拷出，避免 PowerShell 重定向改写 UTF-8 中文
Write-Host '[2/6] 逻辑备份 mysqldump' -ForegroundColor Cyan
docker exec seen-page-chixuehuidocker-mysql-1 sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers --events --set-gtid-purged=OFF --databases seen --result-file=/tmp/seen_before_utc.sql'
docker cp seen-page-chixuehuidocker-mysql-1:/tmp/seen_before_utc.sql $dumpFile
Get-Item $dumpFile | Select-Object FullName, Length

# 4. 冷备：停 MySQL 后整目录复制，随后重启 MySQL
Write-Host '[3/6] 冷备 MySQL 数据目录' -ForegroundColor Cyan
docker compose stop chixuehuidocker-mysql
robocopy D:\Users\CXH\data\mysql $coldDir /E /COPY:DAT /R:1 /W:1 /NFL /NDL /NJH | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy 冷备失败，exit=$LASTEXITCODE" }
docker compose start chixuehuidocker-mysql

# 5. 部署含 Flyway V2 的 jar（换算脚本随 seen-service 启动执行一次）
Write-Host '[4/6] 部署 jar 并启动 seen-service 执行 V2 换算' -ForegroundColor Cyan
$jarSource = "$env:USERPROFILE\IdeaProjects\seenings\seen-backend\seen-service\target\seen-service-$env:SEEN_VERSION.jar"
$jarTarget = "$env:USERPROFILE\run\seen-backend\seen-service\target\seen-service-$env:SEEN_VERSION.jar"
if (-not (Test-Path $jarSource)) { throw "找不到新构建的 jar：$jarSource" }
Copy-Item -Force $jarSource $jarTarget
docker compose up -d seen-service

# 6. 校验 V2 迁移成功（最多等待 60 秒）
Write-Host '[5/6] 校验 Flyway V2 执行结果' -ForegroundColor Cyan
$ok = $false
for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Seconds 5
    $history = docker exec -e MYSQL_PWD="$env:CHIXUEHUIDOCKER_MYSQL_PASSWORD" seen-page-chixuehuidocker-mysql-1 `
        mysql -uroot -N -B -e "select version, success from seen.flyway_schema_history where version = '2';" 2>$null
    if ($history -match '2\s+1') { $ok = $true; break }
}
if (-not $ok) { throw 'Flyway V2 未成功执行，请检查 seen-service 日志并考虑从备份回滚' }
docker exec -e MYSQL_PWD="$env:CHIXUEHUIDOCKER_MYSQL_PASSWORD" seen-page-chixuehuidocker-mysql-1 `
    mysql -uroot -e "select installed_rank, version, description, success from seen.flyway_schema_history order by installed_rank; select now(), utc_timestamp();"

# 7. 恢复其余服务
Write-Host '[6/6] 恢复其余 Java 服务' -ForegroundColor Cyan
$rest = $services | Where-Object { $_ -ne 'seen-service' }
docker compose start @rest
docker compose ps

Write-Host "P2 换算完成。备份：$dumpFile ；冷备：$coldDir" -ForegroundColor Green
Write-Host '池老师出品'
