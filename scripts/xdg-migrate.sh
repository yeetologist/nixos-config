#!/usr/bin/env bash
# Close affected applications first. After rollback, also revert the Nix settings.
set -euo pipefail
umask 077
mode=${1:---dry-run}
if (( $# > 1 )) || [[ $mode != --dry-run && $mode != --apply && $mode != --rollback ]]; then
  echo "Usage: $0 [--dry-run|--apply|--rollback]" >&2
  exit 2
fi

cd "${HOME:?}"
# Lock the directory so even a dry run creates no files.
exec 9< .
flock -n 9 || { echo "Migration already running" >&2; exit 1; }
manifest=.local/state/xdg-migrate/moves.tsv
paths=(
  ".android .local/share/android"
  ".gradle .local/share/gradle"
  ".rustup .local/share/rustup"
  ".npm .cache/npm"
  ".nuget/packages .cache/nuget/packages"
  ".nv/ComputeCache .cache/nvidia/ComputeCache"
  ".python_history .local/state/python_history"
  ".vim/undodir .local/state/nvim/undo"
  "cliproxy-agy.json .config/cliproxy/agy.json"
)

exists() { [[ -e $1 || -L $1 ]]; }
fail() { echo "$*" >&2; exit 1; }

# Only use known paths for rollback, never execute paths from the manifest.
[[ ! -L $manifest ]] || fail "Refusing symlinked manifest"
pending=()
for pair in "${paths[@]}"; do
  read -r old new <<< "$pair"
  if [[ $mode == --rollback ]]; then
    [[ -f $manifest ]] || continue
    grep -Fxq "$old"$'\t'"$new" "$manifest" || continue
    src=$new dst=$old
  else
    src=$old dst=$new
  fi
  exists "$src" || continue
  [[ ! -L $src ]] || fail "Refusing symlink: $src"
  exists "$dst" && fail "Destination exists: $dst"
  pending+=("$src $dst")
  printf '%s -> %s\n' "$src" "$dst"
done

if (( ! ${#pending[@]} )); then
  echo "Nothing to move."
  exit 0
fi
[[ $mode != --dry-run ]] || exit 0
mkdir -p "${manifest%/*}"
for pair in "${pending[@]}"; do
  read -r src dst <<< "$pair"
  mkdir -p "$(dirname "$dst")"
  # A skipped no-clobber move may still return success.
  mv -nT -- "$src" "$dst"
  exists "$src" && fail "Move skipped: $src"
  if [[ $mode == --apply ]]; then
    printf '%s\t%s\n' "$src" "$dst" >> "$manifest"
    case $src in
      .vim/*|.nv/*) rmdir --ignore-fail-on-non-empty "${src%/*}" ;;
    esac
  else
    # Retire each completed entry so a later rollback cannot move new data.
    awk -v old="$dst" '$1 != old' "$manifest" > "$manifest.tmp"
    mv -T "$manifest.tmp" "$manifest"
  fi
done
