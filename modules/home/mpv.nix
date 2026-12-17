{ config, pkgs, ... }:

{
  programs.mpv = {
    enable = true;

    # -------------------------------------------------------------------------
    # mpv.conf (synced from Windows AppData/Roaming/mpv, adapted for Linux)
    # -------------------------------------------------------------------------
    config = {
      # RENDERING
      profile        = "high-quality";
      vo             = "gpu-next";

      # Linux / Wayland — Vulkan backend + VA-API hardware decoding
      gpu-api        = "vulkan";
      hwdec          = "vaapi";

      # Scalers
      scale          = "ewa_lanczossharp";   # luma upscaler
      cscale         = "ewa_lanczossharp";   # chroma up/downscaler
      dscale         = "mitchell";           # luma downscaler

      # Color management
      icc-profile-auto        = "yes";
      target-colorspace-hint  = "yes";
      dither-depth            = "auto";

      # HDR → SDR / wide-gamut tone mapping
      tone-mapping        = "bt.2446a";
      hdr-compute-peak    = "auto";
      gamut-mapping-mode  = "auto";

      # Smoother playback on high-refresh-rate displays
      video-sync    = "display-resample";
      interpolation = "yes";
      tscale        = "oversample";

      # Debanding
      deband            = "yes";
      deband-iterations = 2;    # more passes = smoother gradients (default: 1)
      deband-threshold  = 35;   # grain strength threshold (default: 48)
      deband-range      = 16;   # initial range for grain sampling (default: 16)
      deband-grain      = 4;    # extra noise to mask banding (default: 32; lower = cleaner)

      # WINDOW
      keep-open          = "yes";          # pause on the last frame
      keepaspect         = "yes";          # maintain aspect ratio on window resize
      keepaspect-window  = "yes";          # maintain aspect ratio when windowed
      # geometry           = "99%x99%+0-0";  # 99% of display, anchored bottom-left

      # TERMINAL
      cursor-autohide         = 200;    # hide cursor after 200 ms
      cursor-autohide-fs-only = "yes";  # only autohide in fullscreen
      msg-color               = "yes";  # colorize log messages
      msg-module              = "yes";  # prepend module name to log messages
      term-osd-bar            = "yes";  # show progress bar in terminal

      # OSD
      border            = "no";
      osc               = "no";                # disable built-in OSC (using custom scripts/osc.lua)
      osd-font          = "JetBrainsMono Nerd Font Mono";
      osd-font-size     = 32;
      osd-color         = "#FFFFFFFF";         # ARGB
      osd-border-color  = "#DD322640";         # ARGB
      osd-border-size   = 2;
      osd-bar           = "no";                # disabled in favor of top-bar.lua (adds cache indicators)
      osd-bar-align-y   = -1;                  # -1 = top, 0 = center, 1 = bottom
      osd-bar-h         = 2;                   # bar height as % of screen height
      osd-bar-w         = 99;                  # bar width as % of screen width
      osd-duration      = 2000;                # hide OSD after 2 s
      osd-status-msg    = "";                  # handled directly by scripts/top-bar.lua

      # PLAYBACK
      force-seekable          = "no";              # yes breaks multi-track YouTube / DASH streams with 403
      save-position-on-quit   = "yes";             # resume from last position on reopen
      prefetch-playlist       = "yes";             # prefetch next playlist entry
      hls-bitrate             = "max";             # use highest quality for HLS streams
      cache                   = "no";              # disable cache for local playback (overridden per-profile below)
      hr-seek                 = "no";              # keyframe seeking by default
      hr-seek-framedrop       = "yes";             # allow frame drop during seek for responsiveness
      watch-later-dir         = "~~/watch_later";  # explicit watch-later save directory
      watch-later-options-clr = "yes";             # don't persist per-file volume/filters etc.

      # AUDIO
      ao              = "pipewire";           # Linux audio output (PipeWire)
      alang           = "en,eng,enUS,en-US";  # preferred audio languages
      audio-file-auto = "fuzzy";              # keep audio synced cleanly when scrubbing WebDAV streams

      # SUBTITLES
      slang                 = "en,eng,enUS,en-US";
      sub-auto              = "fuzzy";   # load external subs even if filename doesn't match exactly
      embeddedfonts         = "yes";     # use embedded fonts for SSA/ASS subtitles
      sub-fix-timing        = "no";      # don't auto-fix subtitle gaps

      sub-font              = "JetBrainsMono Nerd Font Mono";
      sub-font-size         = 32;
      sub-color             = "#eaea27";    # yellow
      sub-shadow-color      = "#80000000";  # semi-transparent black drop shadow
      sub-shadow-offset     = 2;
      sub-scale-with-window = "yes";

      # External subtitle search paths
      "sub-file-paths-append" = [
        "Subs/\${filename/no-ext}"
        "Subs/\${filename}"
        "subs/\${filename/no-ext}"
        "subs/\${filename}"
        "ASS" "Ass" "ass"
        "SRT" "Srt" "srt"
        "Sub" "Subs" "subs"
        "Subtitles" "subtitles"
        "ttml"
      ];

      # YT-DLP / STREAMING
      ytdl-format      = "bestvideo[height<=?1440]+bestaudio/best[height<=?1440]/best";
      ytdl-raw-options = "yes-playlist=,ignore-config=";

      # SCREENSHOTS
      screenshot-format          = "png";
      screenshot-high-bit-depth  = "yes";
      screenshot-png-compression = 1;
      screenshot-jpeg-quality    = 95;
      screenshot-dir             = "~/Pictures";
      screenshot-template        = "%f-%wH.%wM.%wS.%wT-#%#00n";
    };

    # -------------------------------------------------------------------------
    # Profiles (mpv.conf [section] blocks)
    # -------------------------------------------------------------------------
    profiles = {
      # Only play the first result when ScriptCat sends a YouTube search.
      "scriptcat-search" = {
        ytdl-raw-options = "playlist-end=1,ignore-config=";
      };

      # Audio-only formats — disable video/GPU renderer and screensaver suppression
      "audio-only" = {
        stop-screensaver = "no";
        vid              = "no";
        vo               = "null";
        force-window     = "no";
      };
      "extension.m4b"  = { profile = "audio-only"; };
      "extension.mp3"  = { profile = "audio-only"; };
      "extension.m4a"  = { profile = "audio-only"; };
      "extension.opus" = { profile = "audio-only"; };
      "extension.ogg"  = { profile = "audio-only"; };
      "extension.flac" = { profile = "audio-only"; };
      "extension.wav"  = { profile = "audio-only"; };
      "extension.aac"  = { profile = "audio-only"; };

      # Low-power mode — minimal GPU load (toggle live with ALT+p)
      "low-power" = {
        profile             = "fast";
        vo                  = "gpu";
        gpu-api             = "vulkan";
        hwdec               = "vaapi";
        scale               = "bilinear";
        cscale              = "bilinear";
        dscale              = "bilinear";
        interpolation       = "no";
        video-sync          = "audio";
        tone-mapping        = "clip";
        deband              = "no";
        hdr-compute-peak    = "no";
        icc-profile-auto    = "no";
        dither              = "no";
        correct-downscaling = "no";
        sigmoid-upscaling   = "no";
      };

      # Network Streaming Cache — aggressive buffering for SMB/HTTP/HTTPS streams
      "protocol.smb" = {
        profile-restore         = "copy";
        cache                   = "yes";
        cache-secs              = 600;
        demuxer-max-bytes       = "2048M";
        demuxer-max-back-bytes  = "1024M";
        demuxer-hysteresis-secs = 90;
      };
      "protocol.http" = {
        profile-restore              = "copy";
        cache                        = "yes";
        cache-pause-initial          = "no";
        demuxer-lavf-analyzeduration = 1;
        cache-secs                   = 1000;
        demuxer-max-bytes            = "1024M";
        demuxer-max-back-bytes       = "512M";
        demuxer-readahead-secs       = 300;
        demuxer-hysteresis-secs      = 90;
      };
      "protocol.https" = {
        profile-restore              = "copy";
        cache                        = "yes";
        cache-pause-initial          = "no";
        demuxer-lavf-analyzeduration = 1;
        cache-secs                   = 1000;
        demuxer-max-bytes            = "1024M";
        demuxer-max-back-bytes       = "512M";
        demuxer-readahead-secs       = 300;
        demuxer-hysteresis-secs      = 90;
      };
    };

    # -------------------------------------------------------------------------
    # input.conf
    # -------------------------------------------------------------------------
    bindings = {
      # Stream Quality (Command Palette)
      "ALT+q" = "script-message-to command_palette show-command-palette \"Stream Quality\"";

      # Low-power profile toggle (persistent)
      "ALT+p" = "script-binding profile_cycle/profile-cycle";

      # Multi-connection stream proxy toggle (helpers/lib/stream_proxy.ts)
      "ALT+m" = "script-binding resolvers/toggle-stream-proxy";

      # YouTube Up Next auto-queue & related videos picker (scripts/youtube_next.lua)
      "ALT+n" = "script-binding youtube_next/open-related";
      "ALT+N" = "script-binding youtube_next/toggle-auto-queue";

      # Mouse
      "MOUSE_BTN0_DBL"  = "cycle fullscreen";
      "MOUSE_BTN1"      = "quit";
      "MOUSE_BTN2"      = "cycle pause";
      "MOUSE_BTN2_DBL"  = "quit";
      "WHEEL_UP"        = "no-osd seek -5";
      "WHEEL_DOWN"      = "no-osd seek +5";
      "Ctrl+WHEEL_UP"   = "add video-zoom  0.1";
      "Ctrl+WHEEL_DOWN" = "add video-zoom -0.1";

      # Arrow / Navigation keys
      "RIGHT"       = "no-osd seek +5  relative+keyframes";
      "LEFT"        = "no-osd seek -5  relative+keyframes";
      "SHIFT+RIGHT" = "no-osd seek +1  relative+exact";
      "SHIFT+LEFT"  = "no-osd seek -1  relative+exact";
      "CTRL+RIGHT"  = "frame-step ; show-text \"Frame: \${estimated-frame-number} / \${estimated-frame-count}\"";
      "CTRL+LEFT"   = "frame-back-step ; show-text \"Frame: \${estimated-frame-number} / \${estimated-frame-count}\"";

      "UP"         = "no-osd seek +30  relative+keyframes";
      "DOWN"       = "no-osd seek -30  relative+keyframes";
      "SHIFT+UP"   = "no-osd seek +120 relative+keyframes";
      "SHIFT+DOWN" = "no-osd seek -120 relative+keyframes";

      "PGUP"  = "no-osd seek +600 relative+keyframes";
      "PGDWN" = "no-osd seek -600 relative+keyframes";

      "ALT+RIGHT" = "add video-pan-x -0.01";
      "ALT+LEFT"  = "add video-pan-x +0.01";
      "ALT+UP"    = "add video-pan-y +0.01";
      "ALT+DOWN"  = "add video-pan-y -0.01";

      # Number row — image adjustments & volume
      "1"  = "add contrast -1 ; show-text \"Contrast: \${contrast}\"";
      "2"  = "add contrast +1 ; show-text \"Contrast: \${contrast}\"";
      "3"  = "add brightness -1 ; show-text \"Brightness: \${brightness}\"";
      "4"  = "add brightness +1 ; show-text \"Brightness: \${brightness}\"";
      "5"  = "add gamma -1 ; show-text \"Gamma: \${gamma}\"";
      "6"  = "add gamma +1 ; show-text \"Gamma: \${gamma}\"";
      "7"  = "add saturation -1 ; show-text \"Saturation: \${saturation}\"";
      "8"  = "add saturation +1 ; show-text \"Saturation: \${saturation}\"";
      "9"  = "add volume -2 ; show-text \"Volume: \${volume}\"";
      "0"  = "add volume +2 ; show-text \"Volume: \${volume}\"";
      "!"  = "cycle ontop";
      "_"  = "cycle window-minimized";
      "\\" = "cycle mute";

      # Q / W / E / R / T / Y / U / I / O / P row
      "Q"      = "quit-watch-later";
      "q"      = "quit";

      "w"      = "script-message osc-playlist";
      "W"      = "playlist-shuffle";
      "e"      = "playlist-prev ; show-text \"\${playlist-pos-1}/\${playlist-count}\"";

      "r"      = "playlist-next ; show-text \"\${playlist-pos-1}/\${playlist-count}\"";
      "R"      = "script-binding SimpleHistory/open-list-recents";
      "CTRL+r" = "script-binding SimpleHistory/history-resume";
      "ALT+R"  = "script-binding SimpleHistory/history-load-last";

      "t"      = "cycle-values sub-use-margins \"yes\" \"no\"";
      "T"      = "script-binding thumbfast/toggle-thumbnailer";
      "CTRL+t" = "cycle-values blend-subtitles \"yes\" \"video\" \"no\"";

      "y"      = "cycle-values stretch-image-subs-to-screen \"yes\" \"no\"";
      "Y"      = "cycle-values stretch-dvd-subs \"yes\" \"no\"";

      "u"      = "cycle-values hwdec \"auto\" \"no\"";
      "U"      = "cycle-values vf \"format=colorlevels=full\" \"format=colorlevels=auto\" \"format=colorlevels=limited\"";

      "i"      = "script-binding stats/display-stats";
      "I"      = "script-binding stats/display-stats-toggle";
      "CTRL+i" = "script-binding stream_info/display-info";
      "ALT+i"  = "script-binding stream_info/display-info-toggle";
      "B"      = "script-binding stream_info/open-in-browser";
      "CTRL+b" = "script-binding stream_info/open-in-browser";
      "o"      = "cycle-values osd-level 3 1";
      "O"      = "script-binding osc/visibility";
      "p"      = "cycle-values video-rotate 90 180 270 0";
      "P"      = "cycle-values video-aspect \"16:9\" \"4:3\" \"2.35:1\" \"16:10\"";

      # A / S / D / F / G / H / J / K / L row
      "a"      = "cycle audio";
      "A"      = "cycle-values af \"lavfi=[dynaudnorm=f=200:g=5:r=0.1]\" \"\"";

      "s"      = "cycle sub";
      "S"      = "cycle sub-visibility";
      "CTRL+s" = "screenshot";

      "d"      = "cycle-values video-zoom \"0\" \"0.5\" \"1.0\" \"1.5\" \"2.0\" ; show-text \"Zoom: \${video-zoom}\"";
      "D"      = "cycle edition";
      "CTRL+d" = "cycle video";

      "f"      = "cycle fullscreen ; show-text \"Scale: \${window-scale}\"";
      "F"      = "vf clr \"\" ; show-text \"Filters cleared\"";

      "g"      = "cycle-values video-sync display-resample audio ; cycle-values interpolation yes no ; show-text \"Interpolation: \${interpolation} (\${tscale})\"";
      "G"      = "cycle-values tscale \"linear\" \"catmull_rom\" \"mitchell\" \"bicubic\" \"oversample\" ; show-text \"Interpolation: \${interpolation} (\${tscale})\"";
      "CTRL+g" = "cycle-values interpolation no yes ; show-text \"Interpolation: \${interpolation} (\${tscale})\"";

      "h"      = "seek -5";
      "H"      = "script-binding SimpleHistory/open-list";
      "CTRL+H" = "script-binding SimpleHistory/history-incognito-mode";

      "j"      = "seek -30";
      "J"      = "cycle deband";
      "k"      = "seek +30";
      "K"      = "cycle deinterlace";
      "l"      = "seek +5";
      "L"      = "cycle-values loop-file yes no ; show-text \"\${?=loop-file==inf:Looping enabled (file)}\${?=loop-file==no:Looping disabled (file)}\"";
      "CTRL+l" = "ab-loop";

      # Z / X / C / V / B / N / M row
      "CTRL+z"     = "script-binding UndoRedo/undo";
      "CTRL+Z"     = "script-binding UndoRedo/redo";
      "CTRL+ALT+z" = "script-binding UndoRedo/undoLoop";
      "c"          = "script-message osc-chapterlist";
      "C"          = "script-binding ppv_chat/toggle";
      "CTRL+c"     = "script-binding SmartCopyPaste/copy";
      "CTRL+ALT+c" = "script-binding SmartCopyPaste/copy-specific";
      "v"          = "script-message osc-tracklist";
      "CTRL+v"     = "script-binding SmartCopyPaste/paste";
      "CTRL+ALT+v" = "script-binding SmartCopyPaste/paste-specific";
      "b"          = "script-binding sponsorblock_minimal/sponsorblock";

      "n"      = "add audio-delay +0.10";
      "N"      = "add audio-delay -0.10";
      "CTRL+n" = "set sub-delay 0";

      "m"      = "add sub-delay +0.10";
      "M"      = "add sub-delay -0.10";
      "CTRL+m" = "set sub-delay 0";

      ","  = "add sub-scale -0.05";   # decrease subtitle font size
      "<"  = "add sub-scale +0.05";   # increase subtitle font size
      "."  = "add sub-pos -1";        # move subtitles up
      ">"  = "add sub-pos +1";        # move subtitles down

      "/"  = "sub-step +1 ; show-text \"Sub Step +1 (timing adjustment)\"";
      "?"  = "sub-step -1 ; show-text \"Sub Step -1 (timing adjustment)\"";

      # Special keys
      "ESC"               = "cycle fullscreen";
      "SPACE"             = "cycle pause";
      "IDEOGRAPHIC_SPACE" = "cycle pause";
      "TAB"               = "script-binding file_browser/browse-files";
      "CTRL+o"            = "script-binding file_browser/open-browser";
      "ALT+o"             = "script-binding file_browser/browse-directory/get-user-input";
      "ENTER"             = "show-progress";
      "SHIFT+ENTER"       = "script-binding playlistmanager/showplaylist";
      "BS"                = "revert-seek";
      "SHIFT+BS"          = "set speed 1.0 ; set gamma 0 ; set brightness 0 ; set contrast 0 ; set saturation 0 ; set hue 0 ; show-text \"Speed/Gamma/Brightness/Contrast/Saturation/Hue resetted\"";
      "ALT+BS"            = "set video-pan-x 0 ; set video-pan-y 0 ; show-text \"Pan resetted\"";
      "META+BS"           = "set video-zoom 0 ; show-text \"Zoom resetted\"";

      # Function keys / Command Palette
      "F11"    = "script-binding console/enable";
      "Ctrl+p" = "script-message-to command_palette show-command-palette \"Command Palette\"";
      "F1"     = "script-message-to command_palette show-command-palette \"Bindings\"";
      "F2"     = "script-message-to command_palette show-command-palette \"Properties\"";
      "F3"     = "script-message-to command_palette show-command-palette \"Commands\"";
      "F4"     = "script-message-to command_palette show-command-palette \"Options\"";
      "F8"     = "script-message-to command_palette show-command-palette \"Playlist\"";
      "F9"     = "script-message-to command_palette show-command-palette \"Tracks\"";
      "Alt+a"  = "script-message-to command_palette show-command-palette \"Audio Tracks\"";
      "Alt+s"  = "script-message-to command_palette show-command-palette \"Subtitle Tracks\"";
      "Alt+b"  = "script-message-to command_palette show-command-palette \"Secondary Subtitle\"";
      "Alt+v"  = "script-message-to command_palette show-command-palette \"Video Tracks\"";
      "Alt+c"  = "script-message-to command_palette show-command-palette \"Chapters\"";
      "Alt+P"  = "script-message-to command_palette show-command-palette \"Profiles\"";
      "Alt+d"  = "script-message-to command_palette show-command-palette \"Audio Devices\"";
      "Alt+l"  = "script-message-to command_palette show-command-palette \"Subtitle Line\"";
      "Alt+t"  = "script-message-to command_palette show-command-palette \"Blu-ray Titles\"";
      "Alt+r"  = "script-message-to command_palette show-command-palette \"Aspect Ratio\"";
      "Alt+f"  = "script-message-to command_palette show-command-palette \"Recent Files\"";

      # Numpad — pan
      "ALT+KP8" = "add video-pan-y .05";
      "ALT+KP6" = "add video-pan-x -.05";
      "ALT+KP2" = "add video-pan-y -.05";
      "ALT+KP4" = "add video-pan-x .05";
    };
  };
}
