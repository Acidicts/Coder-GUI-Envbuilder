FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    dbus-x11 \
    fluxbox \
    git \
    procps \
    python3 \
    python3-pip \
    python3-tk \
    websockify \
    x11vnc \
    xvfb \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    ARCH="$(dpkg --print-architecture)"; \
    case "$ARCH" in amd64|arm64) ;; *) echo "Unsupported architecture: $ARCH" && exit 1 ;; esac; \
    VERSION="$(curl -fsSIL https://github.com/coder/code-server/releases/latest | awk -F'/tag/v' 'tolower($1) ~ /^location: / {print $2}' | tr -d '\r' | head -n1)"; \
    curl -fsSL "https://github.com/coder/code-server/releases/download/v${VERSION}/code-server-${VERSION}-linux-${ARCH}.tar.gz" -o /tmp/code-server.tar.gz; \
    tar -xzf /tmp/code-server.tar.gz -C /opt; \
    ln -s "/opt/code-server-${VERSION}-linux-${ARCH}/bin/code-server" /usr/local/bin/code-server; \
    rm -f /tmp/code-server.tar.gz

RUN mkdir -p /usr/share/novnc \
    && curl -fsSL https://github.com/novnc/noVNC/archive/refs/tags/v1.5.0.tar.gz \
      | tar -xz --strip-components=1 -C /usr/share/novnc

RUN useradd -m -s /bin/bash coder

COPY startup.sh /usr/local/bin/startup.sh
RUN chmod +x /usr/local/bin/startup.sh

WORKDIR /home/coder
