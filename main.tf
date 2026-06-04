terraform {
  required_providers {
    coder = {
      source = "coder/coder"
    }
    docker = {
      source = "kreuzwerker/docker"
    }
  }
}

provider "coder" {}
provider "docker" {}

locals {
  # Binary units conversion (GiB -> bytes) used by Docker memory limits.
  bytes_per_gb = 1073741824
}

data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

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

  startup_script = file("${path.module}/startup.sh")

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

  build {
    context    = path.module
    dockerfile = "${path.module}/Dockerfile"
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
  memory = data.coder_parameter.memory_gb.value * local.bytes_per_gb

  volumes {
    container_path = "/home/coder"
    volume_name    = docker_volume.home.name
  }
}
