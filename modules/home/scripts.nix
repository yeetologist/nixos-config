{ pkgs, ... }:

let
  mkScript = name: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text = builtins.readFile ../../scripts/${name}.sh;
    };
in
{
  home.packages = [
    # Freehand itself lives in the user's uv tools environment.
    (mkScript "freehand-phone" (with pkgs; [
      bash
      coreutils
      iproute2
      jq
      systemd
      tailscale
      util-linux
    ]))
  ];
}
