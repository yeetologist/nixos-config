# shellcheck shell=bash
# Safely reconcile G-Helper's config.json as the owning user, preserving mode bits
# and skipping writes when unchanged or when config.json is absent/malformed.
if [ "$EUID" -eq 0 ]; then
  exec runuser -u "@USER@" -- "$0" "$@"
fi

target="${1:-}"
latch_op="${2:-}"
cfg="/home/@USER@/.config/ghelper/config.json"

case "$target" in
  eco|standard|ultimate) ;;
  *)
    echo "gpu-mode-sync-config: invalid target '$target'" >&2
    exit 2
    ;;
esac

[ -f "$cfg" ] || exit 0

if ! jq -e 'type == "object"' "$cfg" >/dev/null 2>&1; then
  echo "gpu-mode-sync-config: warning: $cfg is not a valid JSON object; skipping sync" >&2
  exit 0
fi

cur_boot_id="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
cur_mode="$(jq -r '.gpu_mode // empty' "$cfg")"
cur_latch="$(jq -r '.mux_zero_latched_boot_id // empty' "$cfg")"

want_latch="$cur_latch"
update_latch=0
case "$latch_op" in
  --latch-mux-zero)
    if [ -n "$cur_boot_id" ]; then
      want_latch="$cur_boot_id"
      update_latch=1
    fi
    ;;
  --clear-stale-latch)
    if [ -n "$cur_latch" ] && [ "$cur_latch" != "$cur_boot_id" ]; then
      want_latch=""
      update_latch=1
    fi
    ;;
  "")
    ;;
  *)
    echo "gpu-mode-sync-config: unknown option '$latch_op'" >&2
    exit 2
    ;;
esac

if [ "$cur_mode" = "$target" ] && [ "$cur_latch" = "$want_latch" ]; then
  exit 0
fi

tmp="$(mktemp "${cfg}.tmp.XXXXXX")"
cleanup() {
  rm -f "$tmp"
}
trap cleanup EXIT

if [ "$update_latch" = "1" ]; then
  jq --arg m "$target" --arg b "$want_latch"     '.gpu_mode = $m | .mux_zero_latched_boot_id = $b' "$cfg" > "$tmp"
else
  jq --arg m "$target" '.gpu_mode = $m' "$cfg" > "$tmp"
fi

chmod --reference="$cfg" "$tmp"
mv "$tmp" "$cfg"
trap - EXIT
