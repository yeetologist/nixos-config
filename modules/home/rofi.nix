# Rofi is only the dmenu picker for display-menu and record-menu; Noctalia is the launcher.
{ pkgs, ... }:

{
  programs.rofi = {
    enable   = true;
    # package  = pkgs.rofi-wayland; # Wayland-native fork
    theme    = "gruvbox-dark"; # run `rofi-theme-selector` to preview others

    settings = {
      terminal            = "ghostty";
      font                = "JetBrainsMono Nerd Font 12";
      show-icons          = true;
      icon-theme          = "Papirus-Dark";
    };
  };
}
