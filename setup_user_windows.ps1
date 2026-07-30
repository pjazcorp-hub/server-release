# setup_user_windows.ps1
# Photo Manager — User installer (Windows)
#
# What this does:
#   1. Install Docker Desktop (if not already installed)
#   2. Determine server port (8443, or next free port if occupied)
#   3. Add Windows Firewall inbound rule for that port
#   4. Create C:\pjazcorp\ data folder
#   5. Detect WiFi IP and generate .env
#   6. Pull and start server from Docker Hub

$ErrorActionPreference = "Stop"

# Installer folder (docker-compose.yml/.env は最初ここにある)
$installerDir = $PSScriptRoot

# --------------------------------------------------
# 0. compose固定位置の準備・既存ユーザーの移行
#    (Watchtower代替のupdaterコンポーネントが「どこのdocker-compose.yml/.envを見ればいいか」
#     を常に一定の場所から判断できるようにするため、ユーザーが解凍した任意フォルダではなく
#     固定位置に集約する)
# --------------------------------------------------
$fixedComposeDir = "C:\pjazcorp\compose"
New-Item -ItemType Directory -Force $fixedComposeDir | Out-Null

$envPath = Join-Path $fixedComposeDir ".env"
$oldEnvPath = Join-Path $installerDir ".env"
if (-not (Test-Path $envPath) -and (Test-Path $oldEnvPath)) {
    # 既存インストールの.env(JWT_SECRET等)を固定位置へ1回だけ移行する。
    # ここで新規発行してしまうとJWT_SECRETが変わり全端末の再ペアリングが必要になるため、
    # 必ず既存ファイルをコピーしてから以降の処理に進む。
    Copy-Item $oldEnvPath $envPath
}

function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}

Write-Host ""
Write-Host "  Photo Manager — Setup"
Write-Host "========================================"

# --------------------------------------------------
# 1. Docker Desktop
# --------------------------------------------------
Write-Host ""
Write-Host "==> Checking Docker Desktop..."
$dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
if ($dockerCmd) {
    Write-Host "    Docker already installed."
} else {
    Write-Host "    Installing Docker Desktop..."
    winget install --id Docker.DockerDesktop -e --accept-source-agreements --accept-package-agreements
    Update-SessionPath
    Write-Host ""
    Write-Host "    [!] Docker Desktop installed. Please RESTART your PC,"
    Write-Host "    [!] then run this installer again."
    Read-Host "Press Enter to exit"
    exit 0
}

Write-Host "==> Checking Docker daemon..."
docker info 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "    [!] Docker Desktop is not running."
    Write-Host "    [!] Please start Docker Desktop and wait for it to finish loading,"
    Write-Host "    [!] then run this installer again."
    Read-Host "Press Enter to exit"
    exit 1
}
Write-Host "    Docker is running."

# --------------------------------------------------
# 2. Determine server port
#    (reinstall-safe: 既存.envに設定済みならその値を再利用し、初回のみ空きポートを探す)
# --------------------------------------------------
Write-Host ""
Write-Host "==> Checking server port..."
$existingPort = ""
if (Test-Path $envPath) {
    $existingPort = (Get-Content $envPath | Select-String "SERVER_PORT=(.+)").Matches.Groups[1].Value
}

if ($existingPort) {
    $serverPort = [int]$existingPort
    Write-Host "    Using previously configured port: $serverPort"
} else {
    $preferredPort = 8443
    $serverPort = $null
    for ($p = $preferredPort; $p -lt ($preferredPort + 20); $p++) {
        if (-not (Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue)) {
            $serverPort = $p
            break
        }
    }
    if (-not $serverPort) {
        Write-Host ""
        Write-Host "    [!] No free port found in range $preferredPort-$($preferredPort + 19)."
        Read-Host "Press Enter to exit"
        exit 1
    }
    if ($serverPort -ne $preferredPort) {
        Write-Host "    [!] Port $preferredPort is already in use. Using port $serverPort instead."
    } else {
        Write-Host "    Port $serverPort is available."
    }
}

# --------------------------------------------------
# 3. Windows Firewall
# --------------------------------------------------
Write-Host ""
Write-Host "==> Configuring Windows Firewall (port $serverPort)..."
$ruleName = "PictureMng Server"
$existingRule = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
if ($existingRule) {
    $existingRule | Set-NetFirewallRule -Protocol TCP -LocalPort $serverPort | Out-Null
    Write-Host "    Firewall rule updated for port $serverPort."
} else {
    New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol TCP -LocalPort $serverPort -Action Allow | Out-Null
    Write-Host "    Firewall rule added for port $serverPort."
}

# --------------------------------------------------
# 4. Create data folder
# --------------------------------------------------
Write-Host ""
Write-Host "==> Creating data folder C:\pjazcorp\..."
New-Item -ItemType Directory -Force "C:\pjazcorp" | Out-Null
Write-Host "    Done."

# --------------------------------------------------
# 5. Generate .env
# --------------------------------------------------
Write-Host ""
Write-Host "==> Detecting local WiFi IP..."
# モバイルホットスポット(ICS, 192.168.137.x)やVPN/Hyper-V等の仮想アダプタを誤検出しないよう、
# 実際にデフォルトゲートウェイへ出て行くインターフェースのIPを使う。
$defaultRoute = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
    Sort-Object -Property RouteMetric |
    Select-Object -First 1

$localIP = $null
if ($defaultRoute) {
    $localIP = (Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $defaultRoute.InterfaceIndex -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notmatch "^169\.254\." } |
        Select-Object -First 1).IPAddress
}

if (-not $localIP) {
    $localIP = "127.0.0.1"
}
Write-Host "    IP: $localIP"

$wifiSSID = (netsh wlan show interfaces 2>$null | Select-String "^\s+SSID\s+:" | Select-Object -First 1) -replace "^\s+SSID\s+:\s*", ""
if (-not $wifiSSID) { $wifiSSID = "" }
Write-Host "    WiFi SSID: $wifiSSID"

# JWT_SECRET: keep existing value if already set (reinstall-safe)
$existingSecret = ""
if (Test-Path $envPath) {
    $existingSecret = (Get-Content $envPath | Select-String "JWT_SECRET=(.+)").Matches.Groups[1].Value
}
if (-not $existingSecret) {
    $existingSecret = -join ((65..90) + (97..122) + (48..57) | Get-Random -Count 32 | ForEach-Object { [char]$_ })
}

# WATCHTOWER_HTTP_API_TOKEN: api-server/watchtower間のみで使う内部トークンで、
# JWT_SECRETと違い外部に依存が残らないため、再インストール毎に毎回新規発行してよい。
$watchtowerToken = -join ((65..90) + (97..122) + (48..57) | Get-Random -Count 32 | ForEach-Object { [char]$_ })

@"
PJAZCORP_PATH=C:/pjazcorp
PJAZCORP_COMPOSE_PATH=C:/pjazcorp/compose
SERVER_IP=$localIP
SERVER_PORT=$serverPort
WIFI_SSID=$wifiSSID
JWT_SECRET=$existingSecret
WATCHTOWER_HTTP_API_TOKEN=$watchtowerToken
"@ | Set-Content $envPath -Encoding utf8
Write-Host "    .env generated."

# --------------------------------------------------
# 6. Pull image and start server
#    (docker-compose.ymlは常に最新をインストーラーフォルダから固定位置へコピーする。
#     以降のdocker-compose呼び出しは固定位置を対象に実行する)
# --------------------------------------------------
Write-Host ""
Write-Host "==> Pulling latest server image..."
Copy-Item (Join-Path $installerDir "docker-compose.yml") $fixedComposeDir -Force
Set-Location $fixedComposeDir
docker-compose pull
if ($LASTEXITCODE -ne 0) {
    Write-Host "    [!] Failed to pull image. Check your internet connection."
    Read-Host "Press Enter to exit"
    exit 1
}

Write-Host ""
Write-Host "==> Starting server..."
docker-compose up -d
if ($LASTEXITCODE -ne 0) {
    Write-Host "    [!] Failed to start server."
    Read-Host "Press Enter to exit"
    exit 1
}

# --------------------------------------------------
# 7. Trust the server certificate
#    (証明書をOSの信頼ストアに登録し、以後ブラウザの警告を出さないようにする)
# --------------------------------------------------
Write-Host ""
Write-Host "==> Trusting server certificate..."
$certPath = "C:\pjazcorp\sdata\cert.pem"
$certReady = $false
for ($i = 0; $i -lt 30; $i++) {
    if (Test-Path $certPath) { $certReady = $true; break }
    Start-Sleep -Seconds 1
}
if ($certReady) {
    # certutilを使う(Import-CertificateはRootストアへの登録時にOSのUI確認ダイアログを
    # 要求し、非対話的に完結できないため)。
    certutil -addstore -user -f "Root" $certPath | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "    Certificate trusted. Browsers on this PC won't show a security warning."
    } else {
        Write-Host "    [!] Failed to trust certificate automatically."
        Write-Host "    [!] You may see a one-time browser security warning when connecting."
    }
} else {
    Write-Host "    [!] Certificate not ready yet; skipping automatic trust."
    Write-Host "    [!] You may see a one-time browser security warning when connecting."
}

# --------------------------------------------------
# 8. Done
# --------------------------------------------------
Write-Host ""
Write-Host "========================================"
Write-Host "  Setup complete!"
Write-Host "  Open C:\pjazcorp\connect.html to see the QR code and server address."
Write-Host "========================================"
Read-Host "Press Enter to close"
