#!/usr/bin/env bash
# Moves loose screenshots into <root>/yyyy/yyyy-MM by mtime. Re-run anytime; never overwrites.
# Usage: sort-screenshots.sh [-w|--what-if] [root]   (default root: ~/Pictures/Screenshots)
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"

usage() {
    cat <<'EOF'
Moves loose screenshots into <root>/yyyy/yyyy-MM by mtime. Re-run anytime; never overwrites.
Usage: sort-screenshots [-w|--what-if] [root]   (default root: ~/Pictures/Screenshots)
EOF
}

what_if=0; root=''
for a in "$@"; do
    case $a in -w|--what-if) what_if=1 ;; -h|--help) usage; exit 0 ;; *) root=$a ;; esac
done
root=${root:-$HOME/Pictures/Screenshots}
[[ -d $root ]] || die "Not a directory: $root"

moved=0
shopt -s nullglob nocaseglob
for f in "$root"/*.png "$root"/*.jpg "$root"/*.jpeg; do
    [[ -f $f ]] || continue
    name=${f##*/}
    ym=$(date -r "$f" +%Y-%m)
    dest_dir="$root/${ym%%-*}/$ym"
    if [[ -e $dest_dir/$name ]]; then
        warn "Skip (exists): $name"; continue
    fi
    if (( what_if )); then
        echo "[WhatIf] $f -> $dest_dir/$name"
    else
        mkdir -p "$dest_dir" && mv -n -- "$f" "$dest_dir/$name"
    fi
    moved=$((moved + 1))
done
echo "Moved $moved file(s)."
