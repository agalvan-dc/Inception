# 14 — Vagrant: Fedora/Ubuntu on AMD64 and ARM64

The repository `Vagrantfile` creates the Linux VM required by Inception. It is designed
to work on:

- **Fedora** x86_64 (AMD64) and aarch64 (ARM64)
- **Ubuntu / Debian** x86_64 (AMD64) and aarch64 (ARM64)

using **KVM + libvirt** as the provider (not VirtualBox).

> **No sudo or small home quota?** Use [`Vagrantfile.ubuntu`](15-vagrant-virtualbox.md)
> instead: Ubuntu guest on VirtualBox, no root on the host, with the box and disk stored
> under `/sgoinfre`. The Makefile targets `vm-up`, `ssh`, and `deploy` use it. This file
> stays the libvirt option for native AMD64/ARM64 hosts.

---

## Important: VM specifications

The Inception subject says the project must be done **on a virtual machine**, but it
**does not define numeric specifications** (RAM, vCPU count, disk size). The Vagrantfile
therefore uses practical defaults:

| Resource | Default | Override |
| :--- | :---: | :--- |
| vCPUs | 2 | `INCEPTION_VM_CPUS` |
| RAM | 4096 MB | `INCEPTION_VM_MEMORY` |
| Disk | 20 GB | `INCEPTION_DISK_GB` |
| Guest OS | Debian 12 | `INCEPTION_BOX` |

Why these values:

- MariaDB + php-fpm + NGINX + Docker need more than 1 GB to build images comfortably.
- 4 GB leaves room for `docker compose build` and a browser in the host.
- 20 GB is enough for images, volumes, and logs without being wasteful.
- Debian 12 is a stable, multi-architecture base with a reliable Docker repository. The
  guest OS is independent of the container base images; your containers can still use
  Alpine or Debian as required.

If your host has little RAM, use `INCEPTION_VM_MEMORY=2048`. If you have plenty, use 8192.

---

## Architecture strategy

| Host architecture | Default box | Why |
| :--- | :--- | :--- |
| x86_64 / AMD64 | `roboxes-x64/debian12` | Single-arch, no ambiguity |
| aarch64 / ARM64 | `roboxes-a64/debian12` | Single-arch ARM64, native KVM |

Using **single-architecture** boxes avoids the Vagrant < 2.4 problem where a multi-arch
box can download the wrong architecture. On Vagrant >= 2.4 the Vagrantfile also sets
`config.vm.box_architecture = :auto` for multi-arch overrides.

The guest is **native** on each host. Do not run an AMD64 box on ARM64 (or vice versa) with
QEMU emulation unless you really must: it is slow and can hit `exec format error` when
building images.

---

## Host prerequisites

### Ubuntu / Debian host

```bash
sudo apt update
sudo apt install -y \
  qemu-kvm libvirt-daemon-system libvirt-clients \
  ebtables dnsmasq-base \
  libxslt1-dev libxml2-dev libvirt-dev zlib1g-dev ruby-dev \
  build-essential rsync
sudo usermod -aG libvirt,kvm "$USER"
sudo systemctl enable --now libvirtd
vagrant plugin install vagrant-libvirt
```

Log out and back in (or run `newgrp libvirt`) so group membership applies.

### Fedora host

```bash
sudo dnf install -y @virtualization \
  libvirt-devel ruby-devel gcc gcc-c++ make rsync
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt,kvm "$USER"
vagrant plugin install vagrant-libvirt
```

Log out and back in.

### Verify the host

```bash
virsh version
virsh net-list --all
ls -l /dev/kvm
groups | grep -E 'libvirt|kvm'
vagrant plugin list | grep vagrant-libvirt
```

- `virsh` works without `sudo`.
- `/dev/kvm` exists.
- `vagrant-libvirt` is listed.
- Your user is in `libvirt` and `kvm`.

If `/dev/kvm` is missing, enable virtualization in the BIOS/UEFI or use
`INCEPTION_LIBVIRT_DRIVER=qemu` (slow, but works for a fallback).

---

## Usage

Set your 42 login so the data path and domain match the subject. This login ends
with a hyphen, so keep it quoted:

```bash
INCEPTION_LOGIN='agalvan-' vagrant up --provider=libvirt
INCEPTION_LOGIN='agalvan-' vagrant ssh
```

With this login the resulting values are:

| Item | Value |
| :--- | :--- |
| Login | `agalvan-` |
| Domain | `agalvan-.42.fr` |
| Data path | `/home/agalvan-/data` |

> DNS labels normally cannot end with a hyphen. `/etc/hosts` and local resolution
> usually accept it, but if a browser or client refuses the domain, confirm the
> exact login with 42 and override `INCEPTION_DOMAIN` if needed.

Inside the VM:

```bash
cd /vagrant
make
```

The Vagrantfile creates:

```text
/home/<login>/data/mariadb
/home/<login>/data/wordpress
```

and adds the domain to the **guest** `/etc/hosts`.

### Add the domain to the HOST `/etc/hosts`

The browser runs on the host, so the host must resolve the domain to the VM IP:

```text
192.168.121.60   <login>.42.fr
```

On Fedora/Ubuntu:

```bash
echo "192.168.121.60 <login>.42.fr" | sudo tee -a /etc/hosts
```

Then open `https://<login>.42.fr` and accept the self-signed certificate warning.

---

## Environment variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `INCEPTION_LOGIN` | `login` | 42 login; creates `/home/<login>/data` |
| `INCEPTION_DOMAIN` | `<login>.42.fr` | Domain in the guest `/etc/hosts` |
| `INCEPTION_VM_IP` | `192.168.121.60` | Private network IP |
| `INCEPTION_VM_MEMORY` | `4096` | RAM in MB |
| `INCEPTION_VM_CPUS` | `2` | vCPUs |
| `INCEPTION_DISK_GB` | `20` | Disk size in GB |
| `INCEPTION_BOX` | arch-specific Debian 12 | Override the box |
| `INCEPTION_BOX_VERSION` | `4.3.12` | Pin the box version |
| `INCEPTION_BOX_ARCH` | `auto` | `auto`, `amd64`, `arm64` (Vagrant >= 2.4) |
| `INCEPTION_LIBVIRT_DRIVER` | `kvm` | `kvm` or `qemu` |

Examples:

```bash
# Low-RAM laptop
INCEPTION_LOGIN='agalvan-' INCEPTION_VM_MEMORY=2048 vagrant up --provider=libvirt

# Different IP (avoid a conflict)
INCEPTION_LOGIN='agalvan-' INCEPTION_VM_IP=192.168.121.70 vagrant up --provider=libvirt

# No KVM (slow fallback)
INCEPTION_LOGIN='agalvan-' INCEPTION_LIBVIRT_DRIVER=qemu vagrant up --provider=libvirt
```

After changing variables, reload:

```bash
INCEPTION_LOGIN='agalvan-' vagrant reload --provision
```

---

## What the provisioner does

1. Updates apt and installs base tools (`make`, `git`, `rsync`, `curl`, `nmap`,
   `openssl`).
2. Grows the root partition if the libvirt disk was resized (best effort).
3. Adds Docker's official Debian repository (supports amd64 and arm64).
4. Installs `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`,
   `docker-compose-plugin`.
5. Enables and starts Docker.
6. Adds the `vagrant` user to the `docker` group.
7. Creates `/home/<login>/data/{mariadb,wordpress}`.
8. Adds `<VM_IP> <domain>` to the guest `/etc/hosts`.
9. Prints the Docker/Compose versions.

The project itself is synced to `/vagrant` with **rsync**. `secrets/` and `srcs/.env` are
**not** excluded, because the project needs them inside the VM; they are already
gitignored on the host.

---

## Verification

From the host:

```bash
INCEPTION_LOGIN='agalvan-' vagrant status
INCEPTION_LOGIN='agalvan-' vagrant ssh -c 'docker --version && docker compose version'
INCEPTION_LOGIN='agalvan-' vagrant ssh -c 'ls -la /home/agalvan-/data'
INCEPTION_LOGIN='agalvan-' vagrant ssh -c 'getent hosts agalvan-.42.fr'
```

From inside the VM:

```bash
cd /vagrant
make
docker compose -f srcs/docker-compose.yml ps
```

Then from the host browser: `https://<login>.42.fr`.

---

## Troubleshooting

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `vagrant-libvirt` not installed | Plugin missing | `vagrant plugin install vagrant-libvirt` |
| `Libvirt domain is not created` | Normal before first `up` | `vagrant up --provider=libvirt` |
| `Permission denied` on libvirt | User not in `libvirt` group | `usermod -aG libvirt,kvm $USER`, re-login |
| `Could not get preferred machine ... kvm` | KVM unavailable / wrong arch | Check `/dev/kvm`; use `INCEPTION_LIBVIRT_DRIVER=qemu` |
| `exec format error` in containers | Image built for another arch | Rebuild on the target host; use native box |
| Box downloads wrong architecture | Old Vagrant + multi-arch box | Use the default single-arch boxes; upgrade Vagrant >= 2.4 |
| `ACPI requires UEFI on this architecture` | ARM64 guest without UEFI | Use the ARM64 box default; see Vagrant-libvirt UEFI docs |
| `rsync: command not found` | Guest lacks rsync | Use a Vagrant box that includes it, or switch synced folder type |
| Provisioning fails at Docker repo | Network/DNS | Check internet; retry `vagrant reload --provision` |
| `make` cannot run docker | Group not applied in current session | `vagrant ssh` again or `newgrp docker` |
| Host cannot open the site | Missing host `/etc/hosts` entry | Add `<VM_IP> <domain>` on the host |
| Domain resolves inside VM only | `/etc/hosts` on host missing | Add the entry on the host too |

### Inspect the VM

```bash
virsh list --all
virsh dominfo inception_default
virsh console inception_default        # exit with Ctrl+]
```

The domain name uses the `inception` prefix configured in the Vagrantfile.

### Rebuild the VM from scratch

```bash
vagrant destroy -f
vagrant up --provider=libvirt
```

This destroys the VM and its **guest** data under `/home/<login>/data`. Back up anything
you need first.

---

## Repository hygiene

Vagrant creates a local `.vagrant/` directory with machine metadata. Add it to
`.gitignore`:

```gitignore
.vagrant/
```

Do not commit the VM image, the `.vagrant/` directory, or any generated box files.
The `Vagrantfile` itself must be committed.

---

## Defense notes

If asked why the Vagrantfile uses Debian 12 and single-architecture boxes:

> "The subject requires a VM but does not mandate a guest distribution. I chose Debian 12
> because it has reliable amd64 and arm64 images and an official Docker repository. I use
> single-architecture boxes (`roboxes-x64` / `roboxes-a64`) so Vagrant cannot silently
> download the wrong architecture, which is a known issue on Vagrant versions older than
> 2.4. The VM resources are configurable; defaults are 2 vCPU, 4 GB RAM, and 20 GB disk
> because MariaDB, WordPress, and image builds do not fit comfortably in 1 GB. The
> container base images are still Alpine or Debian as the subject requires."

If asked about Fedora vs Ubuntu hosts:

> "Both use KVM and libvirt. The Vagrantfile only depends on the `vagrant-libvirt`
> plugin, not on host-specific paths. The project is synced with rsync, which avoids NFS
> and SELinux complications on Fedora. Host packages differ, so the Vagrantfile documents
> both install commands."
