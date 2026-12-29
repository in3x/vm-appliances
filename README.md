# VM Appliances

> **The 2/3-Layer Rule in One Sentence**: **`vm-appliances` installs and updates the software; [`vm-provisioner`](../vm-provisioner) builds the computer.**
> * **Layer 1 (`vm-provisioner`)**: Orchestrates hypervisors (TrueNAS / XCP-ng), storage (zvols / VDIs), networking (Netplan / MACs), NoCloud Cloud-Init seeds, and SSH access.
> * **Layer 2 (`vm-appliances`)**: Connects over SSH to deploy, compile, configure, and maintain application payloads (e.g. Xen Orchestra, Borg backup, Gitea).

Layer 2 Application Deployment repository for virtual machines provisioned by `vm-provisioner` (Layer 1).

`vm-appliances` decouples application software payloads, compilation, systemd service setup, and day-2 updates from hypervisor-level hardware orchestration.

---

## Architecture: The 2/3-Layer Model

```text
               ┌──────────────────────────────┐
               │    Layer 1: Host Machine     │  (vm-provisioner)
               │ (Zvol, Cloud-Init, Hardware) │
               └──────────────┬───────────────┘
                              │
               ┌──────────────▼───────────────┐
               │    Layer 2: Application      │  (vm-appliances)
               │ (Services, Binaries, Configs)│  ◄── Appliance deployers
               └──────────────┬───────────────┘
                              │
             =================▼=================
                  PRODUCTION TRANSITION ONLY
             =================┬=================
                              │
               ┌──────────────▼───────────────┐
               │  Optional Fleet Maintenance  │  (updates-notify)
               │  (CVE patches, ntfy, reboots)│
               └──────────────────────────────┘
```

1. **Layer 1: Machine Provisioning (`vm-provisioner`)**
   Creates thin ZFS zvols, streams cloud images, generates NoCloud ISO seeds, matches MAC addresses, and boots the VM.
2. **Layer 2: Application Deployment (`vm-appliances`)**
   Connects over SSH, allocates required swap, runs application installations or source builds, configures firewalls, and reports service status.
3. **Layer 3: Fleet Maintenance (`updates-notify`) (Optional / Production)**
   Handles background security patching, mobile push notifications via `ntfy`, and coordinated maintenance reboots.

---

## Available Appliances

| Appliance | Directory | Upstream Source | Primary Ports | Documentation |
| :--- | :--- | :--- | :--- | :--- |
| **Xen Orchestra** | `appliances/xen-orchestra` | [vatesfr/xen-orchestra](https://github.com/vatesfr/xen-orchestra) via [ronivay/xenorchestrainstallerupdater](https://github.com/ronivay/xenorchestrainstallerupdater) | 80/tcp, 443/tcp (defaults) | [README](appliances/xen-orchestra/README.md) |

---

## Dispatcher Workflow

Use the master dispatcher [`admin/deploy.sh`](#admindeploysh) to deploy any appliance:

Replace `<target-host>` with the VM's IP address or DNS hostname and `<ssh-user>` with a user that has SSH key access and passwordless `sudo`.

```bash
# List available appliances
./admin/deploy.sh --list

# Deploy Xen Orchestra (SSH user defaults to admin)
./admin/deploy.sh xen-orchestra <target-host>

# Deploy with an explicit SSH user
./admin/deploy.sh xen-orchestra <target-host> <ssh-user>

# Run a day-2 update
./admin/deploy.sh xen-orchestra <target-host> <ssh-user> --update
```

Alternatively, invoke the appliance runner directly:

```bash
./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user>
./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user> --update
```

---

## Command Reference

### `admin/deploy.sh`

Master dispatcher for all Layer 2 appliance deployments.

```text
Usage: ./admin/deploy.sh [OPTIONS] <APPLIANCE> <TARGET_HOST> [SSH_USER] [EXTRA_FLAGS]
```

#### Arguments & Options
* `-l, --list`: List all available appliances under `appliances/`.
* `-h, --help`: Display usage and flag documentation.
* `APPLIANCE`: Target appliance directory name (e.g. `xen-orchestra`).
* `TARGET_HOST`: IP address or DNS hostname of the target VM.
* `SSH_USER`: SSH username with passwordless `sudo` privileges (default: `admin`).
* `EXTRA_FLAGS`: Forwarded directly to the underlying appliance deployer (e.g. `--update`). When using Xen Orchestra mode flags, specify `SSH_USER` explicitly because the runner consumes the host and user arguments before parsing options.

#### Behavior & Side Effects
* With no arguments, prints help and exits successfully.
* `--list` includes only appliance directories with an executable `deploy.sh`.
* Validates that the requested appliance runner exists, marks it executable if necessary, and replaces the dispatcher process with that runner.
* Forwards all arguments after `APPLIANCE` unchanged. Connectivity checks, installation, and update behavior belong to the appliance runner, not the dispatcher.

### `appliances/xen-orchestra/deploy.sh`

Deploy or update Xen Orchestra through the upstream installer. Run this command locally; installation commands execute on the target through SSH and require passwordless `sudo`.

```text
Usage: ./appliances/xen-orchestra/deploy.sh [TARGET_HOST] [SSH_USER] [OPTIONS]
```

#### Arguments & Options
* `TARGET_HOST`: IP address or DNS hostname of the target VM. Although the direct runner retains a legacy built-in default, pass this argument explicitly.
* `SSH_USER`: SSH username with key access and passwordless `sudo` (default: `admin`).
* `--update`: Run the upstream installer in update mode, bypassing automatic existing-installation detection.
* `--install`: Run the upstream installer in install mode, bypassing automatic existing-installation detection.
* `--force`: Alias for `--install`.
* With no mode option, the runner selects update mode only when `$INSTALLDIR/xo-server` is a symbolic link; otherwise it selects install mode.
* Unknown options are rejected. The runner consumes the first two arguments as `TARGET_HOST` and `SSH_USER` before parsing options, so specify both explicitly whenever using a mode flag (use `admin` to retain the default user).

#### Environment Variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PORT` | `80` | HTTP port written to the upstream configuration, opened in UFW, and used in the final URL. |
| `PLUGINS` | `all` | Plugin selection passed to the upstream installer. |
| `INSTALLDIR` | `/opt/xo` | Xen Orchestra installation directory and automatic-update detection path. |
| `AUTOUPDATE` | `true` | Value written to the upstream installer's `AUTOUPDATE` configuration setting. |

Example with a non-default HTTP port:

```bash
PORT=8080 ./appliances/xen-orchestra/deploy.sh <target-host> <ssh-user> --install
```

#### Behavior & Side Effects
* Verifies SSH connectivity before making changes; a failure stops the deployment.
* Creates and enables a persistent 4 GB `/swapfile` only when the target has no active swap.
* Installs `git` if missing, then clones or fast-forwards `ronivay/xenorchestrainstallerupdater` in `/opt/xo-installer`.
* Writes `/opt/xo-installer/xo-install.cfg` and runs the upstream installer with `sudo`.
* Opens `$PORT/tcp` and `443/tcp` only when UFW is installed and active.
* Prints `systemctl status xo-server --no-pager` after installation. This check is informational: its exit status is ignored, so separately run `systemctl is-active xo-server` on the target when service assertion is required.
* Prints the upstream default login (`admin@admin.net` or `admin`, password `admin`). Change these credentials after installation; the runner does not set a new password.
