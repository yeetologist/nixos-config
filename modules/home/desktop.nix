# modules/home/desktop.nix
# Everyday Windows-style desktop apps, file associations, tray, and dark theme.
{ lib, pkgs, ... }:
let
  zedMimeTypes = [
    # Plain text, docs, logs, data/config
    "text/plain"
    "application/x-zerosize"
    "text/markdown"
    "text/csv"
    "text/x-log"
    "application/json"
    "application/yaml"
    "application/x-yaml"
    "text/yaml"
    "application/toml"
    "application/xml"
    "text/xml"

    # Web
    "text/html"
    "text/css"
    "text/x-scss"
    "text/javascript"
    "application/javascript"
    "text/x-typescript"
    "text/vnd.trolltech.linguist" # .ts (text) in shared-mime-info
    "application/x-tiled-tsx"     # .tsx in shared-mime-info

    # Systems & backend languages
    "text/x-nix"
    "text/x-python"
    "text/rust"
    "text/x-go"
    "text/x-csrc"
    "text/x-chdr"
    "text/x-c++src"
    "text/x-c++hdr"
    "text/x-java"
    "text/x-kotlin"
    "text/x-csharp"
    "application/x-php"
    "application/x-ruby"
    "text/x-lua"
    "application/vnd.dart"

    # Shell, SQL, DevOps
    "text/x-shellscript"
    "application/x-shellscript"
    "application/x-fishscript"
    "application/sql"
    "text/x-dockerfile"
    "text/x-makefile"
    "text/x-cmake"
    "text/x-patch"
  ];
in
{
  home.packages = with pkgs; [
    loupe    # Wayland image viewer (PNG/JPG/WebP/GIF/SVG/AVIF)
  ];

  # ---------------------------------------------------------------------------
  # Default applications (XDG MIME associations)
  # ---------------------------------------------------------------------------
  xdg.mimeApps = {
    enable = true;
    defaultApplications = (lib.genAttrs zedMimeTypes (_: "dev.zed.Zed.desktop")) // {
      "image/png"              = "org.gnome.Loupe.desktop";
      "image/jpeg"             = "org.gnome.Loupe.desktop";
      "image/gif"              = "org.gnome.Loupe.desktop";
      "image/webp"             = "org.gnome.Loupe.desktop";
      "image/bmp"              = "org.gnome.Loupe.desktop";
      "image/tiff"             = "org.gnome.Loupe.desktop";
      "image/avif"             = "org.gnome.Loupe.desktop";
      "image/svg+xml"          = "org.gnome.Loupe.desktop";
      "application/pdf"        = "org.pwmt.zathura.desktop";
      "x-scheme-handler/mpv-handler" = "mpv-handler.desktop";
      "video/mp4"              = "mpv.desktop";
      "video/x-matroska"       = "mpv.desktop";
      "video/webm"             = "mpv.desktop";
      "video/quicktime"        = "mpv.desktop";
      "video/x-msvideo"        = "mpv.desktop";
      "audio/mpeg"             = "mpv.desktop";
      "audio/flac"             = "mpv.desktop";
      "audio/ogg"              = "mpv.desktop";
      "audio/wav"              = "mpv.desktop";
      "audio/mp4"              = "mpv.desktop";
      "inode/directory"        = "io.github.koimsurai.Arke.desktop";
      "x-scheme-handler/http"  = "brave-origin.desktop";
      "x-scheme-handler/https" = "brave-origin.desktop";
    };
  };

  # Override Loupe's desktop entry without DBusActivatable=true so GLib
  # launches `loupe %U` directly instead of failing D-Bus activation.
  xdg.desktopEntries."org.gnome.Loupe" = {
    name = "Image Viewer";
    genericName = "Image Viewer";
    exec = "loupe %U";
    icon = "org.gnome.Loupe";
    terminal = false;
    type = "Application";
    categories = [ "GNOME" "GTK" "Graphics" "Viewer" ];
    mimeType = [
      "image/png"
      "image/jpeg"
      "image/gif"
      "image/webp"
      "image/bmp"
      "image/tiff"
      "image/avif"
      "image/svg+xml"
    ];
  };

  # ---------------------------------------------------------------------------
  # Tray applets: USB auto-mount (udiskie)
  # Wi-Fi and Bluetooth are handled by Noctalia (modules/home/noctalia.nix).
  # ---------------------------------------------------------------------------
  services.udiskie = {
    enable = true;
    tray = "auto"; # only appears in tray when a removable drive is mounted
  };

  # ---------------------------------------------------------------------------
  # Global dark theme (GTK + dconf + Qt; prefer-dark is already set in home.nix)
  # ---------------------------------------------------------------------------
  gtk = {
    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };
    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };
  };

  dconf.settings."org/gnome/desktop/interface" = {
    gtk-theme = "Adwaita-dark";
    icon-theme = "Papirus-Dark";
  };

  qt = {
    enable = true;
    platformTheme.name = "adwaita";
    style.name = "adwaita-dark";
  };
}
