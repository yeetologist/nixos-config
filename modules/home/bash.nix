{ config, ... }:

{
  # Bash — fallback shell (inherits shared aliases from home.shellAliases in zsh.nix)
  programs.bash = {
    enable = true;
    historyFile = "$HOME/.cache/bash/history"; # keep home dir clean

    initExtra = ''
      # Vi mode + matching keybindings from zsh.nix
      set -o vi
      bind '"\C-f": "cd \"$(dirname \"$(fzf)\")\"\n"'
      bind '"\C-p": "ping -c 2 google.com\n"'
      bind '"\C-e": edit-and-execute-command'

      # Functions (matching zsh.nix)
      gac() {
        git add . && git commit -v
      }

      gl() {
        git log --graph --branches --abbrev-commit --decorate --all \
          --format='format:%C(bold green)%h%C(reset) - %C(bold cyan)%aD%C(reset) %C(bold green)(%ar)%C(reset)%C(bold yellow)%d%C(reset)%n          %C(white)%s%C(reset) %C(dim white)- %an%C(reset)'
      }

      # gh wrapper: auto-select prototemp under ~/Documents/Github-proto, yeetologist elsewhere
      gh() {
        if [[ "''${1:-}" == "auth" ]] && [[ "''${2:-}" == "login" || "''${2:-}" == "logout" || "''${2:-}" == "refresh" || "''${2:-}" == "switch" ]]; then
          command gh "$@"
          return
        fi
        case "$PWD/" in
          "$HOME/Documents/Github-proto/"*) gh-proto "$@" ;;
          *) gh-yeet "$@" ;;
        esac
      }

      # mpv wrapper: load audio_history.lua only for audio files
      mpv() {
        local is_audio=0
        local arg
        for arg in "$@"; do
          case "''${arg,,}" in
            *.m4b|*.mp3|*.m4a|*.opus|*.ogg|*.flac|*.wav|*.aac)
              is_audio=1
              break
              ;;
          esac
        done
        if (( is_audio )); then
          command mpv --load-scripts=no --script="$HOME/.config/mpv/scripts/audio_history.lua" "$@"
        else
          command mpv "$@"
        fi
      }
    '';
  };

  # Ensure the bash history directory exists before HM writes .bashrc
  home.activation.mkBashCacheDir = config.lib.dag.entryBefore [ "writeBoundary" ] ''
    mkdir -p "$HOME/.cache/bash"
  '';
}

