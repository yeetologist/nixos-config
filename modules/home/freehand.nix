{
  config,
  inputs,
  pkgs,
  ...
}: let
  sharedSkills = config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/agents/skills";

  mergedSkills = pkgs.runCommand "agents-skills" {} ''
    mkdir -p "$out"

    for bucket in engineering productivity; do
      for dir in "${inputs.mattpocock-skills}/skills/$bucket"/*; do
        if [ -d "$dir" ] && [ -f "$dir/SKILL.md" ]; then
          cp -r "$dir" "$out/$(basename "$dir")"
        fi
      done
    done

    for skill in be-delusional; do
      dir="${inputs.dannymac180-skills}/$skill"
      if [ -d "$dir" ] && [ -f "$dir/SKILL.md" ]; then
        cp -r "$dir" "$out/$skill"
      fi
    done

    graphifyHome="$TMPDIR/graphify-home"
    mkdir -p "$graphifyHome"
    (cd "$graphifyHome" && HOME="$graphifyHome" "${pkgs.graphify}/bin/graphify" antigravity install >/dev/null)
    cp -r "$graphifyHome/.gemini/config/skills/graphify" "$out/graphify"

    for dir in "${./freehand-skills}"/*; do
      if [ -d "$dir" ]; then
        name="$(basename "$dir")"
        if [ -e "$out/$name" ]; then
          chmod -R u+w "$out/$name"
          rm -rf "$out/$name"
        fi
        cp -r "$dir" "$out/$name"
      fi
    done
  '';
in {
  home.packages = [pkgs.ctx7];

  # Keep the shared directory open to additional, unmanaged skills.
  xdg.configFile."agents/skills" = {
    source = mergedSkills;
    recursive = true;
  };
  xdg.configFile."freehand/skills".source = sharedSkills;
  xdg.configFile."freehand/AGENTS.md".text = ''
    ## CLI Tools
    Installed on PATH — prefer these over defaults:
    - `rg` instead of `grep -r`
    - `fd` instead of `find`
    - `jq` for JSON, `yq` for YAML/TOML
    - `git`, `python3`, and `bun` are available
  '';
  xdg.configFile."pi/skills".source = sharedSkills;
  home.file.".gemini/antigravity-cli/skills".source = sharedSkills;
  home.file.".gemini/config/skills".source = sharedSkills;
}
