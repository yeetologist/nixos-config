#!/usr/bin/env bash
# Convert a directory (default: ~/.cache) into a nested Btrfs subvolume so
# Snapper snapshots of /home skip it (Btrfs snapshots are non-recursive).
# Safe to re-run: exits cleanly if the target is already a Btrfs subvolume.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

target="${1:-$HOME/.cache}"
target="${target%/}"
parent="$(dirname "$target")"

[ -d "$parent" ] || die "parent directory does not exist: $parent"

fstype="$(findmnt -no FSTYPE -T "$parent" 2>/dev/null || true)"
[ "$fstype" = "btrfs" ] || die "$parent is not on a btrfs filesystem (found: ${fstype:-unknown})"

if [ -e "$target" ]; then
  [ -d "$target" ] && [ ! -L "$target" ] || die "$target exists and is not a regular directory"
  if [ "$(stat -c %i "$target")" = "256" ]; then
    echo "already a btrfs subvolume: $target"
    exit 0
  fi

  tmp="${target}.subvol-new.$$"
  backup="${target}.subvol-old.$$"
  trap 'if [ -d "$tmp" ]; then btrfs subvolume delete "$tmp" >/dev/null 2>&1 || rm -rf "$tmp"; fi' EXIT

  echo "creating subvolume: $tmp"
  btrfs subvolume create "$tmp" >/dev/null
  echo "reflinking contents from $target..."
  cp -a --reflink=auto "$target/." "$tmp/"
  mv "$target" "$backup"
  mv "$tmp" "$target"
  trap - EXIT
  rm -rf "$backup"
else
  btrfs subvolume create "$target" >/dev/null
fi

echo "done: $target is now a btrfs subvolume (inode $(stat -c %i "$target"))"
