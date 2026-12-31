# shellcheck shell=bash
# Drop privileges to the desktop user and reconcile Noctalia's backlight_device override.
if [ "$EUID" -eq 0 ]; then
  exec runuser -u "@USER@" -- "$0" "$@"
fi
exec python3 "@SYNC_NOCTALIA_PY@" "$@"
