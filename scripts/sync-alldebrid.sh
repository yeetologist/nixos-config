#!/usr/bin/env bash
# AllDebrid 2-way magnet synchronization between Account A and Account B.
# Usage: sync-alldebrid.sh [--api-key-a KEY] [--api-key-b KEY] [--key-file-path PATH]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl jq

usage() {
    cat <<'EOF'
AllDebrid 2-way magnet synchronization between Account A and Account B.
Usage: sync-alldebrid [--api-key-a KEY] [--api-key-b KEY] [--key-file-path PATH]
EOF
}

key_a='' key_b='' key_file=''
while (( $# )); do
    case $1 in
        --api-key-a) key_a=$2; shift ;;
        --api-key-b) key_b=$2; shift ;;
        --key-file-path) key_file=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown argument: $1" ;;
    esac
    shift
done
ad_get_keys "$key_file"
key_a=${key_a:-$AD_KEY_A} key_b=${key_b:-$AD_KEY_B}
[[ -n $key_a && -n $key_b ]] || die "Both Account A and Account B API keys are required."

fetch_magnets() { # key name -> TSV hash<TAB>filename<TAB>uri
    local res
    info "Fetching magnets for $2..." >&2
    if ! res=$(ad_get "$1" "$AD_STATUS_URL"); then err "Error fetching magnets from $2"; return 0; fi
    jq -r '(if .status == "success" then .data.magnets // [] else [] end)[]
        | select((.hash // "") != "")
        | [(.hash | ascii_downcase), .filename, "magnet:?xt=urn:btih:\(.hash)&dn=\(.filename | @uri)"] | @tsv' <<<"$res"
}

mapfile -t mag_a < <(fetch_magnets "$key_a" "Account A")
ok "-> Found ${#mag_a[@]} magnet(s) in Account A."
mapfile -t mag_b < <(fetch_magnets "$key_b" "Account B")
ok "-> Found ${#mag_b[@]} magnet(s) in Account B."

declare -A has_a=() has_b=()
for r in "${mag_a[@]}"; do has_a[${r%%$'\t'*}]=1; done
for r in "${mag_b[@]}"; do has_b[${r%%$'\t'*}]=1; done
to_a=() to_b=()
for r in "${mag_a[@]}"; do [[ -n ${has_b[${r%%$'\t'*}]:-} ]] || to_b+=("$r"); done
for r in "${mag_b[@]}"; do [[ -n ${has_a[${r%%$'\t'*}]:-} ]] || to_a+=("$r"); done

printf '\n'; say "$C_YELLOW" "Sync Plan:"
echo "-> Account A needs ${#to_a[@]} magnet(s) from Account B."
echo "-> Account B needs ${#to_b[@]} magnet(s) from Account A."
echo

push() { # key name delay rows...
    local key=$1 name=$2 delay=$3 i=0 total _h fn uri; shift 3
    total=$#
    say "$C_MAGENTA" "--- Uploading to $name ---"
    for r in "$@"; do
        i=$((i + 1)); IFS=$'\t' read -r _h fn uri <<<"$r"
        info "[$i/$total] Uploading '$fn' to $name..."
        ad_upload_magnet "$key" "$uri" >/dev/null || warn "WARNING: upload failed for '$fn'"
        sleep "$delay"
    done
}
(( ${#to_b[@]} )) && push "$key_b" "Account B" 2 "${to_b[@]}"
(( ${#to_a[@]} )) && push "$key_a" "Account A" 3 "${to_a[@]}"

printf '\n==================================================\n'
ok "Sync completed! Both accounts are now in parity."
