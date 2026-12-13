---
name: vm-appliance-pattern
description: Architecture, conventions, and operational patterns for deploying and managing Layer 2 third-party upstream appliances on virtual machines provisioned by vm-provisioner.
---

# VM Appliance Pattern Standard

`vm-appliances` is the Layer 2 Application Deployment repository for virtual machines provisioned by `vm-provisioner` (Layer 1). It houses unattended deployment scripts, configuration templates, and day-2 lifecycle management for third-party upstream appliances (e.g. Xen Orchestra, Gitea, Nextcloud, Grafana).

---

## 1. The 2/3-Layer Deployment Separation

```text
               ┌──────────────────────────────┐
               │    Layer 1: Host Machine     │  (vm-provisioner)
               │ (Zvol, Cloud-Init, Hardware) │
               └──────────────┬───────────────┘
                              │
               ┌──────────────▼───────────────┐
               │    Layer 2: Application      │  (vm-appliances)
               │ (Services, Binaries, Configs)│  ◄── Appliance deployment & updates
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

* **Layer 1 (`vm-provisioner`)**: Hypervisor lifecycle, thin ZFS storage (zvols/VDIs), base OS streaming, NoCloud cloud-init seed ISOs, network MAC matching, and initial boot.
* **Layer 2 (`vm-appliances`)**: Remote deployment over SSH, dependency installations, upstream builds, service configuration, and day-2 updates without recreating the VM.
* **Layer 3 (`updates-notify`)**: Optional background security patches and maintenance notifications for production nodes.

---

## 2. Directory Layout Conventions

Each appliance resides in its own isolated subfolder under `appliances/<name>/`:

```text
vm-appliances/
├── admin/
│   └── deploy.sh                  # Top-level dispatcher: ./admin/deploy.sh <appliance> <target>
├── appliances/
│   └── <appliance-name>/
│       ├── deploy.sh              # Single-appliance deployment & update runner
│       ├── config.cfg.tpl         # Configuration template (if required by upstream)
│       └── README.md              # Documentation, ports, credentials, requirements
└── skills/
    └── vm-appliance-pattern/
        └── SKILL.md
```

---

## 3. Core Appliance Deployer Invariants

Every `appliances/<appliance>/deploy.sh` script MUST strictly adhere to the following rules:

### A. Pre-Flight Layer 1 Dependency Assertion
Deployer scripts must never execute blindly against an unprovisioned or unreachable target. Always assert SSH connectivity before proceeding:

```bash
if ! ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "${SSH_USER}@${TARGET_HOST}" "true" 2>/dev/null; then
    echo "[-] Error: Target host '${TARGET_HOST}' is unreachable via SSH." >&2
    echo "    Ensure Layer 1 (VM provisioning via vm-provisioner) is complete first." >&2
    exit 1
fi
```

### B. Virtual Memory / Swap Guard
Upstream appliances often compile Node.js, Go, or Rust packages during installation (e.g. Vite, TypeScript, webpack, yarn). On VMs sized with 2–4 GB RAM, parallel compilation across multiple vCPUs can trigger Linux kernel Out-Of-Memory (OOM) kills.

Every deployer that involves native compilation MUST ensure a swapfile exists before compiling:

```bash
if ! grep -q -v '^Filename' /proc/swaps; then
    echo "[*] Creating 4GB swapfile to prevent build OOM..."
    sudo fallocate -l 4G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=4096 status=none
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile >/dev/null
    sudo /sbin/swapon /swapfile || sudo swapon /swapfile
    if ! grep -q '/swapfile' /etc/fstab; then
        echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
    fi
fi
```

### C. Firewall Punching (`ufw`)
VMs provisioned by `vm-provisioner` enable `ufw` with default-deny on incoming ports (except port 22). Deployer scripts must explicitly punch holes for their required application ports:

```bash
if command -v ufw >/dev/null 2>&1 && sudo ufw status | grep -q "Status: active"; then
    sudo ufw allow "${PORT}/tcp" >/dev/null
fi
```

### D. Zero-Interaction (Unattended) Execution
Deployer scripts must never block on interactive prompts (`[y/N]`, password input, debconf dialogs).
* Set `DEBIAN_FRONTEND=noninteractive`.
* Supply pre-populated configuration files (e.g. `xo-install.cfg`).
* Pass flags like `--install`, `--update`, `-y`, or `--batch`.

### E. Idempotence & Day-2 Updates
Deployers must support both initial installation and day-2 updates:
* Check if the service or binary already exists.
* If present, switch automatically to `--update` or accept a `--update` CLI flag.
* Retain state, logs, and database files across updates.

### F. Service Assertion
Always end the script by asserting that the relevant systemd service is active and the application port is answering:

```bash
ssh "${SSH_USER}@${TARGET_HOST}" "systemctl is-active --quiet ${SERVICE_NAME}"
```
