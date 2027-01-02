{...}: {
  # Same prompt as on Windows (catppuccin mocha powerline), in zsh.
  programs.starship = {
    enable = true;
    settings = builtins.fromTOML (builtins.readFile ./starship/starship.toml);
  };
}
