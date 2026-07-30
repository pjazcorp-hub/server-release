#!/bin/bash
# setup_user_mac.sh
# Photo Manager — User installer (macOS)
#
# What this does:
#   1. Install Homebrew (if not already installed)
#   2. Install Docker Desktop (if not already installed)
#   3. Create /Users/Shared/pjazcorp/ data folder
#   4. Determine server port (8443, or next free port if occupied)
#   5. Detect WiFi IP and generate .env
#   6. Pull and start server from Docker Hub

set -e

INSTALLER_DIR="$(cd "$(dirname "$0")" && pwd)"

# --------------------------------------------------
# 0. compose固定位置の準備・既存ユーザーの移行
#    (Watchtower代替のupdaterコンポーネントが「どこのdocker-compose.yml/.envを見ればいいか」
#     を常に一定の場所から判断できるようにするため、ユーザーが解凍した任意フォルダではなく
#     固定位置に集約する)
# --------------------------------------------------
FIXED_COMPOSE_DIR="/Users/Shared/pjazcorp/compose"
sudo mkdir -p "$FIXED_COMPOSE_DIR"
sudo chmod 777 "$FIXED_COMPOSE_DIR"

ENV_PATH="$FIXED_COMPOSE_DIR/.env"
OLD_ENV_PATH="$INSTALLER_DIR/.env"
if [ ! -f "$ENV_PATH" ] && [ -f "$OLD_ENV_PATH" ]; then
    # 既存インストールの.env(JWT_SECRET等)を固定位置へ1回だけ移行する。
    # ここで新規発行してしまうとJWT_SECRETが変わり全端末の再ペアリングが必要になるため、
    # 必ず既存ファイルをコピーしてから以降の処理に進む。
    cp "$OLD_ENV_PATH" "$ENV_PATH"
fi

echo ""
echo "  Photo Manager — Setup"
echo "========================================"

# --------------------------------------------------
# 1. Homebrew
# --------------------------------------------------
echo ""
echo "==> Checking Homebrew..."
if ! command -v brew &>/dev/null; then
    echo "    Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
else
    echo "    Homebrew already installed."
fi

# --------------------------------------------------
# 2. Docker Desktop
# --------------------------------------------------
echo ""
echo "==> Checking Docker Desktop..."
if ! command -v docker &>/dev/null; then
    echo "    Installing Docker Desktop..."
    brew install --cask docker
    echo ""
    echo "    [!] Docker Desktop installed."
    echo "    [!] Please open Docker Desktop from Applications, wait for it to start,"
    echo "    [!] then run this installer again."
    open /Applications/Docker.app
    exit 0
fi

echo "==> Checking Docker daemon..."
if ! docker info &>/dev/null; then
    echo "    [!] Docker is not fully running yet."
    echo "    [!] Waiting for Docker to start (this may take a few minutes)..."
    open /Applications/Docker.app 2>/dev/null || true
    # 起動するまで3秒ごとに「.」を表示して待ち続けるループ
    while ! docker info &>/dev/null; do
        sleep 3
        echo -n "."
    done
    echo ""
fi
echo "    Docker is running."

# --------------------------------------------------
# 3. Create data folder
# --------------------------------------------------
echo ""
echo "==> Creating data folder /Users/Shared/pjazcorp/..."
sudo mkdir -p /Users/Shared/pjazcorp
sudo chmod 777 /Users/Shared/pjazcorp
echo "    Done."

# --------------------------------------------------
# 4. Determine server port
#    (reinstall-safe: 既存.envに設定済みならその値を再利用し、初回のみ空きポートを探す)
# --------------------------------------------------
echo ""
echo "==> Checking server port..."
EXISTING_PORT=""
if [ -f "$ENV_PATH" ]; then
    EXISTING_PORT=$(grep "SERVER_PORT=" "$ENV_PATH" | cut -d'=' -f2)
fi

if [ -n "$EXISTING_PORT" ]; then
    SERVER_PORT="$EXISTING_PORT"
    echo "    Using previously configured port: $SERVER_PORT"
else
    PREFERRED_PORT=8443
    SERVER_PORT=""
    for p in $(seq $PREFERRED_PORT $((PREFERRED_PORT + 19))); do
        if ! lsof -iTCP:"$p" -sTCP:LISTEN &>/dev/null; then
            SERVER_PORT="$p"
            break
        fi
    done
    if [ -z "$SERVER_PORT" ]; then
        echo "    [!] No free port found in range $PREFERRED_PORT-$((PREFERRED_PORT + 19))."
        read -r
        exit 1
    fi
    if [ "$SERVER_PORT" != "$PREFERRED_PORT" ]; then
        echo "    [!] Port $PREFERRED_PORT is already in use. Using port $SERVER_PORT instead."
    else
        echo "    Port $SERVER_PORT is available."
    fi
fi

# --------------------------------------------------
# 5. Generate .env
# --------------------------------------------------
echo ""
echo "==> Detecting local WiFi IP..."
LOCAL_IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || \
    ifconfig | grep "inet " | grep -v "127.0.0.1" | grep -v "169.254" | awk '{print $2}' | head -1)
[ -z "$LOCAL_IP" ] && LOCAL_IP="127.0.0.1"
echo "    IP: $LOCAL_IP"

# JWT_SECRET: 再インストール時も既存値を維持する
EXISTING_SECRET=""
if [ -f "$ENV_PATH" ]; then
    EXISTING_SECRET=$(grep "JWT_SECRET=" "$ENV_PATH" | cut -d'=' -f2)
fi
if [ -z "$EXISTING_SECRET" ]; then
    # head で切り出した後に tr が SIGPIPE で死ぬ問題を回避するため base64 経由で生成
    EXISTING_SECRET=$(head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32 || true)
fi

# WATCHTOWER_HTTP_API_TOKEN: api-server/watchtower間のみで使う内部トークンで、
# JWT_SECRETと違い外部に依存が残らないため、再インストール毎に毎回新規発行してよい。
WATCHTOWER_TOKEN=$(head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32 || true)

echo "==> Detecting WiFi SSID..."
WIFI_SSID=$(networksetup -getairportnetwork en0 2>/dev/null | sed 's/Current Wi-Fi Network: //' || true)
[ "$WIFI_SSID" = "You are not associated with an AirPort network." ] && WIFI_SSID=""
if [ -z "$WIFI_SSID" ]; then
    WIFI_SSID=$(networksetup -getairportnetwork en1 2>/dev/null | sed 's/Current Wi-Fi Network: //' || true)
    [ "$WIFI_SSID" = "You are not associated with an AirPort network." ] && WIFI_SSID=""
fi
echo "    WiFi SSID: $WIFI_SSID"

cat > "$ENV_PATH" <<EOF
PJAZCORP_PATH=/Users/Shared/pjazcorp
PJAZCORP_COMPOSE_PATH=/Users/Shared/pjazcorp/compose
SERVER_IP=$LOCAL_IP
SERVER_PORT=$SERVER_PORT
WIFI_SSID=$WIFI_SSID
JWT_SECRET=$EXISTING_SECRET
WATCHTOWER_HTTP_API_TOKEN=$WATCHTOWER_TOKEN
EOF
echo "    .env generated."

# --------------------------------------------------
# 6. Pull image and start server
#    (docker-compose.ymlは常に最新をインストーラーフォルダから固定位置へコピーする。
#     以降のdocker compose呼び出しは固定位置を対象に実行する)
# --------------------------------------------------
echo ""
echo "==> Pulling latest server image..."
cp "$INSTALLER_DIR/docker-compose.yml" "$FIXED_COMPOSE_DIR/docker-compose.yml"
cd "$FIXED_COMPOSE_DIR"
docker compose pull

echo ""
echo "==> Starting server..."
docker compose up -d

# --------------------------------------------------
# 7. Trust the server certificate
#    (証明書をOSのキーチェーンに登録し、以後ブラウザの警告を出さないようにする)
# --------------------------------------------------
echo ""
echo "==> Trusting server certificate..."
CERT_PATH="/Users/Shared/pjazcorp/sdata/cert.pem"
CERT_READY=0
# 最大30秒間、1秒ごとに証明書ファイルが作られたかチェックするループ
for i in $(seq 1 30); do
    if [ -f "$CERT_PATH" ]; then CERT_READY=1; break; fi
    sleep 1
done
if [ "$CERT_READY" = "1" ]; then
    if security add-trusted-cert -p ssl -k "$HOME/Library/Keychains/login.keychain-db" "$CERT_PATH" 2>/dev/null; then
        echo "    Certificate trusted. Browsers on this Mac won't show a security warning."
    else
        echo "    [!] Failed to trust certificate automatically."
        echo "    [!] You may see a one-time browser security warning when connecting."
    fi
else
    echo "    [!] Certificate not ready yet; skipping automatic trust."
    echo "    [!] You may see a one-time browser security warning when connecting."
fi

# --------------------------------------------------
# 8. Done
# --------------------------------------------------
echo ""
echo "========================================"
echo "  Setup complete!"
echo "  Open /Users/Shared/pjazcorp/connect.html to see the QR code and server address."
echo "========================================"
echo ""
echo "Press Enter to close"
read -r
