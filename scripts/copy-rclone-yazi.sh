#!/usr/bin/env bash
# Copies files or folders from mounted rclone drives (~/mnt/<remote>) or local paths
# to /data/dl/rclone_dl via rclone.
# Usage: copy-rclone-yazi.sh <path>...
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"
need rclone

mnt=$HOME/mnt
dest_root=/data/dl/rclone_dl
# Mount dirs are named after the remote (see hosts/tuf/home.nix in nixos-config).
declare -A remote_map=([alldebrid_1]=alldebrid_1: [realdebrid]=realdebrid: [gcrypt]=gcrypt:)

usage() {
    cat <<'EOF'
Copies files or folders from mounted rclone drives (~/mnt/<remote>) or local paths
to /data/dl/rclone_dl via rclone.
Usage: copy-rclone-yazi <path>...
EOF
}

[[ ${1:-} == -h || ${1:-} == --help ]] && { usage; exit 0; }
(( $# )) || { usage >&2; exit 1; }
for file in "$@"; do
    abs=$(realpath -m -- "$file")
    key='' sub=${abs##*/}
    if [[ $abs =~ ^$mnt/([^/]+)/?(.*)$ ]]; then
        key=${BASH_REMATCH[1]} sub=${BASH_REMATCH[2]}
    fi
    if [[ -n $key && -n ${remote_map[$key]:-} ]]; then
        source=${remote_map[$key]}$sub
    else
        source=$file
    fi

    rel=${sub#magnets}; rel=${rel#/}
    if [[ -d $file ]]; then
        dest=$dest_root/$rel
    else
        parent=$(dirname -- "$rel")
        if [[ -z $parent || $parent == . ]]; then dest=$dest_root; else dest=$dest_root/$parent; fi
    fi
    dest=${dest%/}
    rclone copy "$source" "$dest" --transfers 16 --multi-thread-streams 8 --progress
done
