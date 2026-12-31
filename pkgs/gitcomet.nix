{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  copyDesktopItems,
  makeBinaryWrapper,
  makeDesktopItem,
  fontconfig,
  libxcb,
  libxkbcommon,
  libGL,
  vulkan-loader,
  wayland,
  git,
  xdg-utils,
}: let
  version = "0.4.0";

  icon = fetchurl {
    url = "https://raw.githubusercontent.com/Auto-Explore/GitComet/v${version}/assets/gitcomet_logo.svg";
    hash = "sha256-TDXq8jQnCUpoIReQoZA4Zq344vsz86JGEz63x9oAQCY=";
  };
in
  stdenv.mkDerivation {
    pname = "gitcomet";
    inherit version;

    src = fetchurl {
      url = "https://github.com/Auto-Explore/GitComet/releases/download/v${version}/gitcomet-v${version}-linux-x86_64.tar.gz";
      hash = "sha256-cSkhRnJZNsZW8oN2DlxHDqqVCWeR0BsUfmgfnxqgiQ0=";
    };

    nativeBuildInputs = [
      autoPatchelfHook
      copyDesktopItems
      makeBinaryWrapper
    ];

    buildInputs = [
      fontconfig
      libxcb
      libxkbcommon
      stdenv.cc.cc.lib
    ];

    runtimeDependencies = [
      libGL
      vulkan-loader
      wayland
    ];

    desktopItems = [
      (makeDesktopItem {
        name = "gitcomet";
        desktopName = "GitComet";
        comment = "Git UI built with GPUI";
        exec = "gitcomet";
        icon = "gitcomet";
        startupWMClass = "gitcomet";
        categories = [
          "Development"
          "RevisionControl"
        ];
      })
    ];

    installPhase = ''
      runHook preInstall

      install -Dm755 gitcomet $out/bin/gitcomet
      install -Dm644 ${icon} $out/share/icons/hicolor/scalable/apps/gitcomet.svg

      runHook postInstall
    '';

    postFixup = ''
      wrapProgram $out/bin/gitcomet \
        --prefix PATH : "${
        lib.makeBinPath [
          git
          xdg-utils
        ]
      }" \
        --set-default GITCOMET_NO_UPDATE_CHECK 1
    '';

    meta = {
      description = "Fast, resource-efficient Git GUI written in Rust (prebuilt binary)";
      homepage = "https://gitcomet.dev";
      changelog = "https://github.com/Auto-Explore/GitComet/releases/tag/v${version}";
      license = with lib.licenses; [
        agpl3Only
        ofl
      ];
      mainProgram = "gitcomet";
      platforms = ["x86_64-linux"];
    };
  }
