# modules/home/hotkey-overlay.nix
# Searchable hotkey cheatsheet on Mod+Shift+/: every niri bind with a hotkey-overlay.title, shown in noctalia dmenu.
{ config, lib, pkgs, ... }:
let
  pretty = lib.replaceStrings
    [ "Slash" "Period" "Comma" "BracketLeft" "BracketRight" "Minus" "Equal" "Page_Up" "Page_Down" "Escape"
      "XF86AudioRaiseVolume" "XF86AudioLowerVolume" "XF86AudioMicMute" "XF86AudioMute"
      "XF86AudioPlay" "XF86AudioPause" "XF86AudioStop" "XF86AudioPrev" "XF86AudioNext"
      "XF86MonBrightnessUp" "XF86MonBrightnessDown" ]
    [ "/" "." "," "[" "]" "-" "=" "PgUp" "PgDn" "Esc"
      "Vol+" "Vol-" "MicMute" "Mute"
      "Play" "Pause" "Stop" "Prev" "Next"
      "Bright+" "Bright-" ];

  titled = lib.filter (b: b.title != null && !b.hidden) (lib.mapAttrsToList (key: b: {
    key = pretty key;
    title = b.hotkey-overlay.title or null;
    hidden = b.hotkey-overlay.hidden or false;
  }) config.programs.niri.settings.binds);

  cheatsheet = pkgs.writeText "hotkeys.txt" (lib.concatMapStrings (b: "${b.key}   ${b.title}\n")
    (lib.sort (a: b: a.title < b.title) titled));

  hotkeyOverlay = pkgs.writeShellApplication {
    name = "hotkey-overlay";
    runtimeInputs = [ pkgs.procps ];
    text = ''
      # Pressing Mod+Shift+/ while a noctalia dmenu is open closes it.
      if pgrep -f 'noctalia dmenu' >/dev/null; then
        noctalia msg panel-close >/dev/null
        exit 0
      fi
      noctalia dmenu -p "Shortcuts" < ${cheatsheet} >/dev/null || true # view only: selection is discarded
    '';
  };
in
{
  home.packages = [ hotkeyOverlay ];

  programs.niri.settings.binds."Mod+Shift+Slash" = {
    hotkey-overlay.title = "Search hotkey cheatsheet";
    action.spawn = [ "hotkey-overlay" ];
    repeat = false;
  };
}
