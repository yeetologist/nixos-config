{
  pkgs,
  lib,
  host,
  ...
}: let
  commonSh = builtins.readFile ../../scripts/lib/common.sh;
  commonHeader = ''
    BIN_DIR="$(cd "$(dirname "$(readlink -f "''${BASH_SOURCE[0]}")")" && pwd)"
    # shellcheck source=lib/common.sh
    . "$BIN_DIR/lib/common.sh"'';

  mkScript = name: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text =
        builtins.replaceStrings [commonHeader] [commonSh]
        (builtins.readFile ../../scripts/${name}.sh);
    };

  syncNextdns = mkScript "sync-nextdns" (with pkgs; [coreutils curl jq]);
  syncAlldebrid = mkScript "sync-alldebrid" (with pkgs; [coreutils curl jq]);
  uploadMagnet = mkScript "upload-magnet" (with pkgs; [coreutils curl gnused jq]);
  syncAccount = mkScript "sync-account" [pkgs.coreutils syncNextdns syncAlldebrid uploadMagnet];
in {
  home.packages =
    [
      # Freehand itself lives in the user's uv tools environment.
      (mkScript "freehand-phone" (with pkgs; [
        bash
        coreutils
        iproute2
        jq
        systemd
        tailscale
        util-linux
      ]))

      # Personal utilities (secrets & mutable state stay in /data/dl/Programs/bin, never in this repo).
      (mkScript "find-srt" (with pkgs; [coreutils ripgrep]))
      (mkScript "test-dns" (with pkgs; [coreutils dnsutils gawk gnugrep]))
      (mkScript "sort-screenshots" (with pkgs; [coreutils]))
      (mkScript "save-yt-video" (with pkgs; [coreutils findutils util-linux wl-clipboard xdg-utils yt-dlp]))
      (mkScript "copy-rclone-yazi" (with pkgs; [coreutils rclone]))
      (mkScript "clean-alldebrid" (with pkgs; [coreutils curl gawk jq]))
      syncAlldebrid
      uploadMagnet
      (mkScript "upload-torrents" (with pkgs; [coreutils curl]))
      (mkScript "update-alldebrid-apikey" (with pkgs; [
        coreutils
        curl
        findutils
        gawk
        gnugrep
        gnused
        jq
        openssh
        systemd
        util-linux
        wl-clipboard
        xdg-utils
        syncAccount
      ]))
      syncNextdns
      syncAccount
      (mkScript "set-wifi-dns" (with pkgs; [coreutils gawk networkmanager]))
      (mkScript "cache-to-subvolume" (with pkgs; [btrfs-progs coreutils util-linux]))
    ]
    ++ lib.optionals (host == "tuf") [
      (mkScript "roblox-init" (with pkgs; [
        coreutils
        curl
        git
        iproute2
        jq
        rojo
        stylua
        systemd
        util-linux
      ]))
    ];
}
