#!/bin/bash
set -euo pipefail

KIOSK_URL="${KIOSK_URL:-about:blank}"
RESOLUTION="${RESOLUTION:-1920x1080}"
RDP_PORT="${RDP_PORT:-3389}"
WEB_RDP_PORT="${WEB_RDP_PORT:-8080}"
DISPLAY=":10"
COLOR_DEPTH=16

export DISPLAY

mkdir -p /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix

mkdir -p /run/dbus
dbus-daemon --system --fork 2>/dev/null || true

mkdir -p /run/user/1000
chown kiosk:kiosk /run/user/1000
chmod 700 /run/user/1000

if [ ! -f /etc/xrdp/cert.pem ] || [ ! -f /etc/xrdp/key.pem ]; then
    openssl req -x509 -newkey rsa:2048 \
        -keyout /etc/xrdp/key.pem -out /etc/xrdp/cert.pem \
        -days 3650 -nodes -subj "/CN=kiosk-rdp"
    chmod 640 /etc/xrdp/key.pem
fi

echo "kiosk:kiosk" | chpasswd

echo "[entrypoint] Starting Xvfb (${RESOLUTION}x${COLOR_DEPTH})..."
Xvfb ${DISPLAY} -screen 0 ${RESOLUTION}x${COLOR_DEPTH} -ac -nolisten tcp &
XVFB_PID=$!
sleep 1

VNC_PASSWORD="${VNC_PASSWORD:-kiosk}"

echo "[entrypoint] Starting x11vnc..."
x11vnc -display ${DISPLAY} -forever -shared -passwd "${VNC_PASSWORD}" -rfbport 5910 -q &
X11VNC_PID=$!
sleep 1

echo "[entrypoint] Starting openbox..."
su -s /bin/bash kiosk -c "DISPLAY=${DISPLAY} openbox --config-file /etc/xrdp/openbox-rc.xml" &
sleep 1

echo "[entrypoint] Configuring xrdp..."
cat > /etc/xrdp/xrdp.ini << XRDPEOF
[Globals]
ini_version=1
port=3389
use_vsock=false
security_layer=negotiate
certificate=/etc/xrdp/cert.pem
key_file=/etc/xrdp/key.pem
crypt_level=high
channel_code=1
max_bpp=16
fork=true
tcp_nodelay=true
tcp_keepalive=true
autorun=VNC

[Logging]
LogFile=xrdp.log
LogLevel=INFO
EnableSyslog=false

[Channels]
rdpdr=true
rdpsnd=true
drdynvc=true
cliprdr=true
rail=false

[VNC]
name=VNC
lib=libvnc.so
username=na
password=${VNC_PASSWORD}
ip=127.0.0.1
port=5910
delay_ms=2000
XRDPEOF

echo "[entrypoint] Starting xrdp on port ${RDP_PORT}..."
xrdp --nodaemon --port "${RDP_PORT}" &
XRDP_PID=$!
sleep 1

echo "[entrypoint] Starting noVNC on port ${WEB_RDP_PORT}..."
cp /opt/noVNC-index.html /usr/share/novnc/index.html
websockify --web=/usr/share/novnc ${WEB_RDP_PORT} localhost:5910 &
NOVNC_PID=$!

mkdir -p /home/kiosk/.config/BraveSoftware/Brave-Browser/Default
cat > /home/kiosk/.config/BraveSoftware/Brave-Browser/Default/Preferences << 'PREFS'
{
  "brave": {
    "rewards": {"enabled": false},
    "new_tab_page": {"show_brave_news": false},
    "welcome_page_shown": true,
    "shields": {"advanced_view_enabled": true, "stats_badge_visible": false},
    "shields_tooltip": {"shown": true, "count": 10},
    "brave_shields_first_use_dialog_shown": true
  },
  "browser": {
    "has_seen_welcome_page": true,
    "show_home_button": false,
    "custom_chrome_frame": false
  },
  "bookmark_bar": {"show_on_all_tabs": false},
  "privacy_sandbox": {"m1": {"prompt_suppressed": 4}},
  "profile": {"default_content_setting_values": {"notifications": 2}},
  "session": {"restore_on_startup": 4},
  "intl": {"accept_languages": "en-US,en", "selected_languages": "en-US,en"}
}
PREFS
cat > /home/kiosk/.config/BraveSoftware/Brave-Browser/First\ Run << 'EOF'
EOF
cat > /home/kiosk/.config/BraveSoftware/Brave-Browser/Local\ State << 'LOCALSTATE'
{
  "browser": {"enabled_labs_experiments": []},
  "brave": {"p3a": {"enabled": false}, "stats": {"reporting_enabled": false}}
}
LOCALSTATE
chown -R kiosk:kiosk /home/kiosk/.config/BraveSoftware

echo "[entrypoint] Starting Brave browser (${KIOSK_URL})..."
su -s /bin/bash kiosk -c "\
    export DISPLAY=${DISPLAY}
    export XDG_RUNTIME_DIR=/run/user/1000
    export LANGUAGE=en_US.UTF-8
    export LANG=en_US.UTF-8
    export LC_ALL=en_US.UTF-8
    exec brave-browser \
        --lang=en-US \
        --accept-lang=en-US,en \
        --start-maximized \
        --no-first-run \
        --disable-translate \
        --disable-infobars \
        --disable-session-crashed-bubble \
        --disable-features=TranslateUI,BraveRewards,BraveNews,BraveWallet,PrivacySandboxSettings4 \
        --no-sandbox \
        --test-type \
        --disable-dev-shm-usage \
        --disable-gpu \
        --noerrdialogs \
        --force-device-scale-factor=1 \
        --window-position=0,0 \
        --window-size=1920,1080 \
        '${KIOSK_URL}'" &
BRAVE_PID=$!

sleep 4
if [ "${USE_TOR:-false}" = "true" ]; then
    echo "[entrypoint] Opening Tor private window..."
    DISPLAY=${DISPLAY} xdotool key alt+shift+n
    sleep 2
    echo "[entrypoint] Closing regular window..."
    DISPLAY=${DISPLAY} xdotool search --name "${KIOSK_URL}" windowactivate --sync key ctrl+shift+w 2>/dev/null || true
fi

echo "[entrypoint] All services started."
echo "[entrypoint] RDP: localhost:${RDP_PORT}"
echo "[entrypoint] Web: http://localhost:${WEB_RDP_PORT}"

while kill -0 $BRAVE_PID 2>/dev/null; do
    sleep 2
done

echo "[entrypoint] Brave exited. Shutting down..."
kill $XRDP_PID $X11VNC_PID $XVFB_PID $NOVNC_PID 2>/dev/null || true
exit 0
