# Xen Orchestra Appliance

Deploy and maintain [Xen Orchestra (XO from sources)](https://github.com/vatesfr/xen-orchestra) on a Linux virtual machine provisioned by `vm-provisioner` (Layer 1).

Uses [`ronivay/xenorchestrainstallerupdater`](https://github.com/ronivay/xenorchestrainstallerupdater) to automate build and day-2 updates.

---

## Quick Start

### 1. Initial Deployment
Execute [`appliances/xen-orchestra/deploy.sh`](#appliancesxen-orchestradeploysh) against the provisioned host:

```bash
./appliances/xen-orchestra/deploy.sh 192.168.21.21 admin
```

### 2. Access the Web Interface
* **URL**: [http://192.168.21.21](http://192.168.21.21)
* **Default Username**: `admin@admin.net` (or `admin`)
* **Default Password**: `admin`

---

## Hardware & Operating System Prerequisites

* **Layer 1 Machine Provisioning**: Virtual machine must be deployed and answering on SSH port 22 with passwordless `sudo` on the administrative user (`admin`).
* **OS Compatibility**: Debian 12 (Bookworm), Debian 13 (Trixie), Ubuntu 22.04/24.04.
* **CPU & RAM**: Minimum 4 vCPUs and 4096 MB RAM.
* **Virtual Memory Guard**: Deployer automatically allocates a 4 GB swapfile (`/swapfile`) on the target machine if none exists, ensuring parallel Vite and TypeScript builds across 4 vCPUs do not trigger kernel OOM kills.
* **Disk Space**: At least 20 GB disk capacity (uses ~5 GB for source builds, Redis, Node 24, and dependencies).

---

## Password Management

### Changing Password via Web UI
Navigate to your user avatar in the top right → **Settings / Profile** → **Change password**.

### Resetting Password via SSH (Break-Glass)
Because `xo-cli` is registered locally on the guest VM, passwords can be reset directly from the command line without requiring the previous password:

```bash
ssh admin@192.168.21.21 "xo-cli user.set id=4a038e65-b21c-4157-8662-e8d71012dfa4 password='<new_password>'"
```

---

## Day-2 Operations: Updating Xen Orchestra

To pull the latest upstream Xen Orchestra source commits and recompile plugins:

```bash
./appliances/xen-orchestra/deploy.sh 192.168.21.21 admin --update
```

Or execute directly on the VM:

```bash
ssh admin@192.168.21.21 "sudo /opt/xo-installer/xo-install.sh --update"
```

---

## SSL / TLS Options

Xen Orchestra defaults to HTTP on port 80. When ready to configure TLS:

1. **Internal Self-Signed (`autoCert`)**:
   Edit `/root/.config/xo-server/config.toml` on the guest:
   ```toml
   [[http.listen]]
   port = 443
   autoCert = true
   ```
   Restart service: `sudo systemctl restart xo-server`.
2. **Reverse Proxy (Recommended for Production)**:
   Keep XO listening on port 80 internally and terminate TLS with trusted certificates (Let's Encrypt / internal CA) using Caddy, Traefik, or Nginx.

---

## Command Reference

### `appliances/xen-orchestra/deploy.sh`

Deploy or update Xen Orchestra on a target host.

```text
Usage: ./appliances/xen-orchestra/deploy.sh [TARGET_HOST] [SSH_USER] [OPTIONS]
```

#### Arguments & Options
* `TARGET_HOST`: IP address or DNS hostname of the target VM (default: `192.168.21.21`).
* `SSH_USER`: Break-glass SSH username with passwordless `sudo` (default: `admin`).
* `--update`: Force an update build rather than inspecting existing state.
* `--force`: Force a fresh rebuild even if no git changes are detected upstream.

#### Behavioral Side Effects
* Asserts Layer 1 connectivity via SSH port 22.
* Configures `/swapfile` (4 GB) if swap is missing.
* Installs `git`, `redis-server`, `nodejs` (v24), and build toolchains.
* Clones upstream installer into `/opt/xo-installer`.
* Deploys Xen Orchestra into `/opt/xo`.
* Punches holes in `ufw` firewall for port 80/tcp and 443/tcp.
* Synchronizes `admin` login credentials in Redis.
