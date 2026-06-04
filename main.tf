terraform {
  required_providers {
    coder = {
      source = "coder/coder"
    }
    docker = {
      source = "kreuzwerker/docker"
    }
    local = {
      source = "hashicorp/local"
    }
  }
}

provider "coder" {}
provider "docker" {}

data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

# Some Coder template flows only upload Terraform files, which means build
# artifacts like `Dockerfile` / `startup.sh` can be missing at runtime. Make the
# template self-contained by generating those files when needed.
locals {
  embedded_dockerfile = <<-EOT
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ARG CODE_SERVER_VERSION=4.123.0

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
    curl -fsSL "https://github.com/coder/code-server/releases/download/v${CODE_SERVER_VERSION}/code-server-${CODE_SERVER_VERSION}-linux-${ARCH}.tar.gz" -o /tmp/code-server.tar.gz; \
    tar -xzf /tmp/code-server.tar.gz -C /opt; \
    ln -s "/opt/code-server-${CODE_SERVER_VERSION}-linux-${ARCH}/bin/code-server" /usr/local/bin/code-server; \
    rm -f /tmp/code-server.tar.gz

RUN mkdir -p /usr/share/novnc \
    && curl -fsSL https://github.com/novnc/noVNC/archive/refs/tags/v1.5.0.tar.gz \
      | tar -xz --strip-components=1 -C /usr/share/novnc

RUN useradd -m -s /bin/bash coder

COPY startup.sh /usr/local/bin/startup.sh
RUN chmod +x /usr/local/bin/startup.sh

WORKDIR /home/coder
EOT

  embedded_startup_sh = <<-EOT
#!/usr/bin/env bash
set -euo pipefail

export DISPLAY=:1
export XDG_RUNTIME_DIR="/tmp/runtime-coder"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

if ! pgrep -x Xvfb >/dev/null 2>&1; then
  Xvfb :1 -screen 0 1920x1080x24 -ac -nolisten tcp > /tmp/xvfb.log 2>&1 &
fi

if ! pgrep -x fluxbox >/dev/null 2>&1; then
  fluxbox > /tmp/fluxbox.log 2>&1 &
fi

if ! pgrep -x x11vnc >/dev/null 2>&1; then
  x11vnc -display :1 -forever -shared -rfbport 5900 -nopw -noxrecord -noxfixes -noxdamage > /tmp/x11vnc.log 2>&1 &
fi

if ! pgrep -f "websockify.*6080" >/dev/null 2>&1; then
  websockify --web=/usr/share/novnc 6080 localhost:5900 > /tmp/novnc.log 2>&1 &
fi

if ! pgrep -f "code-server.*13337" >/dev/null 2>&1; then
  code-server \
    --bind-addr 0.0.0.0:13337 \
    --auth none \
    --disable-telemetry \
    /home/coder > /tmp/code-server.log 2>&1 &
fi
EOT

  dockerfile_content = fileexists("${path.module}/Dockerfile") ? file("${path.module}/Dockerfile") : local.embedded_dockerfile
  startup_sh_content = fileexists("${path.module}/startup.sh") ? file("${path.module}/startup.sh") : local.embedded_startup_sh
}

resource "local_file" "dockerfile" {
  filename = "${path.module}/Dockerfile"
  content  = local.dockerfile_content
}

resource "local_file" "startup_sh" {
  filename        = "${path.module}/startup.sh"
  content         = local.startup_sh_content
  file_permission = "0755"
}

# Reasonable defaults for a browser IDE + GUI toolkit workflow.
data "coder_parameter" "cpu" {
  name         = "cpu"
  display_name = "vCPU"
  type         = "number"
  default      = 2
  mutable      = true
  icon         = "/icon/cpu.svg"
  order        = 1
}

data "coder_parameter" "memory_gb" {
  name         = "memory_gb"
  display_name = "Memory (GB)"
  type         = "number"
  default      = 4
  mutable      = true
  icon         = "/icon/memory.svg"
  order        = 2
}

# Docker volume size isn't directly enforced by this template, but this provides
# a clear default expectation for GUI-capable workspaces.
data "coder_parameter" "disk_gb" {
  name         = "disk_gb"
  display_name = "Disk (GB)"
  type         = "number"
  default      = 20
  mutable      = true
  icon         = "/icon/database.svg"
  order        = 3
}

resource "coder_agent" "main" {
  arch = "arm64"
  os   = "linux"

  startup_script = local.startup_sh_content

  metadata {
    display_name = "CPU"
    key          = "cpu"
    script       = "echo ${data.coder_parameter.cpu.value}"
    interval     = 600
    timeout      = 5
  }

  metadata {
    display_name = "Memory"
    key          = "memory"
    script       = "echo ${data.coder_parameter.memory_gb.value}GB"
    interval     = 600
    timeout      = 5
  }

  metadata {
    display_name = "Disk"
    key          = "disk"
    script       = "echo ${data.coder_parameter.disk_gb.value}GB"
    interval     = 600
    timeout      = 5
  }
}

resource "coder_app" "code_server" {
  agent_id     = coder_agent.main.id
  slug         = "code-server"
  display_name = "code-server"
  icon         = "/icon/code.svg"
  subdomain    = true
  share        = "owner"
  url          = "http://localhost:13337/?folder=/home/coder"

  healthcheck {
    url       = "http://localhost:13337/healthz"
    interval  = 5
    threshold = 6
  }
}

resource "coder_app" "gui" {
  agent_id     = coder_agent.main.id
  slug         = "gui"
  display_name = "GUI (noVNC)"
  icon         = "/icon/desktop.svg"
  subdomain    = true
  share        = "owner"
  url          = "http://localhost:6080/vnc.html?autoconnect=true&resize=remote"

  healthcheck {
    url       = "http://localhost:6080/vnc.html"
    interval  = 5
    threshold = 6
  }
}

resource "docker_volume" "home" {
  name = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}-home"
}

resource "docker_image" "workspace" {
  name = "coder-gui-envbuilder-${data.coder_workspace.me.id}"

  depends_on = [local_file.dockerfile, local_file.startup_sh]

  build {
    context    = path.module
    dockerfile = local_file.dockerfile.filename
    platform   = "linux/arm64"
  }
}

resource "docker_container" "workspace" {
  count = data.coder_workspace.me.start_count

  image    = docker_image.workspace.image_id
  name     = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}"
  hostname = data.coder_workspace.me.name
  user     = "coder"

  entrypoint = ["sh", "-c", coder_agent.main.init_script]

  env = [
    "CODER_AGENT_TOKEN=${coder_agent.main.token}",
    "CODER_WORKSPACE_NAME=${data.coder_workspace.me.name}",
    "CODER_WORKSPACE_OWNER=${data.coder_workspace_owner.me.name}",
  ]

  cpus   = data.coder_parameter.cpu.value
  memory = data.coder_parameter.memory_gb.value * 1024 * 1024 * 1024

  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home.name
  }
}
