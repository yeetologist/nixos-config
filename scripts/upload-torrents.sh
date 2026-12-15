#!/usr/bin/env bash
# Uploads .torrent files from a directory to AllDebrid.
# Usage: upload-torrents.sh [directory=.] [pattern='*.torrent'] [-a|--account A|B|1|2] [--api-key KEY] [--key-file-path PATH]
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need curl

usage() {
    cat <<'EOF'
Uploads .torrent files from a directory to AllDebrid.
Usage: upload-torrents [directory=.] [pattern='*.torrent'] [-a|--account A|B|1|2] [--api-key KEY] [--key-file-path PATH]
EOF
}

account=A api_key='' key_file='' pos=()
while (( $# )); do
    case $1 in
        -a|--account) account=$2; shift ;;
        --api-key) api_key=$2; shift ;;
        --key-file-path) key_file=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) die "Unknown option: $1" ;;
        *) pos+=("$1") ;;
    esac
    shift
done
directory=${pos[0]:-.} pattern=${pos[1]:-*.torrent}
[[ -d $directory ]] || die "Directory '$directory' does not exist or is not a folder."

key=$api_key
if [[ -z $key ]]; then
    ad_get_keys "$key_file"
    case ${account^^} in B|2) key=$AD_KEY_B ;; *) key=$AD_KEY_A ;; esac
fi
[[ -n $key ]] || die "API key for Account $account could not be found."

target=$(realpath -- "$directory")
files=()
shopt -s nullglob globstar
# Pattern is a glob relative to the directory (intentionally unquoted to expand).
# shellcheck disable=SC2206
candidates=("$target"/$pattern)
for f in "${candidates[@]}"; do [[ -f $f ]] && files+=("$f"); done
if (( ${#files[@]} == 0 )); then say "$C_YELLOW" "No files matching '$pattern' found in: $target"; exit 0; fi

total=${#files[@]}
say "$C_GRAY" "Target directory: $target"
say "$C_GRAY" "Matching pattern: $pattern"
say "$C_GRAY" "Account: Account $account"
ok "Found $total file(s) to upload."; echo
for i in "${!files[@]}"; do
    f=${files[i]}
    echo "--------------------------------------------------"
    info "Uploading: ${f##*/} (Account $account)"
    # Escape characters curl -F treats specially in filenames.
    fe=${f//\\/\\\\}; fe=${fe//\"/\\\"}
    resp=$(curl -sS -X POST -H @- -F "files[]=@\"$fe\"" https://api.alldebrid.com/v4/magnet/upload/file <<<"Authorization: Bearer $key" || true)
    say "$C_GRAY" "Response:"
    printf '%s\n' "$resp"
    if (( i + 1 < total )); then printf '\n'; say "$C_GRAY" "Waiting 3 seconds..."; sleep 3; fi
done
printf '\n'; ok "Finished uploading all torrents!"
