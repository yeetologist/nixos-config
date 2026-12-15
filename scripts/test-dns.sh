#!/usr/bin/env bash
# Benchmarks DNS resolution latency across configured upstream DNS servers.
# Usage: test-dns.sh [-d|--domain DOMAIN] [-n|--count N]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"

usage() {
    cat <<'EOF'
Benchmarks DNS resolution latency across configured upstream DNS servers.
Usage: test-dns [-d|--domain DOMAIN] [-n|--count N]
EOF
}

domain=kalbar.antaranews.com count=10
while (( $# )); do
    case $1 in
        -d|--domain) domain=$2; shift ;;
        -n|--count) count=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument: $1" ;;
    esac
    shift
done
[[ $count =~ ^[1-9][0-9]*$ ]] || die "--count must be a positive integer"

servers=(
    "45.90.28.24 NextDNS" "76.76.2.46 ControlD" "1.1.1.1 Cloudflare"
    "168.110.220.247 ahmad" "94.140.14.14 adguard" "104.21.83.62 rethink"
)
if have dig; then resolver=dig; else need nslookup; resolver=nslookup; fi

query() { # ip -> exit 0 on a successful answer
    if [[ $resolver == dig ]]; then
        [[ -n $(dig "@$1" "$domain" A +short +time=2 +tries=1 2>/dev/null) ]]
    else
        nslookup -timeout=2 "$domain" "$1" 2>/dev/null | tail -n +3 | grep -q Address
    fi
}

bench() { # ip label -> one result line
    local ip=$1 label=$2 total=0 passed=0 t0 t1 i
    for ((i = 0; i < count; i++)); do
        t0=$(date +%s%N)
        if query "$ip"; then
            t1=$(date +%s%N); total=$((total + (t1 - t0) / 1000)); passed=$((passed + 1))
        fi
        sleep 0.2
    done
    if (( passed )); then
        printf 'Testing %-15s (%-10s) %sAvg: %5s ms (%d/%d passed)%s\n' "$ip" "$label" "$C_GREEN" \
            "$(awk -v t="$total" -v n="$passed" 'BEGIN{printf "%.1f", t/n/1000}')" "$passed" "$count" "$C_RESET"
    else
        printf 'Testing %-15s (%-10s) %sUnreachable / Failed%s\n' "$ip" "$label" "$C_RED" "$C_RESET"
    fi
}

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for i in "${!servers[@]}"; do
    read -r ip label <<<"${servers[i]}"
    bench "$ip" "$label" >"$tmp/$i" &
done
wait
for i in "${!servers[@]}"; do cat "$tmp/$i"; done
