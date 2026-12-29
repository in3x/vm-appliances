# Xen Orchestra Appliance

Deploy and maintain [Xen Orchestra (XO from sources)](https://github.com/vatesfr/xen-orchestra) on a Linux virtual machine provisioned by `vm-provisioner` (Layer 1).

Uses [`ronivay/xenorchestrainstallerupdater`](https://github.com/ronivay/xenorchestrainstallerupdater) to automate build and day-2 updates.

---

## Quick Start

### 1. Initial Deployment
Execute [`appliances/xen-orchestra/deploy.sh`](#appliancesxen-orchestradeploysh) against the provisioned host:

Replace `<target-host>` with the VM's IP address or DNS hostname and `<ssh-user>` with a user that has SSH key access and passwordless `sudo`:

```bash
./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user>
```

### 2. Access the Web Interface
* **URL**: `http://<target-host>/` (or `http://<target-host>:<port>/` when `PORT` is not `80`)
* **Default Username**: `admin@admin.net` (or `admin`)
* **Default Password**: `admin`

Change the default password immediately. The deployer prints these upstream defaults but does not set a new password.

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

Replace `<user-uuid>` with the actual Xen Orchestra user ID:

```bash
ssh <ssh-user>@<target-host> "xo-cli user.set id=<user-uuid> password='<new-password>'"
```

---

## Day-2 Operations: Updating Xen Orchestra

To pull the latest upstream Xen Orchestra source commits and recompile plugins:

```bash
./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user> --update
```

Or execute directly on the VM:

```bash
ssh <ssh-user>@<target-host> "sudo /opt/xo-installer/xo-install.sh --update"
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

Run the command from the local workstation as a regular user. The runner connects over SSH and uses passwordless `sudo` on the target for installation and firewall changes.

#### Arguments & Options
* `TARGET_HOST`: IP address or DNS hostname of the target VM. Although the runner retains a legacy built-in default, pass this argument explicitly.
* `SSH_USER`: SSH username with key access and passwordless `sudo` (default: `admin`).
* `--update`: Run the upstream installer with `--update`, bypassing automatic existing-installation detection.
* `--install`: Run the upstream installer with `--install`, bypassing automatic existing-installation detection.
* `--force`: Alias for `--install`.
* With no mode option, update mode is selected only when `$INSTALLDIR/xo-server` is a symbolic link; otherwise install mode is selected.
* Unknown options are rejected. The runner consumes the first two arguments as `TARGET_HOST` and `SSH_USER` before parsing options, so specify both explicitly whenever using a mode flag (use `admin` to retain the default user).

#### Environment Variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PORT` | `80` | HTTP port written to `xo-install.cfg`, opened in UFW, and used in the final URL. |
| `PLUGINS` | `all` | Plugin selection passed to the upstream installer. |
| `INSTALLDIR` | `/opt/xo` | Installation directory written to `xo-install.cfg` and used for update detection. |
| `AUTOUPDATE` | `true` | Value written to the upstream installer's `AUTOUPDATE` setting. |

```bash
PORT=8080 ./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user> --install
```

#### Behavioral Side Effects
* Asserts Layer 1 connectivity over SSH before making changes.
* Creates and enables a persistent 4 GB `/swapfile` only if no swap is active.
* Installs `git` if missing; the upstream installer installs Redis, Node.js, and build dependencies.
* Clones or fast-forwards the upstream installer in `/opt/xo-installer`.
* Writes `/opt/xo-installer/xo-install.cfg` and deploys Xen Orchestra into `$INSTALLDIR` (default `/opt/xo`).
* Opens `$PORT/tcp` and `443/tcp` only when UFW is installed and active.
* When the expected Redis key and `xo-cli` are available, attempts to set the default admin account's username to `admin`; it does not reset the password.
* Prints `systemctl status xo-server --no-pager` after installation, but ignores its exit status. Verify service health separately with `sudo systemctl is-active xo-server` on the target.
