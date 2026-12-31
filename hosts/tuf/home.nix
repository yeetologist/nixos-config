# Host tuf: user apps and tools (Home Manager). Shared config: ../../home.nix.
# Toolchains per project (Go, Deno, Python versions, JDK, Dart, .NET): a dev shell + direnv.
{
  pkgs,
  lib,
  inputs,
  osConfig,
  user,
  ...
}: let
  rojoPlugin = pkgs.runCommand "Rojo-${pkgs.rojo.version}.rbxm" {} ''
    ${pkgs.rojo}/bin/rojo build ${pkgs.rojo.src}/plugin.project.json -o "$out"
  '';
  llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  # Omit bundled claude-code/etc. (use home.packages providers) and enable middle-click autoscroll.
  t3codeDesktop = pkgs.symlinkJoin {
    name = "t3code-desktop-autoscroll";
    paths = [(llmAgents.t3code.override {providerPackages = [];}).desktop];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/t3code-desktop \
        --add-flags "--enable-blink-features=MiddleClickAutoscroll"
    '';
  };
  # Upstream Rust toolchain (PGO + BOLT + jemalloc + built-in rust-lld; benchmarked 1.6x–3.1x faster than nixpkgs rustc).
  rustToolchain = pkgs.rust-bin.stable.latest.default.override {
    extensions = ["rust-src" "rust-analyzer" "clippy" "rustfmt"];
    targets = ["wasm32-wasip2"];
  };

  # rclone mounts, replacing stream-drive.nu / ssh-mount.nu. Needs ~/.config/rclone/rclone.conf and
  # ~/.ssh/config (router, myvps) copied from Windows by hand. Control: systemctl --user start|stop rclone-<name>.
  # The --rc ports match Windows so cache-streamdrive can drive these mounts once it's ported.
  vfsFlags = [
    "--vfs-cache-mode full"
    "--vfs-read-chunk-size 64M"
    "--vfs-read-chunk-size-limit 256M"
    "--buffer-size 0"
    "--cache-dir /data/dl/rclone_cache_linux"
    "--use-mmap"
    "--vfs-read-ahead 64M"
    "--vfs-cache-max-size 500G"
    "--vfs-cache-max-age 99999h"
    "--vfs-fast-fingerprint"
    "--timeout 30s"
    "--contimeout 15s"
    "--low-level-retries 10"
    "--retries 5"
    "--no-modtime"
    "--no-checksum"
  ];
  # alldebridFlags = [
  #   "--dir-cache-time 30s" "--attr-timeout 30s" "--vfs-read-chunk-streams 1" "--multi-thread-streams 0" "--read-only"
  # ];
  rcloneMounts = {
    # alldebrid_1 = { remote = "alldebrid_1:"; flags = vfsFlags ++ alldebridFlags ++ [ "--rc --rc-addr 127.0.0.1:5572 --rc-no-auth" ]; };
    # alldebrid_2 = { remote = "alldebrid_2:"; flags = vfsFlags ++ alldebridFlags ++ [ "--rc --rc-addr 127.0.0.1:5573 --rc-no-auth" ]; };
    gcrypt = {
      remote = "gcrypt:";
      flags =
        vfsFlags
        ++ [
          "--dir-cache-time 99999h"
          "--attr-timeout 99999h"
          "--poll-interval 120s"
          "--drive-chunk-size 128M"
          "--vfs-read-chunk-streams 4"
          "--rc --rc-addr 127.0.0.1:5574 --rc-no-auth"
        ];
    };
  };
in {
  home.packages = with pkgs; [
    # Browsers (brave-origin is in the shared home.nix)
    firefox
    google-chrome

    # AI agents & companion tools (centralized on numtide/llm-agents.nix)
    llmAgents.antigravity-cli
    llmAgents.codex
    llmAgents.pi
    t3codeDesktop
    cloudflared # T3 Code relay client (T3 Connect)
    graphify

    # Dev apps
    inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.default
    jetbrains-toolbox
    android-studio
    android-tools
    github-desktop

    # Chat, office, media, reading
    ayugram-desktop
    calibre
    suwayomi-server # zotero: nixpkgs builds it on EOL Firefox ESR 140 (insecure)
    # OnlyOffice runs in an FHS sandbox and ignores NixOS fontconfig; pass system fonts into its /usr/share/fonts.
    (onlyoffice-desktopeditors.override {extraFontPackages = osConfig.fonts.packages;})

    # Downloads, gaming, system UI
    qbittorrent
    vinegar
    inputs.quadra.packages.${pkgs.stdenv.hostPlatform.system}.default

    # CLI tools (ripgrep, file, btop, fastfetch are already shared)
    eza
    bat
    fd
    jq
    yq-go
    sd
    dust
    dua
    procs
    hyperfine
    tokei
    difftastic
    duckdb
    xh
    ffmpeg
    imagemagick
    poppler-utils
    rclone
    _7zz
    rsync # fzf, gh, zsh: shared modules
    dnsutils # dig, for test-dns

    # Global dev tools (nodejs is already shared in root home.nix)
    python3
    uv
    ruff
    ty
    bun
    biome
    typescript
    firebase-tools
    supabase-cli
    rojo
    luau
    stylua
    selene
    alejandra
    shellcheck
    inputs.blender-cuda.packages.${pkgs.stdenv.hostPlatform.system}.blender-with-cuda-unstable
    inputs.sculta.packages.${pkgs.stdenv.hostPlatform.system}.default
    playwright-test
    playwright-driver.browsers # Playwright CLI + NixOS-patched browsers

    # Rust dev starter pack (replaces rustup so `up` gives a ready toolchain with zero manual setup;
    # per-project targets like wasm32 or nightly belong in a flake devShell + direnv)
    rustToolchain
    gcc
    pkg-config # C linker + native crate discovery
    cargo-nextest
    cargo-watch
    cargo-edit
    cargo-binstall # fast test runner, watch mode, `cargo upgrade`, prebuilt binaries
    # Upstream flake filters src to {src,skills,Cargo.*}, omitting docs/ & CONTRIBUTING.md used by include_str! in src/explain.rs.
    (inputs.rust-anything.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs {
      src = inputs.rust-anything;
    })
  ];

  # Quadra's macOS guest needs a regular file inside the Rosemary prefix.
  home.activation.quadraRojo = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run ${pkgs.coreutils}/bin/install -Dm644 ${rojoPlugin} \
      "$HOME/.local/share/quadra/prefix/root/Users/${user}/Documents/Roblox/Plugins/RojoManagedPlugin.rbxm"
  '';

  home.sessionPath = ["$HOME/.local/share/cargo/bin"];

  home.sessionVariables = {
    RUST_SRC_PATH = "${rustToolchain}/lib/rustlib/src/rust/library";
    CARGO_TARGET_DIR = "$HOME/.cache/cargo-target";
    PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
    PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
    MPV_BROWSER_PATH = "${pkgs.google-chrome}/bin/google-chrome-stable";
  };

  # Inline module: low-battery-alert below also sets systemd.user.services.
  imports = [
    {
      systemd.user.services =
        lib.mapAttrs' (name: m:
          lib.nameValuePair "rclone-${name}" {
            Unit.Description = "rclone mount ${m.remote} at /mnt/${name}";
            Service = {
              Type = "notify";
              Environment = "PATH=/run/wrappers/bin:${lib.makeBinPath [pkgs.openssh pkgs.coreutils]}"; # fusermount3, ssh
              # Mountpoint /mnt/${name} is pre-created as user-owned via systemd.tmpfiles.rules in hosts/tuf/default.nix.
              ExecStart = "${pkgs.rclone}/bin/rclone mount ${m.remote} /mnt/${name} ${lib.concatStringsSep " " m.flags}";
              ExecStop = "/run/wrappers/bin/fusermount3 -u /mnt/${name}";
              Restart = "on-failure";
              RestartSec = 10;
            };
            Install.WantedBy = ["default.target"];
          })
        rcloneMounts
        // {
          # Suwayomi as an always-on service (replaces start-suwayomi-server.nu). Disabled for now; the package
          # stays in home.packages above. Web UI: http://127.0.0.1:4567
          # suwayomi = {
          #   Unit.Description = "Suwayomi manga server";
          #   Service = {
          #     ExecStart = lib.getExe pkgs.suwayomi-server;
          #     Restart = "on-failure";
          #   };
          #   Install.WantedBy = [ "default.target" ];
          # };
        };
    }
  ];

  programs.obs-studio.enable = true;
  programs.zoxide.enable = true; # `z <dir>`, hooks into zsh
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  }; # per-project dev shells on `cd`

  # Laptop-only desktop services: idle suspend and low-battery alerts.
  programs.noctalia.settings.idle.behavior.suspend = {
    enabled = true;
    timeout = 1800; # 30 min: lock and suspend laptop
    action = "lock_and_suspend";
  };

  programs.niri.settings.binds."XF86Launch3" = {
    hotkey-overlay.title = "G-Helper";
    action.spawn = "ghelper";
    repeat = false;
  };

  programs.niri.settings.window-rules = [
    {
      matches = [{app-id = "^ghelper$";}];
      open-maximized = false;
      open-floating = true;
      default-column-width = {fixed = 480;};
      default-window-height = {fixed = 800;};
      default-floating-position = {
        x = 12;
        y = 12;
        relative-to = "bottom-right";
      };
    }
  ];

  # systemd.user.services.low-battery-alert = {
  #   Unit.Description = "Send critical notification on low battery";
  #   Service = {
  #     Type = "oneshot";
  #     ExecStart = "${pkgs.writeShellApplication {
  #       name = "low-battery-alert";
  #       runtimeInputs = with pkgs; [ libnotify coreutils ];
  #       text = ''
  #         state="/tmp/low-battery-notified"
  #         for bat in /sys/class/power_supply/BAT*; do
  #           [[ -r "$bat/capacity" && -r "$bat/status" ]] || continue
  #           cap=$(cat "$bat/capacity")
  #           status=$(cat "$bat/status")
  #           if [[ "$status" != "Discharging" ]]; then
  #             rm -f "$state"
  #             exit 0
  #           fi
  #           prev=$(cat "$state" 2>/dev/null || echo 100)
  #           if (( cap <= 7 && prev > 7 )); then
  #             notify-send -u critical "Battery critical ($cap%)" "Plug in charger now."
  #             echo 7 > "$state"
  #           elif (( cap <= 15 && prev > 15 )); then
  #             notify-send -u critical "Battery low ($cap%)" "Plug in charger soon."
  #             echo 15 > "$state"
  #           fi
  #         done
  #       '';
  #     }}/bin/low-battery-alert";
  #   };
  # };
  #
  # systemd.user.timers.low-battery-alert = {
  #   Unit.Description = "Check laptop battery level every 2 minutes";
  #   Timer = {
  #     OnBootSec = "1m";
  #     OnUnitActiveSec = "2m";
  #   };
  #   Install.WantedBy = [ "timers.target" ];
  # };

  programs.zed-editor.package = pkgs.zed-editor; # settings come from modules/home/zed.nix

  # Ported from Windows %APPDATA%\yt-dlp\config (E:\ -> /data/). The cookies file is a login: it
  # stays on /data, not in this repo. Plugins (streamcash): copy to ~/.config/yt-dlp/plugins/.
  programs.yt-dlp = {
    enable = true;
    settings = {
      add-metadata = true;
      sponsorblock-mark = "all";
      yes-playlist = true;
      concurrent-fragments = 8;
      embed-subs = true;
      sub-langs = "en";
      write-auto-subs = true;
      merge-output-format = "mkv";
      cookies = "/data/dl/Video/Jd/yt/cookie";
      format = "bestvideo[height<=?1080]+bestaudio/best"; # prefer VP9/AV1 up to 1080p
      format-sort = "res,vcodec:av01,vcodec:vp9";
      output = "/data/dl/Video/Jd/yt/%(title)s[%(id)s].%(ext)s";
    };
  };

  # Game save backups (daily), ported from Windows; Steam roots moved to Linux paths.
  # services.ludusavi = {
  #   enable = true;
  #   settings = {
  #     manifest.url = "https://raw.githubusercontent.com/mtkennerly/ludusavi-manifest/master/data/manifest.yaml";
  #     roots = [
  #       { store = "steam"; path = "~/.local/share/Steam"; }
  #       { store = "steam"; path = "/data/SteamLibrary"; }
  #     ];
  #     backup.path = "/data/ludusavi-backup";
  #     restore.path = "/data/ludusavi-backup";
  #   };
  # };
}
