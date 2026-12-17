{ config, pkgs, ... }:

let
  sharedSkills = config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/agents/skills";
in
{
  home.packages = [ pkgs.ctx7 ];

  # Keep the shared directory open to additional, unmanaged skills.
  xdg.configFile."agents/skills" = {
    source = ./freehand-skills;
    recursive = true;
  };
  xdg.configFile."freehand/skills".source = sharedSkills;
  home.file.".gemini/antigravity-cli/skills".source = sharedSkills;
}
