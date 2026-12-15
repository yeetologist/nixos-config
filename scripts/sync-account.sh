#!/usr/bin/env bash
# Runs NextDNS sync, AllDebrid 2-way sync, and AllDebrid magnet export in sequence.
set -euo pipefail
usage() {
    cat <<'EOF'
Runs NextDNS sync, AllDebrid 2-way sync, and AllDebrid magnet export in sequence.
Usage: sync-account
EOF
}

case ${1:-} in
    "") ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac

sync-nextdns
sync-alldebrid
upload-magnet
