#!/usr/bin/env bash
# Points the active NetworkManager WiFi connection at the local NextDNS DoH proxy
# (services.nextdns on 127.0.0.1), or resets it to DHCP. NetworkManager remembers it per network.
# Usage: set-wifi-dns.sh [PROFILE | -d | --dhcp]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need nmcli

usage() {
    cat <<'EOF'
Points the active NetworkManager WiFi connection at the local NextDNS DoH proxy
(services.nextdns on 127.0.0.1), or resets it to DHCP. NetworkManager remembers it per network.
Usage: set-wifi-dns [PROFILE | -p PROFILE | --profile PROFILE | -d | --dhcp]
  set-wifi-dns ccefaf   Select a six-digit hexadecimal NextDNS profile.
  set-wifi-dns          Restore the default NextDNS profile.
  set-wifi-dns --dhcp   Use the network's DNS servers.
Changing the profile requires sudo and affects all networks using the local proxy,
including after reboot. DHCP does not change the proxy profile.
EOF
}

dhcp=0
profile=''
case ${1-} in
    -h|--help) usage; exit 0 ;;
    -d|--dhcp) dhcp=1 ;;
    *)
        if (( $# )); then
            case $1 in -p|--profile) shift ;; esac
            [[ ${1-} =~ ^[0-9a-fA-F]{6}$ ]] || die "Expected a six-digit hexadecimal NextDNS profile ID (e.g. ccefaf)"
            profile=${1,,}
        fi ;;
esac
(( $# <= 1 )) || die "Pass only one profile or --dhcp"

uuid=$(nmcli -t -f UUID,TYPE connection show --active | awk -F: '$2 == "802-11-wireless" { print $1; exit }')
[[ -n $uuid ]] || die "No active WiFi connection"

if (( dhcp )); then
    nmcli connection modify "$uuid" ipv4.dns "" ipv4.ignore-auto-dns no ipv6.ignore-auto-dns no
else
    # NetworkManager stores the DNS address, but the proxy selects the profile.
    override=/var/lib/nextdns/profile.env
    if [[ -n $profile || -f $override ]]; then
        [[ -d /var/lib/nextdns ]] || die "Rebuild NixOS to enable NextDNS profile selection"
        if [[ -n $profile ]]; then
            printf 'NEXTDNS_PROFILE=%s\n' "$profile" | sudo tee "$override" >/dev/null
        else
            sudo rm -f "$override"
        fi
        sudo systemctl restart nextdns.service
    fi
    # IPv6 DNS ignored so the network's resolver can't bypass NextDNS.
    nmcli connection modify "$uuid" ipv4.dns 127.0.0.1 ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes
fi
nmcli connection up "$uuid" >/dev/null

if (( dhcp )); then ok "WiFi DNS reset to DHCP"
else ok "WiFi DNS set to NextDNS (profile: ${profile:-default}) via local DoH proxy (127.0.0.1)"; fi
