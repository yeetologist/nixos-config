{ pkgs, config, lib, user, host, ... }:

{
  programs.zsh = {
    enable                    = true;
    dotDir                    = "${config.xdg.configHome}/zsh";
    enableCompletion          = true;
    autosuggestion.enable     = true;
    syntaxHighlighting.enable = true;

    # Start niri after logging in on tty1; other TTYs and SSH stay plain shells.
    profileExtra = ''
      if [ "$(tty)" = /dev/tty1 ] && [ -z "$WAYLAND_DISPLAY" ]; then
        exec niri-session -l
      fi
    '';

    # Load local untracked secrets (kept outside git and /nix/store).
    envExtra = ''
      [ -f "$HOME/.config/secrets/cliproxy.env" ] && source "$HOME/.config/secrets/cliproxy.env"
    '';

    # -------------------------------------------------------------------------
    # Shell options  (setopt)
    # -------------------------------------------------------------------------
    setOptions = [
      "AUTO_CD"
      "INTERACTIVE_COMMENTS" # allow `# comments` in interactive / pasted commands
      "NONOMATCH"            # pass unmatched globs/URLs through like bash
      # History deduplication
      "EXTENDED_HISTORY"
      "HIST_EXPIRE_DUPS_FIRST"
      "HIST_IGNORE_DUPS"
      "HIST_IGNORE_ALL_DUPS"
      "HIST_IGNORE_SPACE"
      "HIST_FIND_NO_DUPS"
      "HIST_SAVE_NO_DUPS"
      "HIST_BEEP"
    ];

    # -------------------------------------------------------------------------
    # History
    # -------------------------------------------------------------------------
    history = {
      size        = 10000;
      save        = 10000;
      path        = "$HOME/.cache/zsh/history";
      extended    = true;
      ignoreDups  = true;
      ignoreSpace = true;
    };

    # -------------------------------------------------------------------------
    # Oh-My-Zsh
    # -------------------------------------------------------------------------
    oh-my-zsh = {
      enable  = true;
      plugins = [ "git" "sudo" ];
    };

    # Prompt: starship (modules/home/starship.nix), same as on Windows.
    # Aliases are defined in home.shellAliases below so both zsh and bash get them.

    initContent = lib.mkMerge [
      ''
        # -----------------------------------------------------------------------
        # Completion styling
        # -----------------------------------------------------------------------
        zmodload zsh/complist
        zstyle ':completion:*' menu select
        zstyle ':completion:*' list-colors ''${(s.:.)LS_COLORS}
        zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}' 'r:|[-_.]=* r:|=*' 'm:{a-z}={A-Z} r:|[-_.]=* r:|=*'
        zstyle ':completion:*' verbose yes
        zstyle ':completion:*:descriptions' format "$fg[yellow]%B--- %d%b"
        zstyle ':completion:*:messages'     format '%d'
        zstyle ':completion:*:warnings'     format "$fg[red]No matches for:$reset_color %d"
        zstyle ':completion:*:corrections'  format '%B%d (errors: %e)%b'
        zstyle ':completion:*' group-name   ""
        # Include hidden files in completion
        _comp_options+=(globdots)

        # -----------------------------------------------------------------------
        # Vi mode
        # -----------------------------------------------------------------------
        bindkey -v
        export KEYTIMEOUT=1

        # Vim keys in tab-complete menu
        bindkey -M menuselect 'h' vi-backward-char
        bindkey -M menuselect 'k' vi-up-line-or-history
        bindkey -M menuselect 'l' vi-forward-char
        bindkey -M menuselect 'j' vi-down-line-or-history
        bindkey -v '^?' backward-delete-char

        # Cursor shape: block in normal mode, beam in insert mode
        function zle-keymap-select {
          if [[ ''${KEYMAP} == vicmd ]] || [[ $1 = 'block' ]]; then
            echo -ne '\e[1 q'
          elif [[ ''${KEYMAP} == main ]] || [[ ''${KEYMAP} == viins ]] || \
               [[ ''${KEYMAP} = "" ]] || [[ $1 = 'beam' ]]; then
            echo -ne '\e[5 q'
          fi
          zle reset-prompt # redraw so starship's vi-mode symbol updates
        }
        zle -N zle-keymap-select

        zle-line-init() {
          zle -K viins
          echo -ne "\e[5 q"
        }
        zle -N zle-line-init
        echo -ne '\e[5 q'                # beam cursor on startup
        preexec() { echo -ne '\e[5 q'; } # beam cursor before each command

        # -----------------------------------------------------------------------
        # Key bindings
        # -----------------------------------------------------------------------
        bindkey -s '^f' 'cd "$(dirname "$(fzf)")"\n' # fzf cd
        bindkey -s '^p' 'ping -c 2 google.com\n'
        bindkey '^[[P' delete-char
        # Edit current line in $EDITOR (ctrl-e)
        autoload -Uz edit-command-line; zle -N edit-command-line
        bindkey '^e' edit-command-line

        # -----------------------------------------------------------------------
        # Functions
        # -----------------------------------------------------------------------
        unalias gac gl 2>/dev/null || true

        gac() {
          git add . && git commit -v
        }

        gl() {
          git log --graph --branches --abbrev-commit --decorate --all \
            --format='format:%C(bold green)%h%C(reset) - %C(bold cyan)%aD%C(reset) %C(bold green)(%ar)%C(reset)%C(bold yellow)%d%C(reset)%n          %C(white)%s%C(reset) %C(dim white)- %an%C(reset)'
        }

        # `y` (yazi, cd on exit) comes from programs.yazi's zsh integration.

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
            if [[ "''${arg:l}" =~ \.(m4b|mp3|m4a|opus|ogg|flac|wav|aac)$ ]]; then
              is_audio=1
              break
            fi
          done
          if (( is_audio )); then
            command mpv --load-scripts=no --script="$HOME/.config/mpv/scripts/audio_history.lua" "$@"
          else
            command mpv "$@"
          fi
        }
      ''
    ];
  };

  # ---------------------------------------------------------------------------
  # Shared shell aliases (applied to both zsh and bash via Home Manager)
  # ---------------------------------------------------------------------------
  home.shellAliases = {
    # NixOS
    up        = "sudo nixos-rebuild switch --flake /home/${user}/nixos-config#${host}";
    up-agents = "nix flake update llm-agents --flake /home/${user}/nixos-config && up";
    up-all    = "nix flake update --flake /home/${user}/nixos-config && up";
    btw       = "echo 'I use NixOS, btw'";

    # Editor
    vim     = "nvim";
    vimdiff = "nvim -d";
    magit   = "nvim -c MagitOnly";
    e       = "nvim";

    # Common abbreviations
    se   = "sudoedit";
    sc   = "systemctl";
    jc   = "journalctl -r";
    ka   = "pkill";
    sdn  = "sudo shutdown -h now";
    bios = "systemctl reboot --firmware-setup"; # restart-into-bios on Windows
    smi  = "sudo make install";
    pt   = "patch --merge -i";
    t    = "tldr";
    wa   = "whatis";
    lsf  = "lsblk -f";
    dft  = "df -Th";
    dust = "dust -x";

    # yt-dlp
    yd      = "yt-dlp";
    yt      = "yt-dlp --add-metadata --write-sub --sub-lang en -N 3 -i";
    yta     = "yt-dlp --add-metadata -N 3 -x -S ext -f bestaudio/best -o '~/Downloads/Music/%(title)s_%(id)s.%(ext)s'";
    ytF     = "yt-dlp -F";
    ytf     = "yt-dlp -f";
    ytamp3  = "yt-dlp --extract-audio --audio-format mp3 -o '~/Downloads/Music/%(title)s_%(id)s.%(ext)s' -i";
    yt4     = "yt-dlp --add-metadata -S ext -f 'bestvideo[height<=480]+bestaudio/best' -N 3 --write-sub --sub-lang en -i";
    yt7     = "yt-dlp --add-metadata -S ext -f 'bestvideo[height<=720]+bestaudio/best' -N 3 --write-sub --sub-lang en -i";
    ytvbest = "yt-dlp --add-metadata -S ext -f 'bv*+ba/b' -N 3 --write-sub --sub-lang en -i";
    ytmeta  = "yt-dlp --add-metadata --write-description --write-info-json --write-annotations --write-sub --sub-lang en --write-thumbnail --skip-download -i";
    ytsub   = "yt-dlp --skip-download --write-auto-sub -i";
    yten    = "yt-dlp --write-sub --sub-lang en --skip-download -i";

    # Git (old `gh = git help everyday` dropped: it shadowed the GitHub CLI)
    gs    = "git status -sb";
    gc    = "git commit -v";
    gca   = "git commit -v --amend";
    gcf   = "git config --global";
    ga    = "git add";
    gpl   = "git pull";
    gpom  = "git pull origin master";
    gpu   = "git push --set-upstream";
    gpuom = "git push -u origin master";
    gd    = "git diff";
    gds   = "git diff --staged";
    gcm   = "git checkout master";
    gnb   = "git checkout -b";
    grs   = "git restore --staged";
    gr    = "git restore";
    grss  = "git restore --source";
    gre   = "git remote";
    gcl   = "git clone";
    gcle  = "git clean -fdi";
    gt    = "git ls-tree -r master --name-only";
    gb    = "git branch";
    gbr   = "git branch remote";
    gfr   = "git remote update";
    gm    = "git merge";
    gf    = "git fetch origin";
    gst   = "git stash";
    gfa   = "git fetch --all";
    grf   = "git reflog";
    grh   = "git reset --hard HEAD~";

    la        = "ls -la";
    agy-proxy = ''GOOGLE_GEMINI_BASE_URL="$CLIPROXY_BASE_URL" GEMINI_BASE_URL="$CLIPROXY_BASE_URL/v1" GRAPHIFY_GEMINI_MODEL="gemini-3-flash" GEMINI_API_KEY="$CLIPROXY_API_KEY" agy --settings "$HOME/cliproxy-agy.json" --model "CLIProxy: Gemini 4 Neon (Medium)"'';
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    enableBashIntegration = true;
    defaultOptions = [
      "--height 40%"
      "--layout=reverse"
      "--border"
    ];
  };

  # Ensure the zsh history directory exists before HM activation writes .zshrc
  home.activation.mkZshCacheDir = config.lib.dag.entryBefore [ "writeBoundary" ] ''
    mkdir -p "$HOME/.cache/zsh"
  '';
}
