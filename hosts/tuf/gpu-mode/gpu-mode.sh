# shellcheck shell=bash
# Switch between Standard (Hybrid), Eco (iGPU-only), and Ultimate (dGPU-only MUX)
# across reboots in a single NixOS generation via /var/lib/gpu-mode/mode.
CFG="/home/@USER@/.config/ghelper/config.json"
MODE_FILE="/var/lib/gpu-mode/mode"
STATE_DIR="/run/gpu-mode"
LOCK_FILE="$STATE_DIR/lock"
PENDING_MUX_FILE="$STATE_DIR/pending-mux"
PENDING_MODE_FILE="$STATE_DIR/pending-mode"
ECO_ACTIVE_FILE="$STATE_DIR/eco-active"

usage() {
  cat <<'USAGE_EOF'
Usage: gpu-mode [status | eco | standard | ultimate | toggle] [--no-reboot]

  status     Show current GPU mode, MUX state, and RTX 4070 status (no root needed)
  eco        Switch to Eco (iGPU-only, dGPU powered off in firmware) and reboot
  standard   Switch to Standard (Hybrid, MUX=1) and reboot
  ultimate   Switch to Ultimate (dGPU-only, MUX=0) and reboot
  toggle     Reboot into Eco if currently Standard, or Standard if currently Eco/Ultimate
USAGE_EOF
}

find_attr() {
  for path in "$@"; do
    if [ -f "$path" ]; then
      echo "$path"
      return 0
    fi
  done
  return 1
}

read_attr() {
  local p
  if p="$(find_attr "$@")"; then
    cat "$p" 2>/dev/null || true
  else
    echo "?"
  fi
}

dgpu_attr() {
  find_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value \
    /sys/devices/platform/asus-nb-wmi/dgpu_disable
}

mux_attr() {
  find_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
    /sys/devices/platform/asus-nb-wmi/gpu_mux_mode
}

boot_id() {
  cat /proc/sys/kernel/random/boot_id 2>/dev/null || true
}

read_pending_mux() {
  if [ -f "$PENDING_MUX_FILE" ]; then
    cat "$PENDING_MUX_FILE" 2>/dev/null || true
  fi
}

read_pending_mode() {
  if [ -f "$PENDING_MODE_FILE" ]; then
    cat "$PENDING_MODE_FILE" 2>/dev/null || true
  fi
}

read_configured_mode() {
  if [ -f "$MODE_FILE" ]; then
    tr -d '[:space:]' < "$MODE_FILE" 2>/dev/null || true
  fi
}

write_mode_file() {
  local mode="$1"
  install -d -m 0755 "$(dirname "$MODE_FILE")"
  local tmp
  tmp="$(mktemp "$(dirname "$MODE_FILE")/.mode.XXXXXX")"
  printf '%s\n' "$mode" > "$tmp"
  chmod 0644 "$tmp"
  mv -f "$tmp" "$MODE_FILE"
}

ghelper_mux_zero_latched_this_boot() {
  local stored cur
  [ -f "$CFG" ] || return 1
  cur="$(boot_id)"
  [ -n "$cur" ] || return 1
  stored="$(jq -r '.mux_zero_latched_boot_id // empty' "$CFG" 2>/dev/null || true)"
  [ -n "$stored" ] && [ "$stored" = "$cur" ]
}

mux_zero_latched_this_boot() {
  [ "$(read_pending_mux)" = "0" ] || ghelper_mux_zero_latched_this_boot
}

mux_one_latched_this_boot() {
  [ "$(read_pending_mux)" = "1" ]
}

current_mode() {
  local dgpu mux
  dgpu="$(read_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value \
    /sys/devices/platform/asus-nb-wmi/dgpu_disable)"
  mux="$(read_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
    /sys/devices/platform/asus-nb-wmi/gpu_mux_mode)"
  if [ "$dgpu" = "1" ] || [ -f "$ECO_ACTIVE_FILE" ] || grep -qw 'module_blacklist=nvidia' /proc/cmdline; then
    echo "eco"
  elif [ "$mux" = "0" ]; then
    echo "ultimate"
  else
    echo "standard"
  fi
}

show_status() {
  local dgpu mux pci_state driver_loaded mode pending_mux pending_mode configured_mode next_mode
  mode="$(current_mode)"
  dgpu="$(read_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value \
    /sys/devices/platform/asus-nb-wmi/dgpu_disable)"
  mux="$(read_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
    /sys/devices/platform/asus-nb-wmi/gpu_mux_mode)"
  pending_mux="$(read_pending_mux)"
  pending_mode="$(read_pending_mode)"
  configured_mode="$(read_configured_mode)"
  next_mode="$pending_mode"
  if [ -z "$next_mode" ] && [ -n "$configured_mode" ] && [ "$configured_mode" != "$mode" ]; then
    next_mode="$configured_mode"
  fi
  if [ -d /sys/module/nvidia ]; then
    driver_loaded="loaded"
  else
    driver_loaded="not loaded"
  fi
  if [ -f /sys/bus/pci/devices/0000:01:00.0/power/runtime_status ]; then
    pci_state="$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status)"
  else
    pci_state="powered off (not on PCI bus)"
  fi
  printf 'Mode:          %s\n' "$mode"
  if [ -n "$next_mode" ]; then
    printf 'Next boot:     %s\n' "$next_mode"
  fi
  printf 'dgpu_disable:  %s\n' "$dgpu"
  if [ "$pending_mux" = "0" ] || { [ -z "$pending_mux" ] && ghelper_mux_zero_latched_this_boot && [ "$mux" != "0" ]; }; then
    printf 'gpu_mux_mode:  %s (pending 0/Ultimate on next reboot)\n' "$mux"
  elif [ "$pending_mux" = "1" ]; then
    printf 'gpu_mux_mode:  %s (pending 1/Hybrid on next reboot)\n' "$mux"
  else
    printf 'gpu_mux_mode:  %s\n' "$mux"
  fi
  printf 'nvidia module: %s\n' "$driver_loaded"
  printf 'RTX 4070 PCI:  %s\n' "$pci_state"
}

# Stop G-Helper and wait until its process + shutdown hook fully exit before
# mutating firmware or config.json (prevents stale in-memory cache from re-writing
# dgpu_disable=1 on SIGTERM or clobbering config.json).
stop_ghelper() {
  local uid="@USER_UID@"
  local runtime_dir="/run/user/$uid"
  local was_running=0

  if pgrep -u "$uid" -x ghelper >/dev/null 2>&1; then
    was_running=1
  fi

  if [ -S "$runtime_dir/bus" ]; then
    runuser -u "@USER@" -- env \
      XDG_RUNTIME_DIR="$runtime_dir" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus" \
      @SYSTEMCTL@ --user stop app-ghelper@autostart.service 2>/dev/null || true
  fi

  if pgrep -u "$uid" -x ghelper >/dev/null 2>&1; then
    pkill -TERM -u "$uid" -x ghelper 2>/dev/null || true
  fi

  local deadline=$((SECONDS + 10))
  while pgrep -u "$uid" -x ghelper >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "gpu-mode: ghelper did not exit within 10s; aborting to avoid shutdown-hook race" >&2
      exit 1
    fi
    sleep 0.2
  done

  if [ "$was_running" -eq 1 ]; then
    echo "gpu-mode: stopped ghelper before firmware/config update"
  fi
}

# Strict argument validation before privilege escalation (prevents typos like
# --no-rebot from silently triggering a reboot).
cmd=""
no_reboot=0
for arg in "$@"; do
  case "$arg" in
    --no-reboot)
      if [ "$no_reboot" -eq 1 ]; then
        echo "gpu-mode: duplicate option '--no-reboot'" >&2
        usage >&2
        exit 2
      fi
      no_reboot=1
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    -*)
      echo "gpu-mode: unknown option '$arg'" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [ -n "$cmd" ]; then
        echo "gpu-mode: unexpected extra argument '$arg'" >&2
        usage >&2
        exit 2
      fi
      cmd="$arg"
      ;;
  esac
done

cmd="${cmd:-status}"

case "$cmd" in
  status)
    if [ "$no_reboot" -eq 1 ]; then
      echo "gpu-mode: '--no-reboot' cannot be used with 'status'" >&2
      exit 2
    fi
    show_status
    exit 0
    ;;
  eco|standard|ultimate|toggle)
    ;;
  *)
    echo "gpu-mode: unknown command '$cmd'" >&2
    usage >&2
    exit 2
    ;;
esac

if [ "$EUID" -ne 0 ]; then
  if [ -t 0 ]; then
    exec /run/wrappers/bin/sudo "$0" "$@"
  else
    exec /run/wrappers/bin/pkexec "$0" "$@"
  fi
fi

# Serialize concurrent invocations and store boot-scoped pending MUX/mode state.
install -d -m 0755 "$STATE_DIR"
exec 9>"$LOCK_FILE"
flock 9

if [ "$cmd" = "toggle" ]; then
  if [ "$(current_mode)" = "standard" ]; then
    cmd="eco"
  else
    cmd="standard"
  fi
fi

# Fail closed if hardware MUX sysfs is missing or unreadable.
if ! mux_path="$(mux_attr)"; then
  echo "gpu-mode: gpu_mux_mode sysfs attribute not found; aborting safely" >&2
  exit 1
fi
cur_mux="$(cat "$mux_path" 2>/dev/null || true)"
if [ "$cur_mux" != "0" ] && [ "$cur_mux" != "1" ]; then
  echo "gpu-mode: unexpected gpu_mux_mode value '${cur_mux:-<empty>}'; aborting safely" >&2
  exit 1
fi

case "$cmd" in
  eco)
    if mux_zero_latched_this_boot; then
      echo "gpu-mode: refused — Ultimate (gpu_mux_mode=0) was already latched in this boot session." >&2
      echo "Reboot first (ASUS firmware may ignore a second MUX change before reboot), then run 'gpu-mode eco'." >&2
      exit 1
    fi

    stop_ghelper

    if [ "$cur_mux" = "0" ] && ! mux_one_latched_this_boot; then
      echo 1 > "$mux_path"
      printf '1\n' > "$PENDING_MUX_FILE"
      echo "gpu-mode: latched gpu_mux_mode=1 (Hybrid) for 1-reboot Ultimate -> Eco switch"
    fi

    write_mode_file eco
    printf 'eco\n' > "$PENDING_MODE_FILE"
    gpu-mode-sync-config eco
    echo "gpu-mode: next boot set to Eco (iGPU-only)"
    ;;

  standard)
    if mux_zero_latched_this_boot; then
      echo "gpu-mode: refused — Ultimate (gpu_mux_mode=0) was already latched in this boot session." >&2
      echo "Reboot first (ASUS firmware may ignore a second MUX change before reboot), then run 'gpu-mode standard'." >&2
      exit 1
    fi

    stop_ghelper
    write_mode_file standard

    if [ "$cur_mux" = "0" ] && ! mux_one_latched_this_boot; then
      echo 1 > "$mux_path"
      printf '1\n' > "$PENDING_MUX_FILE"
      echo "gpu-mode: latched gpu_mux_mode=1 (Hybrid)"
    fi

    printf 'standard\n' > "$PENDING_MODE_FILE"
    gpu-mode-sync-config standard
    echo "gpu-mode: next boot set to Standard (Hybrid)"
    ;;

  ultimate)
    if mux_one_latched_this_boot; then
      echo "gpu-mode: refused — Hybrid (gpu_mux_mode=1) was already latched in this boot session." >&2
      echo "Reboot first (ASUS firmware may ignore a second MUX change before reboot), then run 'gpu-mode ultimate'." >&2
      exit 1
    fi

    if ! dgpu_path="$(dgpu_attr)"; then
      echo "gpu-mode: dgpu_disable sysfs attribute not found; aborting safely" >&2
      exit 1
    fi

    stop_ghelper

    # ASUS firmware requires dGPU enabled before latching gpu_mux_mode=0.
    if [ "$(cat "$dgpu_path" 2>/dev/null || true)" = "1" ]; then
      echo "gpu-mode: re-enabling dGPU before switching MUX to Ultimate"
      echo 0 > "$dgpu_path"
      deadline=$((SECONDS + 5))
      while [ "$(cat "$dgpu_path" 2>/dev/null || true)" != "0" ]; do
        if [ "$SECONDS" -ge "$deadline" ]; then
          echo "gpu-mode: dgpu_disable did not transition to 0 within 5s; aborting MUX change" >&2
          exit 1
        fi
        sleep 0.2
      done
    fi

    # Persist ultimate BEFORE latching MUX=0 so next boot never enters Eco.
    write_mode_file ultimate

    did_latch_zero=0
    if [ "$cur_mux" = "1" ] && ! mux_zero_latched_this_boot; then
      echo 0 > "$mux_path"
      printf '0\n' > "$PENDING_MUX_FILE"
      did_latch_zero=1
      echo "gpu-mode: latched gpu_mux_mode=0 (Ultimate)"
    fi

    printf 'ultimate\n' > "$PENDING_MODE_FILE"
    if [ "$did_latch_zero" -eq 1 ]; then
      gpu-mode-sync-config ultimate --latch-mux-zero
    else
      gpu-mode-sync-config ultimate
    fi
    echo "gpu-mode: next boot set to Ultimate (dGPU-only)"
    ;;
esac

if [ "$no_reboot" -eq 0 ]; then
  echo "gpu-mode: rebooting..."
  systemctl reboot
fi
