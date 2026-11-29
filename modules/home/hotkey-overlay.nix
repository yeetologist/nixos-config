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

  # Display order; glyph shown inline (dmenu's own row icon is hard-coded), name as searchable subtitle.
  categories = [
    { name = "Apps & Menus"; glyph = "󰀻"; }
    { name = "Windows & Columns"; glyph = "󰖯"; }
    { name = "Sizing & Layout"; glyph = "󰩨"; }
    { name = "Workspaces & Monitors"; glyph = "󰍹"; }
    { name = "Screenshots"; glyph = "󰄀"; }
    { name = "Media"; glyph = "󰝚"; }
    { name = "System"; glyph = "󰒓"; }
    { name = "Other"; glyph = "󰘥"; }
  ];
  # First matching rule wins (lower-cased title). Unmatched binds land in "Other".
  rules = [
    { cat = "Screenshots";           re = "screenshot|record"; }
    { cat = "Media";                 re = "volume|mute|media|brightness|audio mixer"; }
    { cat = "System";                re = "power|lock|quit|inhibit|hotkey|niri|toggle bar"; }
    { cat = "Windows & Columns";     re = "^(focus|move) window|consume|close window|overview"; }
    { cat = "Workspaces & Monitors"; re = "workspace|monitor"; }
    { cat = "Sizing & Layout";       re = "width|height|maximize|fullscreen|expand|^center|preset|floating|tabbed"; }
    { cat = "Windows & Columns";     re = "column"; }
    { cat = "Apps & Menus";          re = "launcher|terminal|file manager|menu|clipboard|emoji|notification|switcher|task manager"; }
  ];
  categorize = title: let
    t = lib.toLower title;
    hit = lib.findFirst (r: builtins.match ".*(${r.re}).*" t != null) { cat = "Other"; } rules;
  in hit.cat;
  catIndex = name: lib.lists.findFirstIndex (c: c.name == name) 0 categories;

  titled = lib.filter (b: b.title != null && !b.hidden) (lib.mapAttrsToList (key: b: {
    key = pretty key;
    title = b.hotkey-overlay.title or null;
    hidden = b.hotkey-overlay.hidden or false;
  }) config.programs.niri.settings.binds);

  rows = map (b: b // { cat = categorize b.title; }) titled;
  sorted = lib.sort (a: b: let ia = catIndex a.cat; ib = catIndex b.cat; in
    if ia != ib then ia < ib else a.title < b.title) rows;

  # "glyph  key   title<TAB>category": noctalia dmenu shows the part after the tab as subtitle.
  cheatsheet = pkgs.writeText "hotkeys.txt" (lib.concatMapStrings (b:
    "${(lib.elemAt categories (catIndex b.cat)).glyph}  ${b.key}   ${b.title}\t${b.cat}\n") sorted);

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
