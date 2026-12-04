# -*- mode: ruby -*-
# vi: set ft=ruby :

# =============================================================================
# Inception — multi-architecture Vagrant VM
# =============================================================================
# Supported hosts:
#   - Fedora (x86_64 or aarch64) with KVM + libvirt
#   - Ubuntu / Debian (x86_64 or aarch64) with KVM + libvirt
#
# Supported guest architectures:
#   - AMD64 (x86_64) : roboxes-x64/debian12
#   - ARM64 (aarch64): roboxes-a64/debian12
#
# The boxes above are single-architecture, so they also work with Vagrant
# versions older than 2.4 (which cannot auto-select a multi-arch box).
#
# The subject does not define numeric VM specifications. The defaults below are
# a practical minimum for Docker + MariaDB + WordPress + image builds:
#   2 vCPU, 4096 MB RAM, 20 GB disk.
# Override them with environment variables if your host has more or less RAM.
#
# -----------------------------------------------------------------------------
# Host prerequisites
# -----------------------------------------------------------------------------
# Ubuntu / Debian:
#   sudo apt update
#   sudo apt install -y qemu-kvm libvirt-daemon-system libvirt-clients \
#     ebtables dnsmasq-base libxslt1-dev libxml2-dev libvirt-dev \
#     zlib1g-dev ruby-dev build-essential rsync
#   sudo usermod -aG libvirt,kvm "$USER"
#   sudo systemctl enable --now libvirtd
#   vagrant plugin install vagrant-libvirt
#
# Fedora:
#   sudo dnf install -y @virtualization libvirt-devel ruby-devel gcc gcc-c++ \
#     make rsync
#   sudo systemctl enable --now libvirtd
#   sudo usermod -aG libvirt,kvm "$USER"
#   vagrant plugin install vagrant-libvirt
#
# Log out and back in after changing groups.
#
# -----------------------------------------------------------------------------
# Usage
# -----------------------------------------------------------------------------
#   INCEPTION_LOGIN='agalvan-' vagrant up --provider=libvirt
#   INCEPTION_LOGIN='agalvan-' vagrant ssh
#   cd /vagrant && make
#
# The login ends with a hyphen. Keep it quoted in the shell so the trailing
# hyphen is unambiguous. With it, the domain is `agalvan-.42.fr` and the data
# path is `/home/agalvan-/data`.
#
# Environment variables:
#   INCEPTION_LOGIN          42 login used for /home/<login>/data (default: login)
#   INCEPTION_DOMAIN         Domain (default: <login>.42.fr)
#   INCEPTION_VM_IP          Private IP (default: 192.168.121.60)
#   INCEPTION_VM_MEMORY      RAM in MB (default: 4096)
#   INCEPTION_VM_CPUS        vCPUs (default: 2)
#   INCEPTION_DISK_GB        Disk size in GB (default: 20)
#   INCEPTION_BOX            Override the Vagrant box
#   INCEPTION_BOX_VERSION    Box version (default: 4.3.12)
#   INCEPTION_BOX_ARCH       auto, amd64, arm64 (Vagrant >= 2.4 only)
#   INCEPTION_LIBVIRT_DRIVER kvm (default) or qemu (no KVM / cross-arch)
#
# After `vagrant up`, add this line to the HOST machine's /etc/hosts
# (the machine where your browser runs):
#   <INCEPTION_VM_IP> <INCEPTION_DOMAIN>
# =============================================================================

require "rbconfig"

# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------
LOGIN   = ENV.fetch("INCEPTION_LOGIN", "login").strip
DOMAIN  = ENV.fetch("INCEPTION_DOMAIN", "#{LOGIN}.42.fr").strip
VM_IP   = ENV.fetch("INCEPTION_VM_IP", "192.168.121.60").strip
MEMORY  = ENV.fetch("INCEPTION_VM_MEMORY", "4096").to_i
CPUS    = ENV.fetch("INCEPTION_VM_CPUS", "2").to_i
DISK_GB = ENV.fetch("INCEPTION_DISK_GB", "20").to_i
DRIVER  = ENV.fetch("INCEPTION_LIBVIRT_DRIVER", "kvm").strip

unless LOGIN.match?(/\A[a-z0-9][a-z0-9_-]*\z/i)
  raise "INCEPTION_LOGIN must contain only letters, digits, '-' and '_' (got #{LOGIN.inspect})"
end
raise "INCEPTION_VM_MEMORY must be a positive integer" unless MEMORY.positive?
raise "INCEPTION_VM_CPUS must be a positive integer" unless CPUS.positive?
raise "INCEPTION_DISK_GB must be a positive integer" unless DISK_GB.positive?
raise "INCEPTION_LIBVIRT_DRIVER must be 'kvm' or 'qemu'" unless %w[kvm qemu].include?(DRIVER)

HOST_ARCH   = RbConfig::CONFIG.fetch("host_cpu", "").downcase
ARM_HOST    = HOST_ARCH.match?(/arm|aarch64/)
# Single-architecture siblings: deterministic on Vagrant < 2.4 and native on
# Vagrant >= 2.4. Override INCEPTION_BOX to use a different Debian/Ubuntu box.
DEFAULT_BOX = ARM_HOST ? "roboxes-a64/debian12" : "roboxes-x64/debian12"
BOX         = ENV.fetch("INCEPTION_BOX", DEFAULT_BOX).strip
BOX_VERSION = ENV.fetch("INCEPTION_BOX_VERSION", "4.3.12").strip

# Target architecture used for libvirt's machine type. `auto` follows the host.
REQUESTED_ARCH = ENV.fetch("INCEPTION_BOX_ARCH", "auto").strip
TARGET_ARCH =
  if REQUESTED_ARCH == "auto"
    ARM_HOST ? "arm64" : "amd64"
  else
    REQUESTED_ARCH
  end

if TARGET_ARCH == "arm64" && !ARM_HOST && DRIVER == "kvm"
  puts "WARNING: arm64 emulation on an x86 host requires INCEPTION_LIBVIRT_DRIVER=qemu"
end

VAGRANT_GE_24 = Gem::Version.new(Vagrant::VERSION) >= Gem::Version.new("2.4.0")

unless Vagrant.has_plugin?("vagrant-libvirt")
  puts <<~MSG
    ---------------------------------------------------------------------------
    WARNING: the 'vagrant-libvirt' plugin is not installed.
    Install it with:  vagrant plugin install vagrant-libvirt
    Host packages: see the header of this Vagrantfile.
    ---------------------------------------------------------------------------
  MSG
end

# -----------------------------------------------------------------------------
# Vagrant configuration
# -----------------------------------------------------------------------------
Vagrant.configure("2") do |config|
  config.vm.box = BOX
  config.vm.box_version = BOX_VERSION
  config.vm.box_check_update = false

  # Vagrant >= 2.4 can select the correct architecture from a multi-arch box.
  # Older versions use the architecture-specific default boxes above.
  if VAGRANT_GE_24
    config.vm.box_architecture =
      REQUESTED_ARCH == "auto" ? :auto : REQUESTED_ARCH
  end

  config.vm.hostname = "inception"
  config.vm.boot_timeout = 600

  # Host-only network. The browser host must map the domain to this IP.
  config.vm.network "private_network", ip: VM_IP

  # rsync avoids NFS/SELinux complications on Fedora and works on Ubuntu.
  # secrets/ and srcs/.env are intentionally NOT excluded: they are needed
  # inside the VM and are already gitignored on the host.
  config.vm.synced_folder ".", "/vagrant",
    type: "rsync",
    rsync__auto: true,
    rsync__exclude: [
      ".git/",
      ".vagrant/",
      "node_modules/",
      "dist/",
      "build/",
      "coverage/",
      "data/",
      "*.log"
    ]

  config.vm.provider :libvirt do |lv|
    lv.driver = DRIVER
    lv.memory = MEMORY
    lv.cpus = CPUS
    lv.machine_virtual_size = DISK_GB
    lv.disk_bus = "virtio"
    lv.nic_model_type = "virtio"
    lv.default_prefix = "inception"

    # Native ARM64 guests need the 'virt' machine type. On x86 let libvirt
    # choose the default (usually q35 or pc).
    if TARGET_ARCH == "arm64"
      lv.machine_arch = "aarch64"
      lv.machine_type = "virt"
    end

    # Host CPU passthrough only makes sense with KVM. With QEMU (TCG) leave
    # the default CPU model.
    if DRIVER == "kvm"
      lv.cpu_mode = "host-passthrough"
    end
  end

  # ---------------------------------------------------------------------------
  # Provisioning: Docker Engine + Compose plugin (Debian 12 guest)
  # ---------------------------------------------------------------------------
  config.vm.provision "shell",
    name: "docker",
    env: {
      "INCEPTION_LOGIN"  => LOGIN,
      "INCEPTION_DOMAIN" => DOMAIN,
      "INCEPTION_VM_IP"  => VM_IP
    },
    inline: <<-'SHELL'
      set -eu
      export DEBIAN_FRONTEND=noninteractive
      export NEEDRESTART_MODE=a

      # -----------------------------------------------------------------------
      # Base tools
      # -----------------------------------------------------------------------
      apt-get update -y
      apt-get install -y --no-install-recommends \
        ca-certificates curl gnupg \
        make git rsync nmap openssl \
        cloud-guest-utils util-linux e2fsprogs

      # -----------------------------------------------------------------------
      # Grow the root partition if the disk was resized by libvirt.
      # Failures are ignored: the default disk may already fill the volume.
      # -----------------------------------------------------------------------
      ROOT_SRC="$(findmnt -n -o SOURCE / || true)"
      if [ -n "${ROOT_SRC}" ] && command -v growpart >/dev/null 2>&1; then
        ROOT_DISK="$(lsblk -no PKNAME "${ROOT_SRC}" 2>/dev/null | head -n1 || true)"
        ROOT_NUM="$(printf '%s' "${ROOT_SRC}" | sed -n 's/.*[^0-9]\([0-9][0-9]*\)$/\1/p')"
        if [ -n "${ROOT_DISK}" ] && [ -n "${ROOT_NUM}" ]; then
          growpart "/dev/${ROOT_DISK}" "${ROOT_NUM}" || true
          resize2fs "${ROOT_SRC}" || true
        fi
      fi

      # -----------------------------------------------------------------------
      # Docker official repository (supports amd64 and arm64)
      # -----------------------------------------------------------------------
      install -m 0755 -d /etc/apt/keyrings
      curl -fsSL https://download.docker.com/linux/debian/gpg \
        -o /etc/apt/keyrings/docker.asc
      chmod a+r /etc/apt/keyrings/docker.asc

      . /etc/os-release
      CODENAME="${VERSION_CODENAME:-bookworm}"
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${CODENAME} stable" \
        > /etc/apt/sources.list.d/docker.list

      apt-get update -y
      apt-get install -y --no-install-recommends \
        docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin

      systemctl enable --now docker

      # Convenience symlinks for commands that expect the hyphenated names.
      ln -sf /usr/libexec/docker/cli-plugins/docker-compose /usr/local/bin/docker-compose || true
      ln -sf /usr/libexec/docker/cli-plugins/docker-buildx /usr/local/bin/docker-buildx || true

      # Allow the vagrant user to run Docker without sudo (new SSH sessions).
      usermod -aG docker vagrant

      # -----------------------------------------------------------------------
      # Project data directories: /home/<login>/data/{mariadb,wordpress}
      # -----------------------------------------------------------------------
      mkdir -p "/home/${INCEPTION_LOGIN}/data/mariadb" \
               "/home/${INCEPTION_LOGIN}/data/wordpress"
      chown -R vagrant:vagrant "/home/${INCEPTION_LOGIN}"
      chmod 755 "/home/${INCEPTION_LOGIN}"

      # Make the domain resolve inside the VM (the host still needs its own
      # /etc/hosts entry).
      if ! grep -qE "[[:space:]]${INCEPTION_DOMAIN}([[:space:]]|$)" /etc/hosts; then
        printf '%s %s\n' "${INCEPTION_VM_IP}" "${INCEPTION_DOMAIN}" >> /etc/hosts
      fi

      echo "---------------------------------------------------------------"
      echo "Inception VM provisioned"
      echo "  Docker : $(docker --version)"
      echo "  Compose: $(docker compose version)"
      echo "  Data   : /home/${INCEPTION_LOGIN}/data"
      echo "  Hosts  : ${INCEPTION_VM_IP} ${INCEPTION_DOMAIN} (inside the VM)"
      echo "---------------------------------------------------------------"
    SHELL

  # ---------------------------------------------------------------------------
  # Post-up instructions
  # ---------------------------------------------------------------------------
  config.vm.post_up_message = <<~MSG
    ===========================================================================
    Inception VM is ready.

    SSH:      vagrant ssh
    Project:  cd /vagrant
    Build:    make
    Data:     /home/#{LOGIN}/data/{mariadb,wordpress}
    URL:      https://#{DOMAIN}

    Add this line to the HOST machine's /etc/hosts (where the browser runs):
      #{VM_IP} #{DOMAIN}

    Make sure your project configuration uses:
      DOMAIN_NAME=#{DOMAIN}
      /home/#{LOGIN}/data/mariadb
      /home/#{LOGIN}/data/wordpress

    If you change Inception variables, run:
      vagrant reload --provision

    Architecture: #{TARGET_ARCH} guest on #{HOST_ARCH} host
    Box:          #{BOX} (#{BOX_VERSION})
    ===========================================================================
  MSG
end
