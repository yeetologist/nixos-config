#!/usr/bin/env bash
# Points the active NetworkManager WiFi connection at the local NextDNS DoH proxy
# (services.nextdns on 127.0.0.1), or resets it to DHCP. NetworkManager remembers it per network.
# Usage: set-wifi-dns.sh [-d|--dhcp]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need nmcli

usage() {
    cat <<'EOF'
Points the active NetworkManager WiFi connection at the local NextDNS DoH proxy
(services.nextdns on 127.0.0.1), or resets it to DHCP. NetworkManager remembers it per network.
Usage: set-wifi-dns [-d|--dhcp]
EOF
}

dhcp=0
for a in "$@"; do
    case $a in -d|--dhcp) dhcp=1 ;; -h|--help) usage; exit 0 ;; *) die "Unknown argument: $a" ;; esac
done

uuid=$(nmcli -t -f UUID,TYPE connection show --active | awk -F: '$2 == "802-11-wireless" { print $1; exit }')
[[ -n $uuid ]] || die "No active WiFi connection"

if (( dhcp )); then
    nmcli connection modify "$uuid" ipv4.dns "" ipv4.ignore-auto-dns no ipv6.ignore-auto-dns no
else
    # IPv6 DNS ignored so the network's resolver can't bypass NextDNS.
    nmcli connection modify "$uuid" ipv4.dns 127.0.0.1 ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes
fi
nmcli connection up "$uuid" >/dev/null

if (( dhcp )); then ok "WiFi DNS reset to DHCP"
else ok "WiFi DNS set to NextDNS via local DoH proxy (127.0.0.1)"; fi
