## 环境

```shell
Get-Content D:\Users\CXH\data\secret\.env.secret.txt | ForEach-Object {$l=$_.Trim();if($l -and !$l.StartsWith("#")){$i=$l.IndexOf('=');$k=$l.Substring(0,$i).Trim();$v=$l.Substring($i+1).Trim();[Environment]::SetEnvironmentVariable($k,$v,"Process")}} ; 
echo "QAZCXH_163_COM_MAIL_PASSWORD=$env:QAZCXH_163_COM_MAIL_PASSWORD";
echo "ZHI_PU_AI_API_KEY=$env:ZHI_PU_AI_API_KEY";
echo "SPRING_PROFILES_ACTIVE=$env:SPRING_PROFILES_ACTIVE";
; $env:PATH+=";"+$env:USERPROFILE+"\AppData\Roaming\JetBrains\IntelliJIdea2026.3\node\versions\26.13.1\" ;
# 校验npm版本
npm -v;
; $env:JAVA_HOME = "C:\Users\chixu\.jdks\openjdk-27.0.1.1" ; echo "已设置JAVA_HOME：$env:JAVA_HOME" ;
# 校验Java版本
& "$env:JAVA_HOME\bin\java.exe" -version ;
echo "SEEN_VERSION=$env:SEEN_VERSION";
cd ~\IdeaProjects\ricewines\home-deploy\chixuehuidocker\seen-page;
```

## 下载和构建后端

```shell
New-Item -ItemType Directory -Path $HOME\run -Force | Out-Null ;
cd ~/run ; if (Test-Path seen-backend) { Remove-Item -Recurse -Force seen-backend } ;
git clone https://github.com/seenings/seen-backend.git ;
cd ~/run/seen-backend;
# 必须切到与 SEEN_VERSION 对应的 release tag（SEEN_VERSION=0.1.106 → v0.1.106）
# 否则构建出的 jar 版本号与 docker-compose.yaml 里的 ${SEEN_VERSION} 对不上，容器挂载会失败
;$tag = "v$env:SEEN_VERSION"; git checkout $tag ;
if ($LASTEXITCODE -ne 0) { throw "tag $tag 不存在，请检查 SEEN_VERSION=$env:SEEN_VERSION" } ;
./mvnw.cmd clean install "-Dmaven.javadoc.skip=true" "-Dmaven.source.skip=true" ;
```

## 下载和构建前端

```shell
npm pack seen-font-end@$env:SEEN_VERSION ; 
New-Item -ItemType Directory -Path "$HOME\run\seen-font-end" -Force | Out-Null;
tar -C $HOME\run\seen-font-end\ -xzvf ./seen-font-end-$env:SEEN_VERSION.tgz ; Remove-Item seen-font-end-$env:SEEN_VERSION.tgz -Force;
# 部署工程seen-font-end
cd $HOME\run\seen-font-end\package ; npm install ; npm run build;
```

## 拉取镜像

```shell
cd ~/IdeaProjects/ricewines/home-deploy/chixuehuidocker/seen-page/ ; docker compose pull; docker compose down
```

## 启动

```shell
docker network create shared
```

```shell
docker compose up -d
```

## 停止

```shell
docker compose down
```