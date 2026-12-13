#!/usr/bin/env bash
# ==============================================================================
# deploy.sh — Xen Orchestra appliance deployer and updater
# ------------------------------------------------------------------------------
# Layer 2 deployer for Xen Orchestra from sources on VMs provisioned by
# vm-provisioner. Uses ronivay/xenorchestrainstallerupdater upstream tooling.
#
# Usage:
#   ./appliances/xen-orchestra/deploy.sh [TARGET_HOST] [SSH_USER] [OPTIONS]
#
# Examples:
#   ./appliances/xen-orchestra/deploy.sh 192.168.21.21
#   ./appliances/xen-orchestra/deploy.sh 192.168.21.21 admin --update
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
export REPO_ROOT

TARGET_HOST="${1:-192.168.21.21}"
SSH_USER="${2:-admin}"
PORT="${PORT:-80}"
PLUGINS="${PLUGINS:-all}"
INSTALLDIR="${INSTALLDIR:-/opt/xo}"
AUTOUPDATE="${AUTOUPDATE:-true}"
MODE="auto"

# Shift positional args if provided, check for optional flags
if [[ $# -ge 1 ]]; then shift; fi
if [[ $# -ge 1 ]]; then shift; fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --update)
            MODE="update"
            shift
            ;;
        --install|--force)
            MODE="install"
            shift
            ;;
        *)
            echo "[-] Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

echo "===================================================================="
echo " Xen Orchestra Appliance Deployer (Layer 2)"
echo "===================================================================="
echo " Target host  : ${SSH_USER}@${TARGET_HOST}"
echo " Web UI port  : ${PORT}"
echo " Install dir  : ${INSTALLDIR}"
echo " Plugins      : ${PLUGINS}"
echo " Mode         : ${MODE}"
echo "===================================================================="

# 1. Pre-flight check: Is Layer 1 complete?
echo "[*] Checking connectivity to ${SSH_USER}@${TARGET_HOST}..."
if ! ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "${SSH_USER}@${TARGET_HOST}" "true" 2>/dev/null; then
    echo "[-] Error: Target host '${TARGET_HOST}' is unreachable via SSH." >&2
    echo "    Layer 1 (VM provisioning via vm-provisioner) must be completed first." >&2
    exit 1
fi
echo "[+] Layer 1 verified: target host is SSH-accessible."

# 2. Execute remote appliance installation / update
echo "[*] Executing Xen Orchestra setup on remote host..."
ssh -t "${SSH_USER}@${TARGET_HOST}" bash -s -- "${PORT}" "${PLUGINS}" "${INSTALLDIR}" "${AUTOUPDATE}" "${MODE}" <<'REMOTESH'
set -euo pipefail

PORT="$1"
PLUGINS="$2"
INSTALLDIR="$3"
AUTOUPDATE="$4"
MODE="$5"

# Swap Guard: ensure swap space exists to prevent parallel Vite/TypeScript OOM kills
if ! grep -q -v '^Filename' /proc/swaps; then
    echo "[*] Creating 4GB swapfile to provide compilation headroom..."
    sudo fallocate -l 4G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=4096 status=none
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile >/dev/null
    sudo /sbin/swapon /swapfile || sudo swapon /swapfile
    if ! grep -q '/swapfile' /etc/fstab; then
        echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
    fi
    echo "[+] 4GB swapfile initialized and active."
fi

# Ensure git is installed for cloning the upstream installer
if ! command -v git >/dev/null 2>&1; then
    echo "[*] Installing git..."
    sudo apt-get update -qq
    sudo apt-get install -y -qq git
fi

# Clone or pull upstream installer repository
INSTALLER_DIR="/opt/xo-installer"
if [ ! -d "$INSTALLER_DIR/.git" ]; then
    echo "[*] Cloning ronivay/xenorchestrainstallerupdater into ${INSTALLER_DIR}..."
    sudo mkdir -p "$INSTALLER_DIR"
    sudo chown -R "$(id -un):$(id -gn)" "$INSTALLER_DIR"
    git clone https://github.com/ronivay/xenorchestrainstallerupdater.git "$INSTALLER_DIR"
else
    echo "[*] Updating ronivay/xenorchestrainstallerupdater in ${INSTALLER_DIR}..."
    git -C "$INSTALLER_DIR" pull --ff-only
fi

# Write non-interactive xo-install.cfg
echo "[*] Writing ${INSTALLER_DIR}/xo-install.cfg..."
sudo tee "${INSTALLER_DIR}/xo-install.cfg" >/dev/null <<EOF
PORT="${PORT}"
PROXY_PORT="443"
INSTALLDIR="${INSTALLDIR}"
SELFUPGRADE=true
CONFIGUPDATE=true
REPOSITORY="https://github.com/vatesfr/xen-orchestra"
BRANCH="master"
PLUGINS="${PLUGINS}"
AUTOUPDATE="${AUTOUPDATE}"
OS_CHECK="true"
ARCH_CHECK="true"
PRESERVE="3"
INSTALL_REPOS="true"
EOF

# Determine action
cd "$INSTALLER_DIR"
export NODE_OPTIONS="--max-old-space-size=3072"

if [ "$MODE" = "update" ] || { [ "$MODE" = "auto" ] && [ -L "${INSTALLDIR}/xo-server" ]; }; then
    echo "[*] Existing installation detected; running update..."
    sudo ./xo-install.sh --update
else
    echo "[*] Fresh installation starting..."
    sudo ./xo-install.sh --install
fi

# Synchronize admin account credentials in Redis
echo "[*] Verifying admin user credentials in local Redis..."
sleep 2
if command -v xo-cli >/dev/null 2>&1; then
    ADMIN_ID=$(redis-cli get xo:user_email:admin@admin.net 2>/dev/null || true)
    if [ -n "$ADMIN_ID" ]; then
        xo-cli user.set "id=${ADMIN_ID}" username=admin >/dev/null 2>&1 || true
    fi
fi

# Punch holes in UFW firewall
if command -v ufw >/dev/null 2>&1 && sudo ufw status | grep -q "Status: active"; then
    echo "[*] Allowing port ${PORT}/tcp through UFW firewall..."
    sudo ufw allow "${PORT}/tcp" >/dev/null
    sudo ufw allow 443/tcp >/dev/null
fi

echo "[+] Remote setup completed successfully."
REMOTESH

# 3. Post-install verification
echo "[*] Verifying service status on ${TARGET_HOST}..."
ssh "${SSH_USER}@${TARGET_HOST}" "systemctl status xo-server --no-pager" || true

echo ""
echo "===================================================================="
echo "[+] Xen Orchestra is running on http://${TARGET_HOST}:${PORT}"
echo "    Default login: admin@admin.net (or admin) / admin"
echo "===================================================================="
