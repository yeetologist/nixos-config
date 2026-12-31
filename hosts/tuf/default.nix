# Host tuf: ASUS TUF Gaming A15 FA507UI (Ryzen 9 8945H + Radeon 780M, RTX 4070 Laptop, 32 GB).
# Install: docs/install-tuf.md.
{ config, pkgs, inputs, user, ... }:

{
  imports = [ ../disk.nix ./hardware-configuration.nix ./gpu-mode inputs.ghelper.nixosModules.default ];

  # KDE Qt Quick cannot load the global adwaita-dark widget style.
  systemd.user.services.niri-flake-polkit.environment = {
    QT_STYLE_OVERRIDE = "Fusion";
    QT_QUICK_CONTROLS_STYLE = "Fusion";
  };

  home-manager.users.${user}.imports = [ ./home.nix ];

  nix.settings = {
    substituters = [ "https://adithyagenie.cachix.org" ];
    trusted-public-keys = [ "adithyagenie.cachix.org-1:h6BSMboeVfxyrULWuRQqAyweo4AJRATekb88xotfQwc=" ];
  };

  boot.tmp = {
    useTmpfs = false;
    cleanOnBoot = true;
  };

  # --- ASUS laptop ----------------------------------------------------------------
  services.ghelper = {
    enable = true;                              # ASUS laptop control (replaces asusd + rog-control-center)
    user = user;                                # input group access for keyboard remapper
  };
  services.upower.enable = true;
  services.lact.enable = true;
  boot.extraModulePackages = [ config.boot.kernelPackages.ryzen-smu ]; # G-Helper Curve Optimizer undervolting
  boot.kernelModules = [ "ryzen_smu" ];
  hardware.bluetooth.enable = true;             # Realtek Bluetooth (wifi: rtw89, in the kernel)
  # RTL8852BE stalls ("timed out to flush queues" / beacon loss) when waking from PCIe ASPM L1/L1ss on AMD.
  boot.extraModprobeConfig = ''
    options rtw89_pci disable_aspm_l1=y disable_aspm_l1ss=y
  '';

  # Ensure the uinput group always has rw ACL on /dev/uinput (60-steam-input.rules's uaccess
  # ACL otherwise leaves group::---, blocking kanata-mouse.service).
  services.udev.extraRules = ''
    SUBSYSTEM=="misc", KERNEL=="uinput", RUN+="${pkgs.acl}/bin/setfacl -m g:uinput:rw /dev/uinput"
    # Prevent 2.4G wireless dongles (Compx mouse/receiver) from waking the laptop in a backpack
    ACTION=="add|change", SUBSYSTEM=="usb", ATTR{idVendor}=="25a7", TEST=="power/wakeup", ATTR{power/wakeup}="disabled"
  '';

  # 1-hand mouse window navigation via thumb-button tap-hold (grabs only the mouse):
  # - Tap Back / Forward -> normal Browser Back / Forward
  # - Hold Back          -> Mod+Shift (Wheel: focus column left/right, Middle: close window)
  # - Hold Forward       -> Mod (Wheel: workspace up/down, Middle: overview, Left/Right-drag: move/resize)
  services.kanata = {
    enable = true;
    keyboards.mouse = {
      devices = [
        "/dev/input/by-id/usb-Compx_2.4G_Dual_Mode_Mouse-event-mouse"
        "/dev/input/by-id/usb-Compx_2.4G_Wireless_Receiver-event-mouse"
      ];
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
    nvidiaSettings = false;
    modesetting.enable = true;
    powerManagement.enable = true;              # keep VRAM across suspend
    powerManagement.finegrained = true;         # power the dGPU off when idle
    dynamicBoost.enable = true;                 # run nvidia-powerd so the dGPU can unlock full TGP (up to 140W)
    prime = {
      offload.enable = true;
      offload.enableOffloadCmd = true;
      amdgpuBusId = "PCI:102:0:0";              # Radeon 780M, read from Windows Device Manager
      nvidiaBusId = "PCI:1:0:0";                # RTX 4070
    };
  };
  boot.kernelParams = [ "nvidia.NVreg_EnableS0ixPowerManagement=1" ]; # allow RTX 4070 to enter S0ix low-power state during s2idle

  # --- Second NVMe (ADATA) formatted ext4, mounted at /mnt/data ----------------------
  # Mounted under /mnt so file managers (Arke, GVfs) list it as a drive with capacity;
  # /data -> /mnt/data symlink below keeps all existing /data/... paths working.
  # Needs the volume label "data". nofail: boot doesn't wait if it's missing.
  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-label/data";
    fsType = "ext4";
    options = [ "noatime" "nofail" "x-systemd.device-timeout=5s" ];
  };

  # Pre-create user-owned rclone mountpoints under /mnt (see rcloneMounts in hosts/tuf/home.nix)
  # so the systemd.user rclone services can mount outside ~ without root.
  systemd.tmpfiles.rules = [
    "L /data - - - - /mnt/data"
    "d /mnt/gcrypt 0755 ${user} users -"
    "w /sys/devices/system/cpu/cpufreq/boost - - - - 0"
  ];

  # --- System services ----------------------------------------------------------------
  services.tailscale.enable = true;             # `sudo tailscale up` once to log in
  # NextDNS DoH proxy on 127.0.0.1:53, used only after `set-wifi-dns` (away from home; at home the
  # router's stubby handles DNS). DoH on 443, like Windows: DoT's port 853 is often blocked (the home router does).
  services.nextdns = { enable = true; arguments = [ "-profile" "\${NEXTDNS_PROFILE}" "-report-client-info" "-listen" "127.0.0.1:53" ]; };
  # set-wifi-dns can override the shared proxy profile without rebuilding NixOS.
  systemd.services.nextdns = {
    environment.NEXTDNS_PROFILE = "a3fc53";
    serviceConfig = {
      StateDirectory = "nextdns";
      EnvironmentFile = "-/var/lib/nextdns/profile.env";
    };
  };
  programs.localsend.enable = true;             # also opens its firewall port
  programs.nix-ld = {
    enable = true;                              # run prebuilt binaries (Warp agent CLI, Discord Phoenix)
    libraries = with pkgs; [
      alsa-lib
      at-spi2-atk
      at-spi2-core
      cairo
      cups
      dbus
      expat
      glib
      gtk3
      libdrm
      libgbm
      libglvnd
      libpulseaudio
      libsecret
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxkbcommon
      libxrandr
      mesa
      nspr
      nss
      pango
      pipewire
      vulkan-loader
      wayland
    ];
  };
}
