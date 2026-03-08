---
display_name: Ubuntu VM (libvirt)
description: Provision Ubuntu Server virtual machines on a KVM/QEMU host using libvirt
icon: ../../../site/static/icon/ubuntu.svg
maintainer_github: coder
verified: true
tags: [vm, linux, libvirt, kvm, ubuntu]
---

# Ubuntu Server VM (libvirt/KVM)

Provision Ubuntu Server virtual machines as [Coder workspaces](https://coder.com/docs) on a KVM/QEMU host using the libvirt Terraform provider.

This template is ideal for running Coder on a bare-metal VPS or dedicated server where you want to provision isolated virtual machine workspaces.

## Prerequisites

1. A host machine (VPS or dedicated server) running Linux with KVM/QEMU and libvirt installed:

   ```shell
   sudo apt update && sudo apt install -y qemu-kvm libvirt-daemon-system libvirt-clients bridge-utils virtinst
   ```

2. Ensure the Coder user has access to the libvirt socket:

   ```shell
   sudo usermod -aG libvirt coder
   ```

3. Create a libvirt storage pool for Coder workspaces:

   ```shell
   sudo virsh pool-define-as coder dir --target /var/lib/libvirt/coder
   sudo virsh pool-build coder
   sudo virsh pool-start coder
   sudo virsh pool-autostart coder
   ```

4. Ensure the default network is active:

   ```shell
   sudo virsh net-start default
   sudo virsh net-autostart default
   ```

## Usage

1. Run `coder templates init -id libvirt-ubuntu`
2. Modify the template to match your host configuration (storage pool, network, URI)
3. Push the template: `coder templates push`

## Configuration

The template supports the following parameters:

- **Ubuntu Version**: Choose between Ubuntu 24.04 LTS or 22.04 LTS cloud images
- **CPU Cores**: 1–8 vCPUs per workspace
- **Memory**: 1–16 GiB RAM per workspace
- **Disk Size**: 10–100 GiB storage per workspace

## Architecture

```text
┌──────────────────────────────┐
│       VPS / Bare Metal       │
│                              │
│  ┌────────────────────────┐  │
│  │   libvirt / KVM Host   │  │
│  │                        │  │
│  │  ┌──────┐  ┌──────┐   │  │
│  │  │ VM 1 │  │ VM 2 │   │  │
│  │  │Ubuntu│  │Ubuntu│   │  │
│  │  │Agent │  │Agent │   │  │
│  │  └──────┘  └──────┘   │  │
│  └────────────────────────┘  │
│                              │
│  ┌────────────────────────┐  │
│  │     Coder Server       │  │
│  └────────────────────────┘  │
└──────────────────────────────┘
```

## Extending this template

See the [dmacvicar/libvirt](https://registry.terraform.io/providers/dmacvicar/libvirt/latest/docs) Terraform provider documentation to add the following features to your Coder template:

- Custom networks and bridge configurations
- GPU passthrough
- Additional storage volumes
- Snapshots and backups

We also welcome contributions!
