# 15 — Vagrant on VirtualBox without sudo (Ubuntu host, sgoinfre storage)

This page covers `Vagrantfile.ubuntu`, the **no-sudo / low-disk** alternative to the
multi-architecture libvirt setup in [14-vagrant.md](14-vagrant.md).

Use it when:

- you work on a **42 Ubuntu machine** and you cannot run `sudo`,
- VirtualBox and Vagrant are already installed,
- your home directory has a **small quota**, so the box and the VM disk must live on
  `/sgoinfre`,
- the guest should be **Ubuntu** (22.04 LTS).

The original `Vagrantfile` is **not modified**. It remains the libvirt/KVM option for
native AMD64 and ARM64 hosts.

---

## Why this works without sudo

| Piece | How it avoids root |
| :--- | :--- |
| Hypervisor | VirtualBox, already available to normal users |
| Provider | `virtualbox` (no `vagrant-libvirt` plugin, no Ruby build tools) |
| Host-only network | `VBoxManage hostonlyif` and port forwarding are per-user operations |
| Storage | `VAGRANT_HOME`, `.vagrant`, and the VirtualBox machine folder point to sgoinfre |
| Provisioning | Runs as root **inside the guest**, never on the host |

Only guest provisioning uses root, and that is Vagrant's normal shell provisioner inside
the VM.

> The host `/etc/hosts` still needs root. See
> [Reaching the site without root](#reaching-the-site-without-root).

---

## Storage layout

Defaults, all outside your home quota:

```text
/sgoinfre/students/<user>/
└── inception-vm/
    ├── vagrant.d/            VAGRANT_HOME (box, extracted files, keys)
    ├── .vagrant/             VAGRANT_DOTFILE_PATH (machine state)
    └── VirtualBox VMs/       VirtualBox machine folder (the .vmdk disk)
```

With the login in this repository:

```text
/sgoinfre/students/agalvan-/inception-vm/
```

Override the root with `INCEPTION_VM_ROOT` (or `INCEPTION_SGOINFRE` for the base
directory). The Makefile exports both, plus `VAGRANT_HOME`, `VAGRANT_DOTFILE_PATH`, and
`VAGRANT_VAGRANTFILE`, so no wrapper script is needed.

Why both variables matter:

- `VAGRANT_HOME` moves the **box** download (~800 MB compressed, ~2 GB unpacked).
- The VirtualBox **machine folder** moves the VM disk. The Vagrantfile sets
  `VBoxManage setproperty machinefolder` at load time, a per-user setting that does not
  touch existing VMs.
- `VAGRANT_DOTFILE_PATH` keeps the machine metadata out of the repository and lets the
  two Vagrantfiles coexist without sharing a `.vagrant/` directory.

---

## VM specifications

| Resource | Default | Override |
| :--- | :---: | :--- |
| Guest OS | Ubuntu 22.04 LTS (`bento/ubuntu-22.04`) | `INCEPTION_UBUNTU_BOX` |
| Box version | `202510.26.0` | `INCEPTION_UBUNTU_BOX_VERSION` |
| vCPUs | 2 | `INCEPTION_VM_CPUS` |
| RAM | 4096 MB | `INCEPTION_VM_MEMORY` |
| Disk | 64 GB (sparse, box default) | `INCEPTION_DISK_GB` |
| IP | `192.168.56.10` | `INCEPTION_VM_IP` |
| Forwarded HTTPS | `127.0.0.1:8443` → guest `443` | `INCEPTION_HTTPS_PORT` |

VirtualBox disks are **sparse**: the 64 GB is a maximum, not an upfront allocation.
The actual disk grows with Docker images and volumes.

The bento box is multi-architecture and the Vagrantfile pins `box_architecture = amd64`
for this VirtualBox variant.

---

## Quick start

From the repository root, on the host:

```bash
make setup      # only the first time: creates srcs/.env and secrets/
$EDITOR srcs/.env
make vm-up      # create/boot/provision the VM (all data on sgoinfre)
make deploy     # sync + `make all` inside /vagrant
```

Or connect and run Compose manually:

```bash
make ssh
cd /vagrant
make            # build + start the stack
```

`make help` lists every target.

> **The rsync synced folder is one-way (host → guest).** The project on the host is the
> source of truth. Edit files on the host, then run `make vm-sync` (or `make deploy`) to
> copy them to `/vagrant`. Files created only inside the guest are not copied back.
> `make setup` therefore runs on the **host**, not inside the VM.

### Working with the full Git repo inside the VM

If you want a **real repository** inside the VM (with `.git`, history, and your current
uncommitted changes), use `vm-clone` instead of the one-way rsync folder:

```bash
make vm-clone     # copies the whole host repo to /home/<login>/inception inside the VM
make ssh
cd /home/agalvan-/inception
git status
```

`vm-clone` is a copy of your **current working tree**, so it includes uncommitted edits
(and `.env`/secrets if present). `vm-clone-remote` does a fresh `git clone` from GitHub
instead: clean committed tree, no local edits. `make vm-pull` updates the cloned repo
with `git pull --ff-only`. Override the default location with
`make vm-clone VM_REPO_DIR=/home/agalvan-/otro`.

You can run all project targets (`make`, `make logs`, etc.) from that cloned directory;
Docker Compose paths are relative to the repo root, so they work there too.

### Verify

```bash
make vm-status
make vm-info                       # Docker, Compose, data dirs, disk
make vm-exec CMD='docker compose -f /vagrant/srcs/docker-compose.yml ps'
```

---

## Reaching the site without root

The guest gets the host-only address `192.168.56.10`. Mapping the domain in the host
`/etc/hosts` requires root:

```text
192.168.56.10   agalvan-.42.fr
```

Without root, use one of these:

1. **Direct IP** — `https://192.168.56.10` and accept the certificate warning.
2. **Forwarded port** — `https://127.0.0.1:8443`.
3. **Chromium resolver rule** (no root, keeps the domain in the URL):

   ```bash
   chromium --host-resolver-rules="MAP agalvan-.42.fr 192.168.56.10"
   ```

The certificate is issued for `agalvan-.42.fr`, so the browser will still warn about a
self-signed certificate; that is expected for Inception.

Inside the guest the domain already resolves: the provisioner updates `/etc/hosts`.

---

## Environment variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `INCEPTION_LOGIN` | `agalvan-` | 42 login; creates `/home/<login>/data` |
| `INCEPTION_DOMAIN` | `<login>.42.fr` | Domain in the guest `/etc/hosts` |
| `INCEPTION_VM_IP` | `192.168.56.10` | Host-only IP |
| `INCEPTION_HOST_ONLY` | `1` | Set to `0` to skip the host-only NIC |
| `INCEPTION_VM_MEMORY` | `4096` | RAM in MB |
| `INCEPTION_VM_CPUS` | `2` | vCPUs |
| `INCEPTION_DISK_GB` | `64` | Primary disk size (sparse) |
| `INCEPTION_UBUNTU_BOX` | `bento/ubuntu-22.04` | Box |
| `INCEPTION_UBUNTU_BOX_VERSION` | `202510.26.0` | Box version |
| `INCEPTION_VM_ROOT` | `/sgoinfre/students/<user>/inception-vm` | VM storage |
| `INCEPTION_HTTPS_PORT` | `8443` | Host port forwarded to guest 443 |

Examples:

```bash
# Low RAM
make vm-up INCEPTION_VM_MEMORY=2048

# Different IP (avoid a conflict)
make vm-up INCEPTION_VM_IP=192.168.56.20

# Re-provision after changing variables
make vm-reload
```

The Makefile exports these variables, so `vagrant` sees them automatically for every
target.

---

## What the provisioner does

1. Installs base tools (`make`, `git`, `rsync`, `curl`, `nmap`, `openssl`,
   `cloud-guest-utils`).
2. Grows the root partition/filesystem after the disk resize (best effort).
3. Adds Docker's official **Ubuntu** repository (not Debian).
4. Installs `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`,
   `docker-compose-plugin`.
5. Enables and starts Docker.
6. Adds the `vagrant` user to the `docker` group.
7. Creates `/home/<login>/data/{mariadb,wordpress}`.
8. Adds `<VM_IP> <domain>` to the **guest** `/etc/hosts`.

The project is synced to `/vagrant` with **rsync** (host → guest only). `secrets/` and
`srcs/.env` are included because the project needs them; they are gitignored on the host.
After editing on the host, run `make vm-sync` or `make deploy`.

---

## Makefile targets

### VM (host side)

| Target | Action |
| :--- | :--- |
| `make vm-up` | Create/boot and provision the VM |
| `make ssh` / `make vm-ssh` | SSH into the VM |
| `make deploy` | `vm-up`, then `make all` inside `/vagrant` |
| `make vm-clone` | Copy the whole local repo (incl. `.git`) to `/home/<login>/inception` |
| `make vm-clone-remote` | Fresh `git clone` from GitHub into the VM |
| `make vm-pull` | `git pull --ff-only` in the cloned repo |
| `make vm-sync` | One-way copy of current files to `/vagrant` (no `.git`, host → guest) |
| `make vm-status` | Vagrant status |
| `make vm-reload` | Reload + re-provision |
| `make vm-provision` | Run the provisioner again |
| `make vm-halt` | Graceful shutdown |
| `make vm-suspend` / `vm-resume` | Suspend/resume |
| `make vm-destroy` | Destroy the VM (deletes its disk) |
| `make vm-reset` | Destroy + create again |
| `make vm-exec CMD='...'` | Run a command inside the VM |
| `make vm-info` | Docker/data/disk summary |
| `make vm-data` | sgoinfre usage of the VM |
| `make hosts` | Print the host `/etc/hosts` line |

### Project (Docker Compose)

| Target | Action |
| :--- | :--- |
| `make` / `make all` | Build images and start |
| `make build` / `up` | Build / start |
| `make down` / `stop` / `start` / `restart` | Lifecycle |
| `make re` | `down` + `build` + `up` (volumes preserved) |
| `make ps` | Container status |
| `make logs` / `logs-<svc>` | Follow logs |
| `make exec` / `shell-<svc>` | Shell in a container |
| `make config` | Validate/print the Compose config |
| `make clean` | Same as `down` |
| `make fclean` | `down -v` — **destroys the named volumes** |
| `make setup` | Create `srcs/.env` and `secrets/` if missing |

`make` refuses to run outside a working Docker session and prints the VM hint instead:

```text
Docker is not accessible to agalvan-.
On the 42 host use: make deploy   (or: make vm-up && make ssh)
```

---

## Troubleshooting

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| Home quota fills up | Box stored in `~/.vagrant.d` | Use `make vm-up`; verify `echo $VAGRANT_HOME` |
| `Box version ... not found` | Installed box has another version | `INCEPTION_UBUNTU_BOX_VERSION=` or remove the pin |
| `VBoxManage: error: Failed to create the host-only adapter` | Host-only driver unavailable | `make vm-up INCEPTION_HOST_ONLY=0`, then use `https://127.0.0.1:8443` |
| UI/desktop does not start | VBoxSVC issue | `pkill VBoxSVC`, then retry |
| Docker permission denied after provisioning | Group not applied to the current session | `make ssh` again (new session) |
| Slow disk | VM disk lives on NFS (sgoinfre) | Expected trade-off for quota; keep images lean |
| NFS stale file handle | Session/suspend across network changes | `make vm-halt`, reconnect to sgoinfre, `make vm-up` |
| `rsync: command not found` | Guest lacks rsync | The provisioner installs it; on first boot use a box with rsync |
| Domain does not resolve on the host | `/etc/hosts` needs root | Use the IP or the Chromium rule above |

### Rebuild from scratch

```bash
make vm-destroy   # destroys the VM and its disk
make vm-up
```

This deletes `/home/<login>/data` **inside the VM**. Host data under sgoinfre is removed
with the VM disk. Back up anything you need first.

### Inspect the VM

```bash
make vm-status
VBoxManage showvminfo inception_ubuntu
make vm-data
```

---

## Differences from the libvirt Vagrantfile

| | `Vagrantfile` | `Vagrantfile.ubuntu` |
| :--- | :--- | :--- |
| Provider | libvirt/KVM | VirtualBox |
| Host packages | needs `sudo apt install ...` + plugin | already installed on 42 |
| Architectures | AMD64 + ARM64 | AMD64 (VirtualBox host) |
| Guest | Debian 12 | Ubuntu 22.04 |
| VM storage | libvirt default | sgoinfre (configurable) |
| Domain resolution | host `/etc/hosts` | IP/port/Chromium fallbacks |
| Use when | native Linux host with sudo | 42 host, no sudo, small quota |

Both files can coexist. The Makefile always uses `Vagrantfile.ubuntu`; the original file
is still there for the libvirt workflow documented in [14-vagrant.md](14-vagrant.md).
