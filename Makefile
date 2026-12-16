# =============================================================================
# Inception — project Makefile
# =============================================================================
# Two groups of targets:
#
#   VM (host side, VirtualBox, NO sudo)      Project (Docker Compose)
#   ----------------------------------------------------------------
#   make vm-up        boot + provision       make            build + start
#   make ssh          connect to the VM      make build      build images
#   make deploy       vm-up + make inside    make up         start
#   make vm-status    VM state               make down       stop (keep data)
#   make vm-halt      stop the VM            make re         rebuild + restart
#   make vm-destroy   delete the VM          make fclean     stop + delete volumes
#                                            make logs       follow logs
#                                            make ps         container status
#                                            make exec       shell in a container
#
# The VM targets use Vagrantfile.ubuntu (Ubuntu guest, VirtualBox provider) and
# keep boxes, machine state, and the disk under /sgoinfre/students/<user>/.
# The original Vagrantfile is left untouched for libvirt on AMD64/ARM64.
#
# The project targets run Docker Compose locally. Run them inside the VM
# (`make ssh`, then `cd /vagrant && make`) or use `make deploy` from the host.
# =============================================================================

SHELL := /bin/bash
.DEFAULT_GOAL := all

# -----------------------------------------------------------------------------
# Project
# -----------------------------------------------------------------------------
SRCS_DIR      ?= srcs
COMPOSE_FILE  ?= $(SRCS_DIR)/docker-compose.yml
ENV_FILE      ?= $(SRCS_DIR)/.env
SECRETS_DIR   ?= secrets
COMPOSE       ?= docker compose
SERVICES      ?=
SERVICE       ?= wordpress
CMD           ?=

COMPOSE_CMD = $(COMPOSE) -f "$(COMPOSE_FILE)" --env-file "$(ENV_FILE)"
EXEC_CMD    = $(if $(strip $(CMD)),$(CMD),sh)
VM_CMD      = $(CMD)

# -----------------------------------------------------------------------------
# VM (VirtualBox + sgoinfre, no sudo)
# -----------------------------------------------------------------------------
HOST_USER     ?= $(shell id -un)
SGOINFRE      ?= /sgoinfre/students/$(HOST_USER)
VM_ROOT       ?= $(SGOINFRE)/inception-vm
VAGRANT_HOME  ?= $(VM_ROOT)/vagrant.d
VAGRANT_DOTFILE_PATH ?= $(VM_ROOT)/.vagrant
VBOX_MACHINE_FOLDER  ?= $(VM_ROOT)/VirtualBox VMs
VAGRANTFILE   ?= Vagrantfile.ubuntu

INCEPTION_LOGIN  ?= agalvan-
INCEPTION_DOMAIN ?= $(INCEPTION_LOGIN).42.fr
VM_IP            ?= 192.168.56.10
HOST_ONLY        ?= 1
REPO_URL         ?= https://github.com/agalvan-dc/Inception.git
VM_REPO_DIR      ?= /home/$(INCEPTION_LOGIN)/inception
VM_MEMORY        ?= 4096
VM_CPUS          ?= 2
VM_DISK_GB       ?= 64
HTTPS_PORT       ?= 8443

# Exported so every `vagrant` invocation uses the sgoinfre storage and the
# separate Vagrantfile without needing a wrapper script.
export VAGRANT_HOME
export VAGRANT_DOTFILE_PATH
export VAGRANT_VAGRANTFILE := $(VAGRANTFILE)
export INCEPTION_LOGIN
export INCEPTION_DOMAIN
export INCEPTION_VM_IP := $(VM_IP)
export INCEPTION_HOST_ONLY := $(HOST_ONLY)
export INCEPTION_VM_MEMORY := $(VM_MEMORY)
export INCEPTION_VM_CPUS := $(VM_CPUS)
export INCEPTION_DISK_GB := $(VM_DISK_GB)
export INCEPTION_HTTPS_PORT := $(HTTPS_PORT)
export INCEPTION_SGOINFRE := $(SGOINFRE)
export INCEPTION_VM_ROOT := $(VM_ROOT)

VAGRANT := vagrant

# Colors (ignored when not a TTY)
BOLD  := $(shell tput bold 2>/dev/null)
GREEN := $(shell tput setaf 2 2>/dev/null)
YELL  := $(shell tput setaf 3 2>/dev/null)
RED   := $(shell tput setaf 1 2>/dev/null)
RESET := $(shell tput sgr0 2>/dev/null)

# =============================================================================
# Help
# =============================================================================
.PHONY: help
help:
	@echo "$(BOLD)Inception — available targets$(RESET)"
	@echo ""
	@echo "$(BOLD)Project (Docker Compose, run inside the VM or via 'make deploy')$(RESET)"
	@echo "  make / make all     Build images and start the stack"
	@echo "  make build          Build the images"
	@echo "  make up             Start the stack (detached)"
	@echo "  make down           Stop and remove containers/networks (keeps volumes)"
	@echo "  make stop           Stop the containers"
	@echo "  make start          Start stopped containers"
	@echo "  make restart        Restart the containers"
	@echo "  make re             down + build + up (volumes are preserved)"
	@echo "  make ps             Container status"
	@echo "  make logs           Follow all logs (SERVICES='nginx mariadb' to filter)"
	@echo "  make logs-<svc>     Follow one service (e.g. make logs-nginx)"
	@echo "  make exec           Shell in SERVICE (default: wordpress, CMD=sh)"
	@echo "  make shell-<svc>    Shell in one service (e.g. make shell-mariadb)"
	@echo "  make config         Validate/print the resolved Compose configuration"
	@echo "  make clean          Same as down"
	@echo "  make fclean         down -v: $(RED)DESTRUCTIVE$(RESET), deletes the named volumes"
	@echo "  make setup          Create srcs/.env and secrets/ if missing"
	@echo ""
	@echo "$(BOLD)VM (host side, VirtualBox, no sudo, storage on sgoinfre)$(RESET)"
	@echo "  make vm-up          Create/boot the VM and provision Docker"
	@echo "  make ssh            Connect to the VM (alias: make vm-ssh)"
	@echo "  make deploy         vm-up, then run 'make all' inside /vagrant"
	@echo "  make vm-clone       Copy the whole Git repo (incl. .git) into the VM"
	@echo "  make vm-clone-remote  Fresh git clone from GitHub into the VM (clean tree)"
	@echo "  make vm-pull        Update the cloned repo (git pull)"
	@echo "  make vm-sync        One-way copy of current files to /vagrant (rsync)"
	@echo "  make vm-status      VM status"
	@echo "  make vm-reload      Reload + re-provision (after changing VM variables)"
	@echo "  make vm-provision   Re-run the provisioner"
	@echo "  make vm-halt        Gracefully stop the VM"
	@echo "  make vm-suspend     Suspend the VM"
	@echo "  make vm-resume      Resume a suspended VM"
	@echo "  make vm-destroy     $(RED)DESTRUCTIVE$(RESET) destroy the VM and its disk"
	@echo "  make vm-reset       vm-destroy + vm-up"
	@echo "  make vm-exec        Run CMD in the VM (e.g. make vm-exec CMD='ls /vagrant')"
	@echo "  make vm-info        Docker/data/disk summary from the VM"
	@echo "  make vm-data        sgoinfre usage used by the VM"
	@echo "  make hosts          Print the /etc/hosts line (needs root on the host)"
	@echo ""
	@echo "$(BOLD)Storage$(RESET)"
	@echo "  VM root : $(VM_ROOT)"
	@echo "  Boxes   : $(VAGRANT_HOME)"
	@echo "  Domain  : $(INCEPTION_DOMAIN)"
	@echo "  VM IP   : $(VM_IP)   (or https://127.0.0.1:$(HTTPS_PORT))"

# =============================================================================
# Project targets (Docker Compose)
# =============================================================================
.PHONY: all build up down stop start restart re ps logs exec config clean fclean check

all: check build up
	@echo "$(GREEN)Inception is starting: https://$(INCEPTION_DOMAIN)$(RESET)"

check:
	@test -f "$(COMPOSE_FILE)" || { \
		echo "$(RED)Missing $(COMPOSE_FILE)$(RESET)"; exit 1; }
	@test -f "$(ENV_FILE)" || { \
		echo "$(RED)Missing $(ENV_FILE)$(RESET)"; \
		echo "Run: make setup   (then edit $(ENV_FILE))"; exit 1; }
	@for f in db_root_password db_password wp_admin_password wp_user_password; do \
		test -s "$(SECRETS_DIR)/$$f.txt" || { \
			echo "$(RED)Missing or empty $(SECRETS_DIR)/$$f.txt$(RESET)"; \
			echo "Run: make setup"; exit 1; }; \
	done
	@command -v docker >/dev/null 2>&1 || { \
		echo "$(RED)Docker is not installed.$(RESET)"; \
		echo "On the 42 host use: make deploy   (or: make vm-up && make ssh)"; exit 1; }
	@docker info >/dev/null 2>&1 || { \
		echo "$(RED)Docker is not accessible to $(HOST_USER).$(RESET)"; \
		echo "On the 42 host use: make deploy   (or: make vm-up && make ssh)"; \
		echo "Inside the VM, open a new SSH session so the docker group applies."; \
		exit 1; }

build: check
	$(COMPOSE_CMD) build $(SERVICES)

up: check
	$(COMPOSE_CMD) up -d $(SERVICES)

down:
	$(COMPOSE_CMD) down --remove-orphans

stop:
	$(COMPOSE_CMD) stop $(SERVICES)

start:
	$(COMPOSE_CMD) start $(SERVICES)

restart:
	$(COMPOSE_CMD) restart $(SERVICES)

re: down build up
	@echo "$(GREEN)Stack rebuilt; data volumes preserved.$(RESET)"

ps:
	$(COMPOSE_CMD) ps

logs:
	$(COMPOSE_CMD) logs -f --tail=200 $(SERVICES)

logs-%:
	$(COMPOSE_CMD) logs -f --tail=200 $*

exec:
	$(COMPOSE_CMD) exec $(SERVICE) $(EXEC_CMD)

shell-%:
	$(COMPOSE_CMD) exec $* sh

config:
	$(COMPOSE_CMD) config

clean: down
	@echo "$(GREEN)Containers and networks removed; volumes preserved.$(RESET)"

fclean:
	@echo "$(RED)WARNING: this deletes the project's named volumes (data).$(RESET)"
	$(COMPOSE_CMD) down -v --remove-orphans
	@echo "$(GREEN)Containers, networks and named volumes removed.$(RESET)"

# =============================================================================
# Local setup helpers
# =============================================================================
.PHONY: setup env secrets
setup: env secrets
	@echo ""
	@echo "$(YELL)Edit $(ENV_FILE) now (domain, users, emails).$(RESET)"
	@echo "$(YELL)Do not commit $(ENV_FILE) or $(SECRETS_DIR)/.$(RESET)"

env:
	@if [ -f "$(ENV_FILE)" ]; then \
		echo "$(ENV_FILE) already exists; leaving it untouched."; \
	else \
		cp "$(SRCS_DIR)/.env.example" "$(ENV_FILE)"; \
		chmod 600 "$(ENV_FILE)"; \
		echo "Created $(ENV_FILE) from $(SRCS_DIR)/.env.example"; \
	fi

secrets:
	@command -v openssl >/dev/null 2>&1 || { \
		echo "$(RED)openssl is required to generate secrets.$(RESET)"; exit 1; }
	@mkdir -p "$(SECRETS_DIR)"
	@chmod 700 "$(SECRETS_DIR)"
	@umask 077; \
	for f in db_root_password db_password wp_admin_password wp_user_password; do \
		if [ ! -s "$(SECRETS_DIR)/$$f.txt" ]; then \
			openssl rand -base64 32 | tr -d '\n' > "$(SECRETS_DIR)/$$f.txt"; \
			echo "Generated $(SECRETS_DIR)/$$f.txt"; \
		else \
			echo "$(SECRETS_DIR)/$$f.txt already exists; leaving it untouched."; \
		fi; \
	done
	@chmod 600 "$(SECRETS_DIR)"/*.txt 2>/dev/null || true
	@if [ ! -s "$(SECRETS_DIR)/wp_salts.txt" ] && command -v curl >/dev/null 2>&1; then \
		curl -fsSL https://api.wordpress.org/secret-key/1.1/salt/ \
			> "$(SECRETS_DIR)/wp_salts.txt" 2>/dev/null \
			&& chmod 600 "$(SECRETS_DIR)/wp_salts.txt" \
			&& echo "Generated $(SECRETS_DIR)/wp_salts.txt" || true; \
	fi

# =============================================================================
# VM targets (host side, VirtualBox, no sudo)
# =============================================================================
.PHONY: vm-prepare vm-up vm-ssh ssh vm-deploy deploy vm-clone vm-clone-remote vm-pull vm-sync vm-status vm-reload \
        vm-provision vm-halt vm-suspend vm-resume vm-destroy vm-reset \
        vm-exec vm-info vm-data hosts

vm-prepare:
	@command -v vagrant >/dev/null 2>&1 || { \
		echo "$(RED)Vagrant is not installed.$(RESET)"; exit 1; }
	@command -v VBoxManage >/dev/null 2>&1 || { \
		echo "$(RED)VirtualBox is not installed.$(RESET)"; exit 1; }
	@mkdir -p "$(VAGRANT_HOME)" "$(VAGRANT_DOTFILE_PATH)" "$(VBOX_MACHINE_FOLDER)"
	@VBoxManage setproperty machinefolder "$(VBOX_MACHINE_FOLDER)" >/dev/null
	@echo "$(GREEN)VM storage: $(VM_ROOT)$(RESET)"

vm-up: vm-prepare
	$(VAGRANT) up --provider=virtualbox

vm-ssh ssh:
	$(VAGRANT) ssh

deploy vm-deploy: vm-up
	$(VAGRANT) ssh -c 'cd /vagrant && make all'

# Copy the ENTIRE local repo into the VM (including .git and uncommitted work).
# This is what you normally want: the VM gets exactly the tree you are editing,
# with Git history, so you can `git status`/`commit` inside the VM too.
vm-clone: vm-up
	@echo "$(GREEN)Copying the repo to $(VM_REPO_DIR) inside the VM$(RESET)"
	$(VAGRANT) ssh -c 'mkdir -p "$(VM_REPO_DIR)"'
	@tar -cf - . | $(VAGRANT) ssh -c 'tar -xf - -C "$(VM_REPO_DIR)"'
	$(VAGRANT) ssh -c 'cd "$(VM_REPO_DIR)" && git status --short && git log -1 --oneline'

# Fresh clone from the remote (history + committed files only; uncommitted
# changes on the host are NOT included). Use only when you want a clean tree.
vm-clone-remote: vm-up
	@$(VAGRANT) ssh -c 'set -eu; \
		if [ -d "$(VM_REPO_DIR)/.git" ]; then \
			echo "$(VM_REPO_DIR) is already a Git repo; use make vm-pull to update it"; \
		elif [ -e "$(VM_REPO_DIR)" ]; then \
			echo "$(VM_REPO_DIR) exists but is not a Git repo; choose another VM_REPO_DIR"; exit 1; \
		else \
			git clone "$(REPO_URL)" "$(VM_REPO_DIR)"; \
		fi'

vm-pull:
	@$(VAGRANT) ssh -c 'set -eu; \
		if [ -d "$(VM_REPO_DIR)/.git" ]; then \
			git -C "$(VM_REPO_DIR)" pull --ff-only; \
		else \
			echo "$(VM_REPO_DIR) is not a Git repo; run make vm-clone first"; exit 1; \
		fi'

# The rsync synced folder is one-way (host -> guest). It copies the CURRENT
# host working tree to /vagrant (without .git) and does NOT bring changes back.
# Use vm-clone/vm-pull if you want a real repository inside the VM.
vm-sync:
	$(VAGRANT) rsync

vm-status:
	$(VAGRANT) status

vm-reload: vm-prepare
	$(VAGRANT) reload --provision

vm-provision:
	$(VAGRANT) provision

vm-halt:
	$(VAGRANT) halt

vm-suspend:
	$(VAGRANT) suspend

vm-resume:
	$(VAGRANT) resume

vm-destroy:
	@echo "$(RED)WARNING: destroying the VM also deletes /home/$(INCEPTION_LOGIN)/data inside it.$(RESET)"
	$(VAGRANT) destroy -f

vm-reset: vm-destroy vm-up
	@echo "$(GREEN)VM recreated from scratch.$(RESET)"

vm-exec:
	$(if $(strip $(VM_CMD)),,$(error Usage: make vm-exec CMD='command'))
	$(VAGRANT) ssh -c '$(VM_CMD)'

vm-info:
	$(VAGRANT) ssh -c 'echo "Docker:"; docker --version; \
		echo "Compose:"; docker compose version; \
		echo "Data:"; ls -la /home/$(INCEPTION_LOGIN)/data; \
		echo "Disk:"; df -h /'

vm-data:
	@echo "VM root: $(VM_ROOT)"
	@du -sh "$(VM_ROOT)" 2>/dev/null || true
	@df -h "$(SGOINFRE)" | tail -n1

hosts:
	@echo "Add this line to the HOST /etc/hosts (requires root):"
	@echo "  $(VM_IP) $(INCEPTION_DOMAIN)"
	@echo ""
	@echo "Without root, open https://$(VM_IP) or https://127.0.0.1:$(HTTPS_PORT)."
	@echo "Chromium alternative:"
	@echo "  chromium --host-resolver-rules=\"MAP $(INCEPTION_DOMAIN) $(VM_IP)\""
