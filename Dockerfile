# Stage 1: Runtime — Xvfb + xrdp + openbox + Brave
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        xvfb \
        x11vnc \
        xrdp \
        openbox \
        xdotool \
        xauth \
        openssl \
        dbus \
        dbus-x11 \
        libdbus-1-3 \
        libnss3 \
        libatk1.0-0 \
        libatk-bridge2.0-0 \
        libcups2 \
        libdrm2 \
        libgbm1 \
        libgtk-3-0 \
        libasound2 \
        libxcomposite1 \
        libxdamage1 \
        libxrandr2 \
        libxfixes3 \
        libpango-1.0-0 \
        libcairo2 \
        libx11-xcb1 \
        fonts-liberation \
        fonts-dejavu-core \
        ca-certificates \
        curl \
        gnupg \
        procps \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg \
        https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/brave-browser-archive-keyring.gpg] https://brave-browser-apt-release.s3.brave.com/ stable main" \
        > /etc/apt/sources.list.d/brave-browser-release.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends brave-browser && \
    rm -rf /var/lib/apt/lists/*

RUN apt-get update && apt-get install -y --no-install-recommends \
        python3 python3-numpy novnc websockify \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m -s /bin/bash -u 1000 -G audio,video,ssl-cert kiosk && \
    mkdir -p /home/kiosk/.config /tmp/.X11-unix && \
    chmod 1777 /tmp/.X11-unix && \
    chown -R kiosk:kiosk /home/kiosk

COPY openbox-rc.xml /etc/xrdp/openbox-rc.xml
COPY noVNC-index.html /opt/noVNC-index.html
COPY entrypoint.sh /usr/local/bin/entrypoint.sh

RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 3389 5910 8080

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
