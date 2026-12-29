# NixOS system configuration for nixos-btw.
# Options reference: https://search.nixos.org/options
# Manual:           https://nixos.org/manual/nixos/stable/

# `user` and `timezone` are injected via specialArgs in flake.nix.
{ lib, pkgs, config, inputs, user, timezone, ... }:

{
  # ---------------------------------------------------------------------------
  # Nixpkgs
  # ---------------------------------------------------------------------------
  nixpkgs.config.allowUnfree = true;

  # ---------------------------------------------------------------------------
  # Boot
  # ---------------------------------------------------------------------------
  boot = {
    loader = {
      systemd-boot = {
        enable             = true;
        consoleMode        = "0"; # use the firmware's native resolution
        configurationLimit = 10;
      };
      efi.canTouchEfiVariables = true;
    };
    tmp.useTmpfs           = true; # /tmp lives in RAM — cleared on every boot
    kernelPackages = pkgs.linuxPackages_latest;
  };

  services.fstrim.enable = true;

  # ---------------------------------------------------------------------------
  # Networking
  # ---------------------------------------------------------------------------
  networking = {
    hostName           = ""; # per machine: /etc/hostname (install.sh writes it; edit it as root to rename; hostnamectl cannot here)
    enableIPv6         = true;
    networkmanager.enable = true; # manage connections with nmcli / nmtui

    firewall = {
      enable          = true;
      allowedTCPPorts = [ 22 ];
    };
  };

  # ---------------------------------------------------------------------------
  # Localisation
  # ---------------------------------------------------------------------------
  time.timeZone      = timezone;
  i18n.defaultLocale = "en_US.UTF-8";
  console.useXkbConfig = true; # keep TTY keymap in sync with Xkb layout

  # ---------------------------------------------------------------------------
  # Users
  # ---------------------------------------------------------------------------
  # Disable imperative passwd changes — manage passwords declaratively.
  users.mutableUsers = false;

  users.users.${user} = {
    isNormalUser       = true;
    uid                = 1000; # pinned: mounts in hosts/ take ownership from it
    hashedPasswordFile = "/etc/passwords/${user}";
    extraGroups  = [
      "wheel"          # sudo access
      "networkmanager" # nmcli without sudo
      "audio"          # direct audio device access
      "video"          # camera, GPU, backlight
    ];
    shell              = pkgs.zsh; # modules/home/zsh.nix (also listed in environment.shells below)
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGlSLNdvjdJ8JR54lwCXeEkBnfdEXh+wuzZV45dQLlLP"
    ];
  };

  # Root login is disabled; VM-only passwordless emergency shell lives in hosts/vmware-vm/default.nix.
  users.users.root.hashedPassword = "!";


  # ---------------------------------------------------------------------------
  # Environment
  # ---------------------------------------------------------------------------
  environment.variables = {
    EDITOR               = "nvim";
    VISUAL               = "nvim";
    TERMINAL             = "ghostty";
    NIXPKGS_ALLOW_UNFREE = "1";
  };

  # Use $HOME (not ${HOME}) so pam_env can rewrite it to @{HOME} for early PAM.
  environment.sessionVariables = {
    SSL_CERT_FILE               = "/etc/ssl/certs/ca-bundle.crt"; # needed by uv standalone Python / non-Nix binaries
    XDG_CACHE_HOME              = "$HOME/.cache";
    XDG_CONFIG_HOME             = "$HOME/.config";
    XDG_BIN_HOME                = "$HOME/.local/bin";
    XDG_DATA_HOME               = "$HOME/.local/share";
    XDG_STATE_HOME              = "$HOME/.local/state";
    LESSHISTFILE                = "-";
    LESS                        = "-R";
    FZF_DEFAULT_OPTS            = "--layout=reverse --height 40%";
    CARGO_HOME                  = "$HOME/.local/share/cargo";
    GOPATH                      = "$HOME/.local/share/go";
    NODE_REPL_HISTORY           = "$HOME/.local/share/node_repl_history";
    CODEX_HOME                  = "$HOME/.config/codex";
    FREEHAND_HOME               = "$HOME/.config/freehand";
    PI_CODING_AGENT_DIR         = "$HOME/.config/pi";
    _JAVA_AWT_WM_NONREPARENTING = "1";
  };

  environment.localBinInPath  = true;
  environment.shells          = [ pkgs.zsh ]; # login shell must be in /etc/shells
  environment.defaultPackages = []; # opt-out of the default NixOS package set

  # System-level packages only — prefer home.packages for user tools.
  environment.systemPackages = with pkgs; [
    # Rust drop-in replacement for GNU coreutils in PATH (native nixpkgs, no flake needed)
    (lib.hiPrio uutils-coreutils-noprefix)

    # Network
    wget

    # Wayland compositor plumbing (spawned by niri)
    xwayland-satellite

    # Hardware inspection
    lm_sensors usbutils pciutils
  ];

  # ---------------------------------------------------------------------------
  # Fonts
  # ---------------------------------------------------------------------------
  fonts = {
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      noto-fonts
      noto-fonts-color-emoji
      noto-fonts-cjk-sans
      corefonts
      vista-fonts
    ];
    fontconfig.defaultFonts = {
      serif     = [ "Noto Serif" "Noto Color Emoji" ];
      sansSerif = [ "Noto Sans" "Noto Color Emoji" ];
      monospace = [ "JetBrainsMono Nerd Font" "Noto Color Emoji" ];
      emoji     = [ "Noto Color Emoji" ];
    };
  };

  # ---------------------------------------------------------------------------
  # Audio — Pipewire (PulseAudio + ALSA + JACK compatibility)
  # ---------------------------------------------------------------------------
  security.rtkit.enable = true;
  services.pipewire = {
    enable       = true;
    alsa.enable  = true;
    pulse.enable = true;
    wireplumber.extraConfig = {
      "10-bluez" = {
        "monitor.bluez.properties" = {
          "bluez5.enable-sbc-xq" = true;
          "bluez5.enable-msbc"   = true;
          "bluez5.enable-hw-volume" = true;
        };
      };
      "11-bluetooth-policy" = {
        "wireplumber.settings" = {
          "bluetooth.autoswitch-to-headset-profile" = false; # keep A2DP stereo when apps open mic
        };
      };
    };
  };

  # ---------------------------------------------------------------------------
  # Wayland / XDG portals
  # niri-flake enables xdg.portal, adds xdg-desktop-portal-gnome (screencast),
  # and ships niri-portals.conf via configPackages; add the GTK portal here
  # and route FileChooser to GTK (gnome delegates it to Nautilus; Arke has no FileChooser portal).
  # ---------------------------------------------------------------------------
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  xdg.portal.config.niri = {
    default = [ "gnome" "gtk" ];
    "org.freedesktop.impl.portal.Access" = [ "gtk" ];
    "org.freedesktop.impl.portal.Notification" = [ "gtk" ];
    "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
    "org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];
  };

  # ---------------------------------------------------------------------------
  # Desktop — Niri (Wayland compositor)
  # ---------------------------------------------------------------------------
  # niri-flake's own builds need libdisplay-info_0_2, which nixpkgs-unstable removed;
  # use nixpkgs' niri (cached on cache.nixos.org) with the niri-flake module.
  programs.niri.enable  = true;
  programs.niri.package = pkgs.niri;
  programs.dconf.enable = true; # allows GTK apps to persist their settings

  # Login screen: Noctalia Greeter on greetd (also enables AccountsService + Polkit).
  services.displayManager.noctalia-greeter = {
    enable   = true;
    settings = { session.default = "niri"; user.default = user; };
    passwordlessSyncUsers = [ user ]; # shell's "Sync greeter" applies wallpaper/palette without a prompt
  };

  # GUI file manager (Mod+Shift+E): Arke (Linux preview) + fanotify background search index service
  programs.arke = {
    enable = true;
    searchService.enable = true;
  };

  # ---------------------------------------------------------------------------
  # Security
  # ---------------------------------------------------------------------------
  security = {
    polkit.enable = true; # required for privilege escalation in Niri/Wayland
    pam.services.login.enableGnomeKeyring = true; # auto-unlock secrets on login
  };

  # ---------------------------------------------------------------------------
  # Services
  # ---------------------------------------------------------------------------
  services = {
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication       = false; # keys only
        KbdInteractiveAuthentication = false;
        PermitRootLogin              = "no";
      };
    };

    gnome.gnome-keyring.enable = true; # secret storage for GUI apps
    udisks2.enable             = true; # removable drive / USB auto-mounting (udiskie)
    gvfs.enable                = true; # trash, MTP, network shares in Arke

    # btrfs health checks — scrubs read every block and verifies checksums.
    btrfs.autoScrub = {
      enable      = true;
      interval    = "monthly";
      fileSystems = [ "/" ];
    };

    # Automatic btrfs snapshots of /home with timeline-based cleanup.
    snapper.configs.home = {
      SUBVOLUME              = "/home";
      ALLOW_USERS            = [ user ];
      TIMELINE_CREATE        = true;
      TIMELINE_CLEANUP       = true;
      TIMELINE_LIMIT_HOURLY  = "6";
      TIMELINE_LIMIT_DAILY   = "7";
      TIMELINE_LIMIT_WEEKLY  = "2";
      TIMELINE_LIMIT_MONTHLY = "0";
      TIMELINE_LIMIT_YEARLY  = "0";
    };
  };

  # ---------------------------------------------------------------------------
  # Programs
  # ---------------------------------------------------------------------------
  programs = {
    zsh.enable = true;
    ssh.enableAskPassword = false; # don't pop up a GUI password dialog for SSH
    java = {
      enable  = true;
      package = pkgs.jdk21;
    };

    # nix-locate: search which package provides a given file path.
    # comma (,): run any nixpkgs binary ad-hoc, e.g.  , cowsay hello
    nix-index.enable = true;
    nix-index-database.comma.enable = true;
    command-not-found.enable = false; # replaced by nix-index's hook
  };

  # ---------------------------------------------------------------------------
  # Hardware
  # ---------------------------------------------------------------------------
  hardware.enableRedistributableFirmware = true; # Wi-Fi cards, GPU microcode, etc.

  # ---------------------------------------------------------------------------
  # Memory — compressed swap in RAM (zram, used first); disk swap stays for overflow & hibernate
  # ---------------------------------------------------------------------------
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };
  boot.kernel.sysctl = {               # CachyOS / ArchWiki values for swap-on-zram
    "vm.swappiness" = 180;             # RAM swap is cheap: prefer it over dropping file cache
    "vm.page-cluster" = 0;             # no swap read-ahead; pointless for zram
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
  };
  boot.kernelParams = [ "zswap.enabled=0" ]; # zswap in front of zram would compress twice

  # ---------------------------------------------------------------------------
  # Nix daemon
  # ---------------------------------------------------------------------------
  nix = {
    # Pin legacy `nix-shell` / <nixpkgs> to the exact flake revision.
    registry.nixpkgs.flake = inputs.nixpkgs;
    nixPath = [ "nixpkgs=${inputs.nixpkgs.outPath}" ];

    # Weekly garbage collection — removes store paths older than 14 days.
    gc = {
      automatic = true;
      dates     = "weekly";
      options   = "--delete-older-than 14d";
    };

    optimise.automatic = true; # hard-link identical files in the store

    settings = {
      experimental-features    = [ "nix-command" "flakes" ];
      use-xdg-base-directories = true;
      auto-optimise-store      = true;  # dedupe each new path on write (replaceDependencies copies)
      max-jobs              = "auto"; # parallel builds = number of CPUs
      cores                 = 0;      # each job uses all available cores

      trusted-users = [ "root" "bam" ];

      # Binary caches — pre-built closures for community packages.
      substituters = [
        "https://nix-community.cachix.org"
        "https://noctalia.cachix.org"
        "https://cache.numtide.com"
        "https://misterdm-nix.cachix.org"
      ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        "misterdm-nix.cachix.org-1:Zo3/6B+Q7El7I98iLMFC0g9iuEranzR9OznuH/9RwB4="
      ];
    };
  };

  # ---------------------------------------------------------------------------
  # State version
  # Set once at install time. Do NOT change — see `man configuration.nix`.
  # ---------------------------------------------------------------------------
  system.stateVersion = "26.05";
}
