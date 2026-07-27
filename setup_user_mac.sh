#!/bin/bash
# setup_user_mac.sh
# Picture Manager Server — User installer (macOS)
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

echo ""
echo "  Picture Manager Server — Setup"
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
    echo "    [!] Opening Docker Desktop..."
    open /Applications/Docker.app
    echo "    [!] Please follow the on-screen instructions (e.g., accept terms, enter password)."
fi

echo "==> Checking Docker daemon..."
if ! docker info &>/dev/null; then
    echo "    [!] Docker is not fully running yet."
    echo "    [!] Waiting for Docker to start (this may take a few minutes)..."
    open /Applications/Docker.app 2>/dev/null || true
    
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
ENV_PATH="$INSTALLER_DIR/.env"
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
WIFI_SSID=$(networksetup -getairportnetwork en0 2>/dev/null | grep "Current Wi-Fi Network:" | sed 's/Current Wi-Fi Network: //' || true)
if [ -z "$WIFI_SSID" ]; then
    WIFI_SSID=$(networksetup -getairportnetwork en1 2>/dev/null | grep "Current Wi-Fi Network:" | sed 's/Current Wi-Fi Network: //' || true)
fi
echo "    WiFi SSID: $WIFI_SSID"

cat > "$ENV_PATH" <<EOF
PJAZCORP_PATH=/Users/Shared/pjazcorp
SERVER_IP=$LOCAL_IP
SERVER_PORT=$SERVER_PORT
WIFI_SSID=$WIFI_SSID
JWT_SECRET=$EXISTING_SECRET
WATCHTOWER_HTTP_API_TOKEN=$WATCHTOWER_TOKEN
EOF
echo "    .env generated."

# --------------------------------------------------
# 6. Pull image and start server
# --------------------------------------------------
echo ""
echo "==> Pulling latest server image..."
cd "$INSTALLER_DIR"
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
# connect.html の言語順序を「日本語 / 韓国語 / 英語」に並び替える
HTML_FILE="/Users/Shared/pjazcorp/connect.html"
if [ -f "$HTML_FILE" ]; then
python3 -c "
import sys
with open(sys.argv[1], 'r', encoding='utf-8') as f: text = f.read()
text = text.replace('접속 정보 / 接続情報 / Connection Info', '接続情報 / 접속 정보 / Connection Info')
text = text.replace('접속 주소 / 接続先アドレス / Server address', '接続先アドレス / 접속 주소 / Server address')
text = text.replace('(클릭하여 열기 / クリックして開く / click to open)', '(クリックして開く / 클릭하여 열기 / click to open)')
text = text.replace('PIN 번호 / PIN番号 / PIN code', 'PIN番号 / PIN 번호 / PIN code')
text = text.replace('지금 업데이트 확인 / 今すぐアップデート確認 / Check for update now', '今すぐアップデート確認 / 지금 업데이트 확인 / Check for update now')
text = text.replace('확인 중... / 確認中... / Checking...', '確認中... / 확인 중... / Checking...')
text = text.replace('업데이트를 확인했습니다. 새 버전이 있으면 잠시 후 서버가 자동으로 재시작됩니다. / アップデートを確認しました。新しいバージョンがあれば、まもなくサーバーが自動的に再起動します。 / Update check triggered. If a new version is available, the server will restart automatically shortly.', 'アップデートを確認しました。新しいバージョンがあれば、まもなくサーバーが自動的に再起動します。 / 업데이트를 확인했습니다. 새 버전이 있으면 잠시 후 서버가 자동으로 재시작됩니다. / Update check triggered. If a new version is available, the server will restart automatically shortly.')
text = text.replace('PIN이 이미 바뀌었을 수 있습니다. 이 페이지를 새로고침한 뒤 다시 시도하세요. / PINがすでに変わっている可能性があります。このページを再読み込みしてから再試行してください。 / The PIN may have changed already. Refresh this page and try again.', 'PINがすでに変わっている可能性があります。このページを再読み込みしてから再試行してください。 / PIN이 이미 바뀌었을 수 있습니다. 이 페이지를 새로고침한 뒤 다시 시도하세요. / The PIN may have changed already. Refresh this page and try again.')
text = text.replace('이 서버는 업데이트 확인 기능이 설정되어 있지 않습니다. 설치 프로그램을 다시 실행해주세요. / このサーバーはアップデート確認機能が設定されていません。インストーラーを再実行してください。 / Update check is not configured on this server. Please re-run the installer.', 'このサーバーはアップデート確認機能が設定されていません。インストーラーを再実行してください。 / 이 서버는 업데이트 확인 기능이 설정되어 있지 않습니다. 설치 프로그램을 다시 실행해주세요. / Update check is not configured on this server. Please re-run the installer.')
text = text.replace('확인에 실패했습니다. 다시 시도해 주세요. / 確認に失敗しました。もう一度お試しください。 / Check failed. Please try again.', '確認に失敗しました。もう一度お試しください。 / 확인에 실패했습니다. 다시 시도해 주세요. / Check failed. Please try again.')
text = text.replace('서버에 연결할 수 없습니다. 새 버전으로 재시작 중일 수 있습니다. / サーバーに接続できません。新しいバージョンで再起動中の可能性があります。 / Cannot reach the server. It may be restarting with a new version.', 'サーバーに接続できません。新しいバージョンで再起動中の可能性があります。 / 서버에 연결할 수 없습니다. 새 버전으로 재시작 중일 수 있습니다. / Cannot reach the server. It may be restarting with a new version.')
with open(sys.argv[1], 'w', encoding='utf-8') as f: f.write(text)
" "$HTML_FILE"
fi

# 自動でブラウザを開く
open "$HTML_FILE" 2>/dev/null || true

echo "Press Enter to close"
read -r
