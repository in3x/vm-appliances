# VM Appliances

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
   Connects over SSH, allocates required swap, runs unattended application installations or source builds, configures firewalls, and tests service readiness.
3. **Layer 3: Fleet Maintenance (`updates-notify`) (Optional / Production)**
   Handles background security patching, mobile push notifications via `ntfy`, and coordinated maintenance reboots.

---

## Available Appliances

| Appliance | Directory | Upstream Source | Primary Ports | Documentation |
| :--- | :--- | :--- | :--- | :--- |
| **Xen Orchestra** | `appliances/xen-orchestra` | [vatesfr/xen-orchestra](https://github.com/vatesfr/xen-orchestra) | 80/tcp, 443/tcp | [README](appliances/xen-orchestra/README.md) |

---

## Dispatcher Workflow

Use the master dispatcher [`admin/deploy.sh`](#admindeploysh) to deploy any appliance:

```bash
# List available appliances
./admin/deploy.sh --list

# Deploy Xen Orchestra
./admin/deploy.sh xen-orchestra 192.168.21.21

# Run day-2 update
./admin/deploy.sh xen-orchestra 192.168.21.21 admin --update
```

Alternatively, invoke the appliance runner directly:

```bash
./appliances/xen-orchestra/deploy.sh 192.168.21.21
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
* `EXTRA_FLAGS`: Forwarded directly to the underlying appliance deployer (e.g. `--update`).

#### Invariants & Safety Standards
* **Pre-Flight Dependency Assertion**: Verifies that Layer 1 is complete and SSH port 22 is responding before running any installation steps.
* **Non-Interactive Execution**: All deployers run fully automated without blocking on TTY prompts.
* **Firewall Hardening**: Explicitly registers required application ports in `ufw`.
* **Virtual Memory Protection**: Proactively configures swap space on the guest VM before kicking off memory-intensive builds.
