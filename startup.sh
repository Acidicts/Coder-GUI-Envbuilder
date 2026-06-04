#!/usr/bin/env bash
set -euo pipefail

export DISPLAY=:1
export XDG_RUNTIME_DIR="/tmp/runtime-coder"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

if ! pgrep -x Xvfb >/dev/null 2>&1; then
  Xvfb :1 -screen 0 1920x1080x24 -nolisten tcp > /tmp/xvfb.log 2>&1 &
  echo "Started Xvfb on ${DISPLAY}"
fi

if ! pgrep -x fluxbox >/dev/null 2>&1; then
  fluxbox > /tmp/fluxbox.log 2>&1 &
  echo "Started fluxbox"
fi

if ! pgrep -x x11vnc >/dev/null 2>&1; then
  x11vnc -display :1 -forever -shared -rfbport 5900 -localhost -nopw -noxrecord -noxfixes -noxdamage > /tmp/x11vnc.log 2>&1 &
  echo "Started x11vnc on localhost:5900"
fi

if ! pgrep -f "websockify.*6080" >/dev/null 2>&1; then
  websockify --web=/usr/share/novnc 127.0.0.1:6080 localhost:5900 > /tmp/novnc.log 2>&1 &
  echo "Started noVNC proxy on localhost:6080"
fi

if ! pgrep -f "code-server.*13337" >/dev/null 2>&1; then
  code-server \
    --bind-addr 0.0.0.0:13337 \
    --auth none \
    --disable-telemetry \
    /home/coder > /tmp/code-server.log 2>&1 &
  echo "Started code-server on :13337"
fi
