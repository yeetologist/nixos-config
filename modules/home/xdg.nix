{config, ...}: let
  inherit (config.xdg) cacheHome dataHome stateHome;
  home = config.home.homeDirectory;
in {
  # Keep the base paths in NixOS for early PAM sessions. Use absolute paths
  # here because Home Manager does not guarantee variable expansion order.
  home.sessionVariables = {
    # Both directories can contain credentials alongside build state.
    ANDROID_USER_HOME = "${dataHome}/android";
    GRADLE_USER_HOME = "${dataHome}/gradle";
    RUSTUP_HOME = "${dataHome}/rustup";
    npm_config_cache = "${cacheHome}/npm";
    NUGET_PACKAGES = "${cacheHome}/nuget/packages";
    CUDA_CACHE_PATH = "${cacheHome}/nvidia/ComputeCache";
    PYTHON_HISTORY = "${stateHome}/python_history";
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
    documents = "${home}/Documents";
    download = "${home}/Downloads";
    pictures = "${home}/Pictures";
    videos = "${home}/Videos";
    # Point disabled categories at HOME so clients don't recreate them.
    desktop = home;
    music = home;
    projects = home;
    publicShare = home;
    templates = home;
  };
}
