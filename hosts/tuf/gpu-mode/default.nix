# ASUS TUF single-generation GPU mode switching: Standard (Hybrid), Eco (iGPU-only),
# and Ultimate (dGPU-only MUX) via `gpu-mode` + early-boot `asus-gpu-mode-prepare`
# and `asus-dgpu-mode` services (no separate NixOS specialisation / boot entry).
{
  config,
  pkgs,
  user,
  ...
}: let
  userUid = toString config.users.users.${user}.uid;

  mkScript = name: file: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text =
        builtins.replaceStrings
        ["@USER@" "@USER_UID@" "@SYSTEMCTL@" "@TRUE@" "@FALSE@" "@SYNC_NOCTALIA_PY@"]
        [user userUid "${pkgs.systemd}/bin/systemctl" "${pkgs.coreutils}/bin/true" "${pkgs.coreutils}/bin/false" "${./sync-noctalia.py}"]
        (builtins.readFile file);
    };

  gpuModeSyncConfig = mkScript "gpu-mode-sync-config" ./sync-config.sh [
    pkgs.coreutils
    pkgs.jq
    pkgs.util-linux
  ];

  gpuModeSyncNoctalia = mkScript "gpu-mode-sync-noctalia" ./sync-noctalia.sh [
    pkgs.python3
    pkgs.util-linux
  ];

  asusGpuModePrepare = mkScript "asus-gpu-mode-prepare" ./prepare.sh [
    pkgs.coreutils
    pkgs.kmod
  ];

  asusDgpuModeBoot = mkScript "asus-dgpu-mode-boot" ./boot.sh [
    pkgs.coreutils
    pkgs.kmod
    pkgs.systemd
    gpuModeSyncConfig
    gpuModeSyncNoctalia
  ];

  gpuMode = mkScript "gpu-mode" ./gpu-mode.sh [
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.jq
    pkgs.procps
    pkgs.systemd
    pkgs.util-linux
    gpuModeSyncConfig
  ];
in {
  # Keep acpi_backlight=native on the single shared cmdline so amdgpu_bl* registers
  # for Eco mode and nvidia_0 registers cleanly for Ultimate mode (MUX=0); Standard
  # (Hybrid, MUX=1) boots force nvidia_wmi_ec_backlight via /run/modprobe.d, and
  # asus-dgpu-mode reconciles Noctalia's backlight_device before login.
  boot.kernelParams = ["acpi_backlight=native"];

  environment.systemPackages = [gpuMode];

  systemd.tmpfiles.rules = [
    "d /var/lib/gpu-mode 0755 root root -"
  ];

  # Early stage-2 hook: runs before systemd-udevd and systemd-modules-load so that
  # Eco blocks NVIDIA modules via /run/modprobe.d, Standard (MUX=1) enables
  # nvidia_wmi_ec_backlight force=1 before udev probes WMI devices, and Ultimate
  # (MUX=0) leaves native nvidia_0 without forcing WMI EC backlight.
  systemd.services.asus-gpu-mode-prepare = {
    description = "Prepare ASUS GPU mode before udev/module loading";
    wantedBy = ["sysinit.target"];
    before = [
      "systemd-udevd.service"
      "systemd-udevd-kernel.socket"
      "systemd-udevd-varlink.socket"
      "systemd-udev-trigger.service"
      "systemd-modules-load.service"
      "sysinit.target"
    ];
    unitConfig.DefaultDependencies = false;
    restartIfChanged = false;
    stopIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${asusGpuModePrepare}/bin/asus-gpu-mode-prepare";
    };
  };

  # Applies dgpu_disable (1 for Eco, 0 for Standard/Ultimate) before the display manager
  # and GPU daemons start, and reconciles /var/lib/gpu-mode/mode, Noctalia, and G-Helper.
  systemd.services.asus-dgpu-mode = {
    description = "Apply ASUS dGPU mode (Standard/Ultimate/Eco)";
    wantedBy = ["multi-user.target"];
    after = [
      "local-fs.target"
      "asus-gpu-mode-prepare.service"
      "systemd-udevd.service"
      "systemd-modules-load.service"
    ];
    before = [
      "display-manager.service"
      "greetd.service"
      "nvidia-powerd.service"
      "lactd.service"
      "multi-user.target"
    ];
    restartIfChanged = false;
    stopIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = 60;
      ExecStart = "${asusDgpuModeBoot}/bin/asus-dgpu-mode-boot";
    };
  };

  # Skip NVIDIA/GPU control daemons during Eco boots (no dGPU present).
  systemd.services.nvidia-powerd = {
    after = ["asus-dgpu-mode.service"];
    unitConfig.ConditionPathExists = "!/run/gpu-mode/eco-active";
  };
  systemd.services.lactd = {
    after = ["asus-dgpu-mode.service"];
    unitConfig.ConditionPathExists = "!/run/gpu-mode/eco-active";
  };
}
