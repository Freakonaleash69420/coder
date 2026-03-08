terraform {
  required_providers {
    coder = {
      source = "coder/coder"
    }
    libvirt = {
      source = "dmacvicar/libvirt"
    }
  }
}

provider "libvirt" {
  # The URI can be changed to connect to a remote libvirt host.
  # See https://libvirt.org/uri.html for connection URI formats.
  uri = "qemu:///system"
}

data "coder_provisioner" "me" {}
data "coder_workspace" "me" {}
data "coder_workspace_owner" "me" {}

data "coder_parameter" "ubuntu_version" {
  name         = "ubuntu_version"
  display_name = "Ubuntu Version"
  description  = "The Ubuntu release to use for the workspace VM."
  default      = "ubuntu-24.04"
  icon         = "/icon/ubuntu.svg"
  mutable      = false
  option {
    name  = "Ubuntu 24.04 LTS (Noble Numbat)"
    value = "ubuntu-24.04"
  }
  option {
    name  = "Ubuntu 22.04 LTS (Jammy Jellyfish)"
    value = "ubuntu-22.04"
  }
}

data "coder_parameter" "cpu" {
  name         = "cpu"
  display_name = "CPU Cores"
  description  = "The number of virtual CPU cores for the workspace (1-8)."
  type         = "number"
  default      = "2"
  mutable      = true
  validation {
    min = 1
    max = 8
  }
}

data "coder_parameter" "memory" {
  name         = "memory"
  display_name = "Memory (GiB)"
  description  = "The amount of RAM to allocate to the workspace in GiB (1-16)."
  type         = "number"
  default      = "2"
  icon         = "/icon/memory.svg"
  mutable      = true
  validation {
    min = 1
    max = 16
  }
}

data "coder_parameter" "disk_size" {
  name         = "disk_size"
  display_name = "Disk Size (GiB)"
  description  = "The size of the root disk for the workspace in GiB (10-100)."
  type         = "number"
  default      = "20"
  mutable      = false
  validation {
    min = 10
    max = 100
  }
}

locals {
  hostname = lower(data.coder_workspace.me.name)
  username = lower(data.coder_workspace_owner.me.name)

  # Map parameter values to Ubuntu cloud image URLs.
  cloud_image_urls = {
    "ubuntu-24.04" = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
    "ubuntu-22.04" = "https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
  }
  cloud_image_url = local.cloud_image_urls[data.coder_parameter.ubuntu_version.value]
}

resource "coder_agent" "main" {
  count = data.coder_workspace.me.start_count
  arch  = "amd64"
  os    = "linux"
  dir   = "/home/${local.username}"

  metadata {
    key          = "cpu"
    display_name = "CPU Usage"
    interval     = 5
    timeout      = 5
    script       = "coder stat cpu"
  }
  metadata {
    key          = "memory"
    display_name = "Memory Usage"
    interval     = 5
    timeout      = 5
    script       = "coder stat mem"
  }
  metadata {
    key          = "disk"
    display_name = "Disk Usage"
    interval     = 600
    timeout      = 30
    script       = "coder stat disk --path $HOME"
  }
}

# See https://registry.coder.com/modules/coder/code-server
module "code-server" {
  count  = data.coder_workspace.me.start_count
  source = "registry.coder.com/modules/code-server/coder"

  # This ensures that the latest non-breaking version of the module
  # gets downloaded. You can also pin the module version to prevent
  # breaking changes in production.
  version = "~> 1.0"

  agent_id = coder_agent.main[0].id
  order    = 1
}

resource "libvirt_pool" "workspace" {
  name = "coder-${data.coder_workspace.me.id}"
  type = "dir"
  target {
    path = "/var/lib/libvirt/coder/${data.coder_workspace.me.id}"
  }
}

resource "libvirt_volume" "base" {
  name   = "coder-${data.coder_workspace.me.id}-base.qcow2"
  pool   = libvirt_pool.workspace.name
  source = local.cloud_image_url
  format = "qcow2"
}

resource "libvirt_volume" "root" {
  name           = "coder-${data.coder_workspace.me.id}-root.qcow2"
  pool           = libvirt_pool.workspace.name
  base_volume_id = libvirt_volume.base.id
  format         = "qcow2"
  size           = data.coder_parameter.disk_size.value * 1024 * 1024 * 1024 # GiB to bytes
}

data "template_file" "cloud_init" {
  template = file("${path.module}/cloud-init/cloud-config.yaml.tftpl")
  vars = {
    hostname         = local.hostname
    username         = local.username
    init_script      = try(base64encode(coder_agent.main[0].init_script), "")
    coder_agent_token = try(coder_agent.main[0].token, "")
  }
}

resource "libvirt_cloudinit_disk" "init" {
  name      = "coder-${data.coder_workspace.me.id}-init.iso"
  pool      = libvirt_pool.workspace.name
  user_data = data.template_file.cloud_init.rendered
}

resource "libvirt_domain" "workspace" {
  name   = "coder-${data.coder_workspace_owner.me.name}-${data.coder_workspace.me.name}"
  memory = data.coder_parameter.memory.value * 1024 # GiB to MiB
  vcpu   = data.coder_parameter.cpu.value

  cloudinit = libvirt_cloudinit_disk.init.id

  cpu {
    mode = "host-passthrough"
  }

  network_interface {
    network_name   = "default"
    wait_for_lease = true
  }

  disk {
    volume_id = libvirt_volume.root.id
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "vnc"
    listen_type = "address"
  }

  # Prevent Terraform from recreating the VM when attributes change
  # that do not require replacement.
  lifecycle {
    ignore_changes = [
      cloudinit,
    ]
  }
}

resource "coder_metadata" "workspace_info" {
  count       = data.coder_workspace.me.start_count
  resource_id = libvirt_domain.workspace.id
  item {
    key   = "ubuntu version"
    value = data.coder_parameter.ubuntu_version.value
  }
  item {
    key   = "cpu cores"
    value = "${data.coder_parameter.cpu.value} vCPU"
  }
  item {
    key   = "memory"
    value = "${data.coder_parameter.memory.value} GiB"
  }
  item {
    key   = "disk size"
    value = "${data.coder_parameter.disk_size.value} GiB"
  }
}
