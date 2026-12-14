# Home Manager configuration for the primary user.
# `user` is injected via extraSpecialArgs in flake.nix.
{ pkgs, config, inputs, user, host, ... }:

{
  imports = [
    ./modules/home/bash.nix
    ./modules/home/desktop.nix
    ./modules/home/display-menu.nix
    ./modules/home/git.nix
    ./modules/home/hotkey-overlay.nix
    ./modules/home/niri.nix
    ./modules/home/noctalia.nix
    ./modules/home/nvim.nix
    ./modules/home/record-menu.nix
    ./modules/home/mpv.nix
    ./modules/home/yazi.nix
    ./modules/home/zathura.nix
    ./modules/home/starship.nix
    ./modules/home/zsh.nix
    ./modules/home/gh.nix
    ./modules/home/zed.nix
  ];

  # ---------------------------------------------------------------------------
  # Identity
  # ---------------------------------------------------------------------------
  home.username    = user;
  home.homeDirectory = "/home/${user}";
  home.stateVersion = "26.05"; # do NOT change after first activation

  programs.home-manager.enable = true; # let HM manage itself

  programs.ghostty = {
    enable = true;
    settings.confirm-close-surface = false; # close immediately on Mod+Q without confirmation dialog
  };

  dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";
  gtk = {
    enable = true;
    gtk2.configLocation = "${config.xdg.configHome}/gtk-2.0/gtkrc";
    gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
    gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
  };

  # ---------------------------------------------------------------------------
  # User packages
  # System-level tools live in configuration.nix; user-facing apps go here.
  # ---------------------------------------------------------------------------
  home.packages = with pkgs; [
    # Browser & desktop
    (brave-origin.override {
      commandLineArgs = [ "--enable-blink-features=MiddleClickAutoscroll" ];
    })
    xwayland-satellite # XWayland for apps that don't support Wayland yet

    # Clipboard & desktop controls
    wl-clipboard       # wl-copy / wl-paste for Wayland
    playerctl          # MPRIS media control
    pavucontrol        # PipeWire/PulseAudio volume mixer (per-app volume & device switching)

    # Development
    nodejs
    inputs.herdr-nix.packages.${pkgs.stdenv.hostPlatform.system}.default

    # Shell utilities
    tldr

    # Media
    yt-dlp

    # Text processing
    ripgrep file
  ];
}
