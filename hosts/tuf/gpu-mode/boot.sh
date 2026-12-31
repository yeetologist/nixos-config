# shellcheck shell=bash
# Unified boot service for single-generation Standard / Ultimate / Eco mode.
# Runs after udev/modules-load and before display-manager/greetd, nvidia-powerd, lactd.
MODE_FILE="/var/lib/gpu-mode/mode"
ECO_ACTIVE_FILE="/run/gpu-mode/eco-active"

wait_attr() {
  local deadline=$((SECONDS + 5))
  while :; do
    for p in "$@"; do
      if [ -f "$p" ]; then
        echo "$p"
        return 0
      fi
    done
    if [ "$SECONDS" -ge "$deadline" ]; then
      return 1
    fi
    sleep 0.2
  done
}

write_mode_file() {
  local mode="$1"
  local cur=""
  if [ -f "$MODE_FILE" ]; then
    cur="$(tr -d '[:space:]' < "$MODE_FILE" 2>/dev/null || true)"
  fi
  if [ "$cur" = "$mode" ]; then
    return 0
  fi
  install -d -m 0755 "$(dirname "$MODE_FILE")"
  local tmp
  tmp="$(mktemp "$(dirname "$MODE_FILE")/.mode.XXXXXX")"
  printf '%s\n' "$mode" > "$tmp"
  chmod 0644 "$tmp"
  mv -f "$tmp" "$MODE_FILE"
}

assert_no_gpu_driver_bound() {
  local mod drv
  for mod in nvidia nvidia_drm nvidia_modeset nvidia_uvm nouveau nova_core; do
    if [ -d "/sys/module/$mod" ]; then
      echo "asus-dgpu-mode: kernel module '$mod' is loaded; refusing to disable dGPU" >&2
      return 1
    fi
  done
  if [ -L /sys/bus/pci/devices/0000:01:00.0/driver ]; then
    drv="$(basename "$(readlink -f /sys/bus/pci/devices/0000:01:00.0/driver)")"
    case "$drv" in
      nvidia|nouveau|nova_core)
        echo "asus-dgpu-mode: $drv is bound to 0000:01:00.0; refusing to disable dGPU" >&2
        return 1
        ;;
    esac
  fi
  return 0
}

unbind_siblings() {
  local dev bdf
  for dev in /sys/bus/pci/devices/0000:01:00.*; do
    [ -e "$dev" ] || continue
    bdf="$(basename "$dev")"
    [ "$bdf" != "0000:01:00.0" ] || continue
    if [ -L "$dev/driver" ]; then
      echo "asus-dgpu-mode: unbinding sibling $bdf"
      if ! echo "$bdf" > "$dev/driver/unbind"; then
        echo "asus-dgpu-mode: warning: failed to unbind sibling $bdf" >&2
      fi
    fi
  done
}

if ! dgpu_path="$(wait_attr \
  /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_disable/current_value \
  /sys/devices/platform/asus-nb-wmi/dgpu_disable)"; then
  echo "asus-dgpu-mode: dgpu_disable sysfs attribute not found after 5s" >&2
  exit 1
fi

if [ -f "$ECO_ACTIVE_FILE" ]; then
  # --- Eco boot path -----------------------------------------------------------
  udevadm settle --timeout=10 || true

  if ! mux_path="$(wait_attr \
    /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
    /sys/devices/platform/asus-nb-wmi/gpu_mux_mode)"; then
    echo "asus-dgpu-mode: gpu_mux_mode sysfs attribute missing; refusing to disable dGPU (fail-closed)" >&2
    exit 1
  fi

  mux_val="$(cat "$mux_path" 2>/dev/null || true)"
  if [ "$mux_val" != "1" ]; then
    echo "asus-dgpu-mode: unexpected gpu_mux_mode ('${mux_val:-?}'); refusing to disable dGPU (fail-closed)" >&2
    exit 1
  fi

  if [ "$(cat "$dgpu_path" 2>/dev/null || true)" = "1" ]; then
    echo "asus-dgpu-mode: dgpu_disable already 1 (Eco)"
    gpu-mode-sync-config eco --clear-stale-latch
    gpu-mode-sync-noctalia auto
    exit 0
  fi

  assert_no_gpu_driver_bound
  unbind_siblings
  echo "asus-dgpu-mode: writing dgpu_disable=1 (attempt 1)"
  if ! printf '1\n' | timeout 10 tee "$dgpu_path" >/dev/null; then
    echo "asus-dgpu-mode: attempt 1 write returned non-zero" >&2
  fi

  if [ "$(cat "$dgpu_path" 2>/dev/null || true)" != "1" ]; then
    echo "asus-dgpu-mode: retrying dgpu_disable=1 after PCI rescan"
    echo 1 > /sys/bus/pci/rescan 2>/dev/null || true
    sleep 0.5
    udevadm settle --timeout=5 || true
    assert_no_gpu_driver_bound
    unbind_siblings
    if ! printf '1\n' | timeout 10 tee "$dgpu_path" >/dev/null; then
      echo "asus-dgpu-mode: attempt 2 write returned non-zero" >&2
    fi
  fi

  final_val="$(cat "$dgpu_path" 2>/dev/null || true)"
  echo "asus-dgpu-mode: final dgpu_disable=${final_val:-?}"
  if [ "$final_val" != "1" ]; then
    echo "asus-dgpu-mode: failed to set dgpu_disable=1" >&2
    exit 1
  fi

  gpu-mode-sync-config eco --clear-stale-latch
  gpu-mode-sync-noctalia auto
  exit 0
fi

# --- Standard / Ultimate boot path -------------------------------------------
dgpu_val="$(cat "$dgpu_path" 2>/dev/null || true)"
if [ "$dgpu_val" = "1" ]; then
  echo "asus-dgpu-mode: re-enabling dGPU ($dgpu_path -> 0)"
  echo 0 > "$dgpu_path"

  deadline=$((SECONDS + 5))
  while [ "$(cat "$dgpu_path" 2>/dev/null || true)" != "0" ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "asus-dgpu-mode: dgpu_disable did not transition to 0 within 5s" >&2
      exit 1
    fi
    sleep 0.2
  done

  pci_dev="/sys/bus/pci/devices/0000:01:00.0"
  deadline=$((SECONDS + 30))
  while [ ! -d "$pci_dev" ]; do
    echo 1 > /sys/bus/pci/rescan 2>/dev/null || true
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "asus-dgpu-mode: 0000:01:00.0 did not reappear on PCI bus within 30s" >&2
      exit 1
    fi
    sleep 1
  done

  udevadm settle --timeout=10 || true
  modprobe nvidia_drm
  modprobe nvidia_uvm || true

  deadline=$((SECONDS + 5))
  while [ ! -d /sys/module/nvidia ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "asus-dgpu-mode: nvidia kernel module did not load after dGPU re-enable" >&2
      exit 1
    fi
    sleep 0.2
  done
  echo "asus-dgpu-mode: dGPU re-enabled and nvidia module loaded"
fi

# Read actual booted hardware MUX before selecting backlight and reconciling state.
mux_val=""
if mux_path="$(wait_attr \
  /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
  /sys/devices/platform/asus-nb-wmi/gpu_mux_mode)"; then
  mux_val="$(cat "$mux_path" 2>/dev/null || true)"
fi

if [ "$mux_val" = "0" ]; then
  # Ultimate (dGPU-only MUX): panel PWM is controlled by NVIDIA's native nvidia_0 backlight.
  # Drop nvidia_wmi_ec_backlight if loaded so firmware priority does not shadow nvidia_0.
  if [ -d /sys/class/backlight/nvidia_wmi_ec_backlight ]; then
    modprobe -r nvidia_wmi_ec_backlight 2>/dev/null || true
  fi

  deadline=$((SECONDS + 5))
  while [ ! -d /sys/class/backlight/nvidia_0 ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      break
    fi
    sleep 0.2
  done

  if [ -d /sys/class/backlight/nvidia_0 ]; then
    gpu-mode-sync-noctalia nvidia_0
  else
    echo "asus-dgpu-mode: warning: nvidia_0 backlight unavailable; leaving Noctalia backlight auto" >&2
    gpu-mode-sync-noctalia auto
  fi

  write_mode_file ultimate
  gpu-mode-sync-config ultimate --clear-stale-latch
else
  # Standard (Hybrid, MUX=1): ensure NVIDIA WMI EC backlight is active.
  if [ ! -d /sys/class/backlight/nvidia_wmi_ec_backlight ]; then
    modprobe -r nvidia_wmi_ec_backlight 2>/dev/null || true
    modprobe nvidia_wmi_ec_backlight force=1 2>/dev/null || true
    udevadm settle --timeout=5 || true
  fi

  if [ -d /sys/class/backlight/nvidia_wmi_ec_backlight ]; then
    gpu-mode-sync-noctalia nvidia_wmi_ec_backlight
  else
    echo "asus-dgpu-mode: warning: nvidia_wmi_ec_backlight unavailable; leaving Noctalia backlight auto" >&2
    gpu-mode-sync-noctalia auto
  fi

  if [ "$mux_val" = "1" ]; then
    write_mode_file standard
    gpu-mode-sync-config standard --clear-stale-latch
  fi
fi
