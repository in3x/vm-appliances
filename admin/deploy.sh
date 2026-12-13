#!/usr/bin/env bash
# ==============================================================================
# deploy.sh — Master appliance deployment dispatcher
# ------------------------------------------------------------------------------
# Dispatches execution to the matching appliance runner under appliances/<name>/
#
# Usage:
#   ./admin/deploy.sh [OPTIONS] <APPLIANCE> <TARGET_IP> [SSH_USER] [EXTRA_FLAGS]
#
# Examples:
#   ./admin/deploy.sh --list
#   ./admin/deploy.sh xen-orchestra 192.168.21.21
#   ./admin/deploy.sh xen-orchestra 192.168.21.21 admin --update
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
export REPO_ROOT

APPLIANCES_DIR="$REPO_ROOT/appliances"

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] <APPLIANCE> <TARGET_HOST> [SSH_USER] [EXTRA_FLAGS]

Dispatch Layer 2 appliance deployments against provisioned virtual machines.

Arguments:
  APPLIANCE             Appliance name under appliances/ (e.g. xen-orchestra)
  TARGET_HOST           Target VM IP address or hostname
  SSH_USER              SSH username with passwordless sudo (default: admin)
  EXTRA_FLAGS           Passed directly to the appliance deployer (e.g. --update)

Options:
  -l, --list            List available appliances and exit
  -h, --help            Show this help

Examples:
  $(basename "$0") --list
  $(basename "$0") xen-orchestra 192.168.21.21
  $(basename "$0") xen-orchestra 192.168.21.21 admin --update
EOF
}

list_appliances() {
    echo "Available appliances in appliances/:"
    for d in "$APPLIANCES_DIR"/*; do
        if [[ -d "$d" && -x "$d/deploy.sh" ]]; then
            echo "  - $(basename "$d")"
        fi
    done
}

if [[ $# -eq 0 ]]; then
    show_help
    exit 0
fi

case "${1:-}" in
    -h|--help)
        show_help
        exit 0
        ;;
    -l|--list)
        list_appliances
        exit 0
        ;;
esac

APPLIANCE="$1"
shift

RUNNER="$APPLIANCES_DIR/$APPLIANCE/deploy.sh"
if [[ ! -f "$RUNNER" ]]; then
    echo "[-] Error: Appliance '$APPLIANCE' not found under appliances/." >&2
    echo "    Available appliances:" >&2
    list_appliances >&2
    exit 1
fi

if [[ ! -x "$RUNNER" ]]; then
    chmod +x "$RUNNER"
fi

exec "$RUNNER" "$@"
