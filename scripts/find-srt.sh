#!/usr/bin/env bash
# Ripgrep search inside .srt subtitle files.
# Usage: find-srt.sh [-a|--all] <query> [path]   (args may be given in either order)
set -euo pipefail
BIN_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
. "$BIN_DIR/lib/common.sh"

usage() {
    cat <<'EOF'
Ripgrep search inside .srt subtitle files.
Usage: find-srt [-a|--all] <query> [path]   (args may be given in either order)
EOF
}

all=0; pos=()
for a in "$@"; do
    case $a in -a|--all) all=1 ;; -h|--help) usage; exit 0 ;; *) pos+=("$a") ;; esac
done
(( ${#pos[@]} >= 1 )) || die "Usage: find-srt [-a] <query> [path]"
first=${pos[0]} second=${pos[1]:-}

if [[ -z $second ]]; then query=$first target=.
elif [[ -e $first ]]; then query=$second target=$first
elif [[ -e $second ]]; then query=$first target=$second
else query=$second target=$first
fi

# A media file next to its subtitle: search the matching .srt instead.
if [[ -f $target ]]; then
    srt="${target%.*}.srt"
    [[ -f $srt ]] && target=$srt
fi

args=(-i -B 2)
(( all )) || args+=(-m 1)
[[ -d $target ]] && args+=(-g '*.srt')
exec rg "${args[@]}" -- "$query" "$target"
