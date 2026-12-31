# modules/home/noctalia.nix
# Noctalia desktop shell: bar, launcher, notifications, OSD, lock screen, idle, wallpaper, night light.
# These are defaults; anything changed in Noctalia's settings GUI is layered on top at runtime.
{...}: {
  programs.noctalia = {
    enable = true;
    systemd.enable = true; # starts with the niri session, restarts on crash / config change

    settings = {
      # No animations anywhere: panels, wallpaper changes, lock/unlock, idle dim.
      shell.animation.enabled = false;
      lockscreen = {
        transition = [];
        transition_duration = 0;
      };
      idle.pre_action_fade_seconds = 0;

      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Ayu";
      };

      wallpaper = {
        fill_color = "#1a1b26"; # solid background until an image is picked
        transition_duration = 0;
      };

      # Fixed 06:00-19:00 day; off by default, toggle from the bar / control center.
      location = {
        custom_schedule = true;
        sunrise = "06:00";
        sunset = "19:00";
      };
      nightlight = {
        enabled = false;
        temperature_day = 6500;
        temperature_night = 4000;
      };

      # Disable weather and hide its Control Center tab.
      weather.enabled = false;
      control_center.hidden_tabs = ["weather"];

      # Auto-hide top bar until the cursor touches the top edge (don't reserve the 34px strip).
      bar.default = {
        auto_hide = true;
        auto_hide_delay_ms = 200;
        reserve_space = false;
      };

      # 10 min idle: lock and power off monitors. Laptop suspend is added in hosts/tuf/home.nix.
      idle.behavior = {
        lock = {
          enabled = true;
          timeout = 600;
          action = "lock";
        };
        screen-off = {
          enabled = true;
          timeout = 600;
          action = "screen_off";
        };
      };
    };
  };
}
