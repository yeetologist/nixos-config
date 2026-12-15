# Host tuf: ASUS TUF Gaming A15 FA507UI (Ryzen 9 8945H + Radeon 780M, RTX 4070 Laptop, 32 GB).
# Install: docs/install-tuf.md.
{ config, pkgs, user, ... }:
let
  owner = [ "uid=${toString config.users.users.${user}.uid}" "gid=${toString config.users.groups.users.gid}" ];
in

{
  imports = [ ../disk.nix ./hardware-configuration.nix ./tuf-control/nix/module.nix ];
  users.users.${user}.extraGroups = [ "tuf-control" ];

  # KDE Qt Quick cannot load the global adwaita-dark widget style.
  systemd.user.services.niri-flake-polkit.environment = {
    QT_STYLE_OVERRIDE = "Fusion";
    QT_QUICK_CONTROLS_STYLE = "Fusion";
  };

  home-manager.users.${user}.imports = [ ./home.nix ];

  # --- ASUS laptop ----------------------------------------------------------------
  services.asusd.enable = true;                 # fan profiles, keyboard backlight, charge limit, rog-control-center GUI
  services.supergfxd.enable = true;             # GPU mode switching (`supergfxctl` + rog-control-center GPU tab)
  services.power-profiles-daemon.enable = true; # asusd drives the platform profile through it
  services.upower.enable = true;                # battery status
  services.lact.enable = true;                 # GPU monitoring and tuning
  environment.systemPackages = [
    pkgs.ryzenadj
    (let
      bench = pkgs.runCommand "tuf-bench-source" {} ''
        mkdir -p $out
        cp ${./benchlog.py} $out/benchlog.py
        cp ${./tuf-bench.py} $out/tuf-bench.py
      '';
    in pkgs.writeShellScriptBin "tuf-bench" ''
      exec ${pkgs.python3}/bin/python3 -E -s -B -u ${bench}/tuf-bench.py ${pkgs.ryzenadj}/bin/ryzenadj "$@"
    '')
  ];
  hardware.bluetooth.enable = true;             # Realtek Bluetooth (wifi: rtw89, in the kernel)

  # Provide RyzenAdj with the AMD SMU interface for monitoring.
  boot.extraModulePackages = [ config.boot.kernelPackages.ryzen-smu ];
  boot.kernelModules = [ "ryzen_smu" ];

  # Disable CPU turbo boost by default (lower temps/fan noise); re-enable on demand with:
  # `echo 1 | sudo tee /sys/devices/system/cpu/cpufreq/boost`
  systemd.tmpfiles.rules = [
    "w /sys/devices/system/cpu/cpufreq/boost - - - - 0"
  ];

  # Ensure the uinput group always has rw ACL on /dev/uinput (60-steam-input.rules's uaccess
  # ACL otherwise leaves group::---, blocking kanata-mouse.service).
  services.udev.extraRules = ''
    SUBSYSTEM=="misc", KERNEL=="uinput", RUN+="${pkgs.acl}/bin/setfacl -m g:uinput:rw /dev/uinput"
  '';

  # 1-hand mouse window navigation via thumb-button tap-hold (grabs only the mouse):
  # - Tap Back / Forward -> normal Browser Back / Forward
  # - Hold Back          -> Mod+Shift (Wheel: focus column left/right, Middle: close window)
  # - Hold Forward       -> Mod (Wheel: workspace up/down, Middle: overview, Left/Right-drag: move/resize)
  services.kanata = {
    enable = true;
    keyboards.mouse = {
      devices = [ "/dev/input/by-id/usb-Compx_2.4G_Dual_Mode_Mouse-event-mouse" ];
      extraDefCfg = "process-unmapped-keys yes";
      config = ''
        (defsrc
          mbck mfwd)

        (deflayermap (base)
          mbck (tap-hold-press 150 200 mbck (multi lmet lsft))
          mfwd (tap-hold-press 150 200 mfwd lmet))
      '';
    };
  };

  # --- Hybrid graphics: Radeon 780M runs the desktop, RTX 4070 on demand (`nvidia-offload <app>`) ---
  services.xserver.videoDrivers = [ "nvidia" ]; # also selects the driver on Wayland
  hardware.nvidia = {
    package = config.boot.kernelPackages.nvidiaPackages.latest; # 615.x avoids 595.112.07 rmapiLockIsOwner boot deadlock
    open = true;                                # open kernel module (RTX 20xx+); set false if the screen misbehaves
    modesetting.enable = true;
    powerManagement.enable = true;              # keep VRAM across suspend
    powerManagement.finegrained = true;         # power the dGPU off when idle
    dynamicBoost.enable = true;                 # CPU<->GPU power shifting (Windows: nvpcf)
    prime = {
      offload.enable = true;
      offload.enableOffloadCmd = true;
      amdgpuBusId = "PCI:102:0:0";              # Radeon 780M, read from Windows Device Manager
      nvidiaBusId = "PCI:1:0:0";                # RTX 4070
    };
  };

  # Prevent supergfxd and nvidia-powerd from racing with udev probing the RTX 4070 (0000:01:00.0),
  # which can trigger an NVRM rmapiLockIsOwner deadlock and hang greetd/noctalia-greeter.
  # (systemd 262 removed systemd-udev-settle.service, so wait via udevadm settle directly.)
  systemd.services.supergfxd.serviceConfig.ExecStartPre = "-${pkgs.systemd}/bin/udevadm settle --timeout=10";
  systemd.services.nvidia-powerd.after = [ "supergfxd.service" ];

  # --- Second NVMe (ADATA, Windows E:) stays NTFS, mounted at /data ------------------
  # Needs the volume label "data" (install-day checklist). nofail: boot doesn't wait if it's missing.
  fileSystems."/data" = {
    device = "/dev/disk/by-label/data";
    fsType = "ntfs3";
    options = owner ++ [ "umask=022" "nofail" "x-systemd.device-timeout=5s" ];
  };

  # --- Gaming -----------------------------------------------------------------------
  programs.steam.enable = true;                 # Proton for Windows games
  programs.gamemode.enable = true;              # `gamemoderun %command%` in Steam launch options
  hardware.graphics.extraPackages = [ pkgs.lsfg-vk ]; # Lossless Scaling frame gen; needs your Steam copy of Lossless Scaling

  # --- System services ----------------------------------------------------------------
  services.tailscale.enable = true;             # `sudo tailscale up` once to log in
  # NextDNS DoH proxy on 127.0.0.1:53, used only after `set-wifi-dns` (away from home; at home the
  # router's stubby handles DNS). DoH on 443, like Windows: DoT's port 853 is often blocked (the home router does).
  services.nextdns = { enable = true; arguments = [ "-profile" "a3fc53" "-report-client-info" "-listen" "127.0.0.1:53" ]; };
  programs.localsend.enable = true;             # also opens its firewall port
  programs.nix-ld.enable = true;                # run prebuilt binaries from curl|bash installers (e.g. Warp agent CLI)
  programs.obs-studio.enable = true;

  # Cloudflare Tunnel for Herdr web terminal (ttyd on 127.0.0.1:7681).
  # Create /etc/cloudflared/token (chmod 600, root:root) containing: TUNNEL_TOKEN=<token>
  systemd.services.cloudflared-herdr = {
    description = "Cloudflare Tunnel for Herdr web terminal";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/etc/cloudflared/token";
    serviceConfig = {
      EnvironmentFile = "/etc/cloudflared/token";
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run";
      Restart = "on-failure";
      RestartSec = "5s";
      DynamicUser = true;
    };
  };
}
