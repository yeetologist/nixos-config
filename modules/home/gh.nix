{pkgs, ...}: let
  mkGhAccount = name: user:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = with pkgs; [
        gh
        coreutils
      ];
      text = ''
        token="$(env -u GH_TOKEN -u GITHUB_TOKEN gh auth token -u "${user}")"
        [[ -n "$token" ]] || exit 1
        exec env -u GITHUB_TOKEN GH_TOKEN="$token" gh "$@"
      '';
    };
in {
  # Login (hosts.yml) stays out of the repo: run `gh auth login` once per machine.
  # Git credential helpers are wired in git.nix via gh-yeet / gh-proto instead.
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = false;
    settings = {
      git_protocol = "https";
      aliases.co = "pr checkout";
    };
  };

  home.packages = [
    (mkGhAccount "gh-proto" "prototemp")
    (mkGhAccount "gh-yeet" "yeetologist")
  ];
}
