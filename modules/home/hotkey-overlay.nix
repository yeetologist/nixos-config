# modules/home/hotkey-overlay.nix
# Shortcut palette on Mod+Shift+/: every niri bind with a hotkey-overlay.title, searchable in noctalia dmenu; Enter runs it.
{
  config,
  lib,
  pkgs,
  host,
  ...
}: let
  pretty =
    lib.replaceStrings
    [
      "Slash"
      "Period"
      "Comma"
      "BracketLeft"
      "BracketRight"
      "Minus"
      "Equal"
      "Page_Up"
      "Page_Down"
      "Escape"
      "MouseMiddle"
      "WheelScrollUp"
      "WheelScrollDown"
      "WheelScrollLeft"
      "WheelScrollRight"
      "XF86AudioRaiseVolume"
      "XF86AudioLowerVolume"
      "XF86AudioMicMute"
      "XF86AudioMute"
      "XF86AudioPlay"
      "XF86AudioPause"
      "XF86AudioStop"
      "XF86AudioPrev"
      "XF86AudioNext"
      "XF86MonBrightnessUp"
      "XF86MonBrightnessDown"
    ]
    [
      "/"
      "."
      ","
      "["
      "]"
      "-"
      "="
      "PgUp"
      "PgDn"
      "Esc"
      "MidClick"
      "Wheel↑"
      "Wheel↓"
      "Wheel←"
      "Wheel→"
      "Vol+"
      "Vol-"
      "MicMute"
      "Mute"
      "Play"
      "Pause"
      "Stop"
      "Prev"
      "Next"
      "Bright+"
      "Bright-"
    ];

  # Display order; glyph shown inline (dmenu's own row icon is hard-coded), name as searchable subtitle.
  categories = [
    {
      name = "Apps & Menus";
      glyph = "󰀻";
    }
    {
      name = "Windows & Columns";
      glyph = "󰖯";
    }
    {
      name = "Sizing & Layout";
      glyph = "󰩨";
    }
    {
      name = "Workspaces & Monitors";
      glyph = "󰍹";
    }
    {
      name = "Mouse";
      glyph = "󰍽";
    }
    {
      name = "Screenshots";
      glyph = "󰄀";
    }
    {
      name = "Media";
      glyph = "󰝚";
    }
    {
      name = "System";
      glyph = "󰒓";
    }
    {
      name = "Other";
      glyph = "󰘥";
    }
  ];
  # First matching rule wins (lower-cased title). Unmatched binds land in "Other".
  rules = [
    {
      cat = "Mouse";
      re = "^mouse:";
    }
    {
      cat = "Screenshots";
      re = "screenshot|record";
    }
    {
      cat = "Media";
      re = "volume|mute|media|brightness|audio mixer";
    }
    {
      cat = "System";
      re = "power|lock|quit|inhibit|hotkey|niri|toggle bar";
    }
    {
      cat = "Windows & Columns";
      re = "^(focus|move) window|consume|close window|overview";
    }
    {
      cat = "Workspaces & Monitors";
      re = "workspace|monitor";
    }
    {
      cat = "Sizing & Layout";
      re = "width|height|maximize|fullscreen|expand|^center|preset|floating|tabbed";
    }
    {
      cat = "Windows & Columns";
      re = "column";
    }
    {
      cat = "Apps & Menus";
      re = "launcher|terminal|browser|herdr|file manager|menu|clipboard|emoji|notification|switcher|task manager";
    }
  ];
  categorize = title: let
    t = lib.toLower title;
    hit = lib.findFirst (r: builtins.match ".*(${r.re}).*" t != null) {cat = "Other";} rules;
  in
    hit.cat;
  catIndex = name: lib.lists.findFirstIndex (c: c.name == name) 0 categories;

  # bind action { name = args; } -> niri msg action name -- args (same effect as pressing the key).
  # shortcut: attrset args (named flags like screenshot.show-pointer) aren't mapped; such rows only show. Add flag mapping if one appears.
  actionCmd = action: let
    name = lib.head (lib.attrNames action);
    args = action.${name};
  in
    if lib.isAttrs args
    then null
    else ["niri" "msg" "action" name] ++ lib.optionals (args != []) (["--"] ++ map toString (lib.toList args));

  titled = lib.filter (b: b.title != null && !b.hidden) (lib.mapAttrsToList (key: b: {
      cmd = actionCmd b.action;
      key = pretty key;
      title = b.hotkey-overlay.title or null;
      hidden = b.hotkey-overlay.hidden or false;
    })
    config.programs.niri.settings.binds);

  # Non-Niri gestures (kanata thumb tap-hold on tuf): reference-only rows (cmd = null).
  extraRows = lib.optionals (host == "tuf") [
    {
      cmd = null;
      key = "Hold Back+Wheel↑/↓";
      title = "Mouse: focus column left / right (Mod+H/L)";
    }
    {
      cmd = null;
      key = "Hold Forward+Wheel↑/↓";
      title = "Mouse: focus workspace up / down";
    }
    {
      cmd = null;
      key = "Hold Forward+Drag L/R";
      title = "Mouse: move / resize window";
    }
    {
      cmd = null;
      key = "Tap Back / Forward";
      title = "Mouse: browser Back / Forward";
    }
  ];

  rows = map (b: b // {cat = categorize b.title;}) (titled ++ extraRows);
  sorted =
    lib.sort (a: b: let
      ia = catIndex a.cat;
      ib = catIndex b.cat;
    in
      if ia != ib
      then ia < ib
      else a.title < b.title)
    rows;

  # "glyph  key   title<TAB>category": noctalia dmenu shows the part after the tab as subtitle.
  label = b: "${(lib.elemAt categories (catIndex b.cat)).glyph}  ${b.key}   ${b.title}";
  cheatsheet = pkgs.writeText "hotkeys.txt" (lib.concatMapStrings (b: "${label b}\t${b.cat}\n") sorted);
  runCases =
    lib.concatMapStrings (b: "    ${lib.escapeShellArg (label b)}) exec ${lib.escapeShellArgs b.cmd} ;;\n")
    (lib.filter (b: b.cmd != null) sorted);

  hotkeyOverlay = pkgs.writeShellApplication {
    name = "hotkey-overlay";
    runtimeInputs = [pkgs.procps];
    text = ''
            # Pressing Mod+Shift+/ while a noctalia dmenu is open closes it.
            if pgrep -f 'noctalia dmenu' >/dev/null; then
              noctalia msg panel-close >/dev/null
              exit 0
            fi
            choice=$(noctalia dmenu -p "Shortcuts" < ${cheatsheet}) || exit 0
            choice=''${choice%%$'\t'*} # drop the category subtitle
            # Unmatched (freeform typed text) falls through and is ignored on purpose.
            case "$choice" in
      ${runCases}      esac
    '';
  };
in {
  home.packages = [hotkeyOverlay];

  programs.niri.settings.binds."Mod+Shift+Slash" = {
    hotkey-overlay.title = "Shortcut palette (search & run)";
    action.spawn = ["hotkey-overlay"];
    repeat = false;
  };
}
