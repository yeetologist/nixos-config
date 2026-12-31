# shellcheck shell=bash
# Early-boot stage-2 hook (runs BEFORE systemd-udevd and systemd-modules-load).
# Reads persistent target mode from /var/lib/gpu-mode/mode (read-only safe) and
# inspects hardware gpu_mux_mode before udev probes modules:
# - When Eco is requested AND hardware gpu_mux_mode is confirmed 1 (Hybrid),
#   writes /run/modprobe.d/99-gpu-mode-eco.conf and /run/gpu-mode/eco-active so
#   NVIDIA modules (and nvidia_wmi_ec_backlight) never load during boot.
# - When hardware gpu_mux_mode is 0 (Ultimate, dGPU-only MUX), clears Eco and
#   WMI backlight overrides so acpi_backlight=native leaves NVIDIA's native
#   nvidia_0 backlight in control of the panel PWM.
# - When Standard (Hybrid, MUX=1) is active (or fail-closed with unknown MUX
#   for non-Ultimate targets), writes /run/modprobe.d/99-gpu-mode-backlight.conf
#   with `options nvidia_wmi_ec_backlight force=1` so the WMI EC backlight probes
#   despite acpi_backlight=native on the kernel cmdline.
MODE_FILE="/var/lib/gpu-mode/mode"
MODPROBE_DIR="/run/modprobe.d"
ECO_MODPROBE_FILE="$MODPROBE_DIR/99-gpu-mode-eco.conf"
BACKLIGHT_MODPROBE_FILE="$MODPROBE_DIR/99-gpu-mode-backlight.conf"
STATE_DIR="/run/gpu-mode"
ECO_ACTIVE_FILE="$STATE_DIR/eco-active"

clear_gpu_mode_overrides() {
  rm -f "$ECO_MODPROBE_FILE" "$ECO_ACTIVE_FILE" "$BACKLIGHT_MODPROBE_FILE"
}

write_standard_backlight_conf() {
  rm -f "$ECO_MODPROBE_FILE" "$ECO_ACTIVE_FILE"
  install -d -m 0755 "$MODPROBE_DIR"
  local tmp
  tmp="$(mktemp "$MODPROBE_DIR/.99-gpu-mode-backlight.XXXXXX")"
  cat > "$tmp" <<'BACKLIGHT_EOF'
# Generated at early boot by asus-gpu-mode-prepare.service (Standard/Hybrid mode).
# Override acpi_backlight=native so nvidia_wmi_ec_backlight controls the panel PWM.
options nvidia_wmi_ec_backlight force=1
BACKLIGHT_EOF
  chmod 0644 "$tmp"
  mv -f "$tmp" "$BACKLIGHT_MODPROBE_FILE"
}

wait_mux() {
  local deadline=$((SECONDS + 3))
  while :; do
    for p in \
      /sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value \
      /sys/devices/platform/asus-nb-wmi/gpu_mux_mode; do
      if [ -f "$p" ]; then
        echo "$p"
        return 0
      fi
    done
    if [ "$SECONDS" -ge "$deadline" ]; then
      return 1
    fi
    sleep 0.1
  done
}

target="standard"
if [ -f "$MODE_FILE" ]; then
  target="$(tr -d '[:space:]' < "$MODE_FILE" 2>/dev/null || true)"
fi

# Load ASUS WMI / armoury modules to inspect hardware MUX state before udev starts.
modprobe asus_armoury 2>/dev/null || true
modprobe asus_nb_wmi 2>/dev/null || true

mux_val=""
if mux_path="$(wait_mux)"; then
  mux_val="$(cat "$mux_path" 2>/dev/null || true)"
fi

if [ "$mux_val" = "0" ]; then
  clear_gpu_mode_overrides
  if [ "$target" = "eco" ]; then
    echo "asus-gpu-mode-prepare: gpu_mux_mode is '0' (Ultimate); failing closed (allowing nvidia, using native nvidia_0 backlight)" >&2
  else
    echo "asus-gpu-mode-prepare: Ultimate mode (MUX=0; using native nvidia_0 backlight)"
  fi
  exit 0
fi

if [ "$target" != "eco" ]; then
  if [ "$target" = "ultimate" ] && [ -z "$mux_val" ]; then
    clear_gpu_mode_overrides
    echo "asus-gpu-mode-prepare: gpu_mux_mode unavailable for Ultimate target; leaving native backlight" >&2
  else
    write_standard_backlight_conf
  fi
  exit 0
fi

if [ -d /sys/module/nvidia ]; then
  echo "asus-gpu-mode-prepare: nvidia module already loaded; refusing to arm Eco blacklist in this boot" >&2
  exit 0
fi

if [ -z "$mux_val" ]; then
  echo "asus-gpu-mode-prepare: gpu_mux_mode sysfs attribute missing; failing closed (allowing nvidia)" >&2
  write_standard_backlight_conf
  exit 0
fi

if [ "$mux_val" != "1" ]; then
  echo "asus-gpu-mode-prepare: gpu_mux_mode is '${mux_val:-?}' (not 1/Hybrid); failing closed (allowing nvidia)" >&2
  write_standard_backlight_conf
  exit 0
fi

rm -f "$BACKLIGHT_MODPROBE_FILE"
install -d -m 0755 "$MODPROBE_DIR" "$STATE_DIR"
tmp="$(mktemp "$MODPROBE_DIR/.99-gpu-mode-eco.XXXXXX")"
cat > "$tmp" <<'MODPROBE_EOF'
# Generated at early boot by asus-gpu-mode-prepare.service (Eco mode active).
blacklist nvidia
blacklist nvidia_drm
blacklist nvidia_modeset
blacklist nvidia_uvm
blacklist nvidia_wmi_ec_backlight
blacklist nouveau
blacklist nova_core
install nvidia @FALSE@
install nvidia_drm @FALSE@
install nvidia_modeset @FALSE@
install nvidia_uvm @TRUE@
install nvidia_wmi_ec_backlight @FALSE@
install nouveau @FALSE@
install nova_core @FALSE@
MODPROBE_EOF
chmod 0644 "$tmp"
mv -f "$tmp" "$ECO_MODPROBE_FILE"

printf '1\n' > "$ECO_ACTIVE_FILE"
chmod 0644 "$ECO_ACTIVE_FILE"
echo "asus-gpu-mode-prepare: Eco mode armed (MUX=1; NVIDIA modules blocked before udev)"
