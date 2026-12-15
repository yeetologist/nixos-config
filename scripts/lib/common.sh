# shellcheck shell=bash
# shellcheck disable=SC2034  # color vars are consumed by sourcing scripts
# Shared helpers for bash ports (colors, logging, AllDebrid key loader).
# Source with:  . "$BIN_DIR/lib/common.sh"

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    # shellcheck disable=SC2034
    C_RED=$'\e[31m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_CYAN=$'\e[36m'
    # shellcheck disable=SC2034
    C_MAGENTA=$'\e[35m' C_DIM=$'\e[2;36m' C_GRAY=$'\e[90m' C_RESET=$'\e[0m'
else
    # shellcheck disable=SC2034
    C_MAGENTA='' C_RED='' C_GREEN='' C_YELLOW='' C_CYAN='' C_DIM='' C_GRAY='' C_RESET=''
fi
# shellcheck disable=SC2034
BIN_DATA_DIR="${BIN_DATA_DIR:-/data/dl/Programs/bin}"

say()  { printf '%s%s%s\n' "$1" "$2" "$C_RESET"; }
info() { say "$C_CYAN" "$*"; }
ok()   { say "$C_GREEN" "$*"; }
warn() { say "$C_YELLOW" "$*" >&2; }
err()  { say "$C_RED" "$*" >&2; }
die()  { err "$*"; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }
need() { local c; for c in "$@"; do have "$c" || die "Required command not found: $c"; done; }

# Mask a secret for display: first 4 + last 4 chars.
mask_key() {
    local k=${1:-}
    if [[ -z $k ]]; then printf '(none)'; elif (( ${#k} <= 8 )); then printf '****'
    else printf '%s...%s' "${k:0:4}" "${k: -4}"; fi
}

# Load AllDebrid keys from KEY=VALUE file into AD_KEY_A / AD_KEY_B.
# Accepts ACCOUNT_A/KEY_A and ACCOUNT_B/KEY_B. Optional arg: path.
ad_get_keys() {
    local path=${1:-$BIN_DATA_DIR/alldebrid_key.txt} line k v
    [[ -f $path ]] || die "AllDebrid key file not found at '$path'."
    AD_KEY_A='' AD_KEY_B=''
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        line="${line#"${line%%[![:space:]]*}"}"
        [[ -z $line || $line == \#* || $line != *=* ]] && continue
        k=${line%%=*} v=${line#*=}
        k="${k%"${k##*[![:space:]]}"}"
        v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
        v=${v#\"}; v=${v%\"}; v=${v#\'}; v=${v%\'}
        case $k in
            ACCOUNT_A) AD_KEY_A=$v ;; KEY_A) [[ -z $AD_KEY_A ]] && AD_KEY_A=$v ;;
            ACCOUNT_B) AD_KEY_B=$v ;; KEY_B) [[ -z $AD_KEY_B ]] && AD_KEY_B=$v ;;
        esac
    done < "$path"
    export AD_KEY_A AD_KEY_B
}

# AllDebrid API helpers. Keys go via Authorization header, never argv-visible URLs.
# shellcheck disable=SC2034
AD_STATUS_URL=https://api.alldebrid.com/v4.1/magnet/status
AD_UPLOAD_URL=https://api.alldebrid.com/v4/magnet/upload
AD_DELETE_URL=https://api.alldebrid.com/v4/magnet/delete

ad_get() { # key url -> JSON on stdout
    curl -sS --max-time 60 -H @- "$2" <<<"Authorization: Bearer $1"
}
ad_upload_magnet() { # key magnet_uri -> JSON on stdout
    curl -sS --max-time 60 -X POST -H @- -F "magnets[]=$2" "$AD_UPLOAD_URL" <<<"Authorization: Bearer $1"
}
ad_delete_magnet() { # key id -> JSON on stdout
    curl -sS --max-time 30 -X POST -H @- --data-urlencode "id=$2" "$AD_DELETE_URL" <<<"Authorization: Bearer $1"
}

# Parse a size like 500mb, 1gb, 1.5GiB, 1024 into bytes (decimal units like nushell; *ib = binary).
parse_size() {
    local s=${1,,} n u
    [[ $s =~ ^([0-9]+(\.[0-9]+)?)[[:space:]]*([kmgt]i?b?|b)?$ ]] || return 1
    n=${BASH_REMATCH[1]} u=${BASH_REMATCH[3]}
    awk -v n="$n" -v u="$u" 'BEGIN{
        m["b"]=1; m[""]=1
        m["k"]=m["kb"]=1e3; m["m"]=m["mb"]=1e6; m["g"]=m["gb"]=1e9; m["t"]=m["tb"]=1e12
        m["ki"]=m["kib"]=1024; m["mi"]=m["mib"]=1048576; m["gi"]=m["gib"]=1073741824; m["ti"]=m["tib"]=1099511627776
        printf "%.0f", n*m[u] }'
}
