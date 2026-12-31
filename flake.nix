{
  description = "NixOS configuration for nixos-btw";

  # ---------------------------------------------------------------------------
  # Inputs — external flakes this config depends on.
  # Share nixpkgs unless a binary cache depends on the upstream pins.
  # ---------------------------------------------------------------------------
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pre-built nix-index database + the `comma` (,) runner tool.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Niri scrollable-tiling Wayland compositor.
    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Arke file manager (Rust + GPUI, prebuilt Linux preview).
    arke-packages = {
      url = "github:Koimsurai/arke-packages";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    quadra = {
      url = "github:QuadraHQ/Quadra";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sculta = {
      url = "github:wrong-nebula/sculta";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    blender-cuda.url = "github:adithyagenie/blender-cuda-nixos";

    # Google Antigravity 2.0 Base App (CLI moved to llm-agents).
    antigravity-nix = {
      url = "github:jacopone/antigravity-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Daily-updated AI coding agents & tools (codex, agy, pi, herdr, t3code-desktop).
    # No nixpkgs follows = prebuilt from cache.numtide.com.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # G-Helper Linux (ASUS laptop control — replaces asusd / rog-control-center).
    ghelper = {
      url = "github:utajum/g-helper-linux?dir=nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Check a Rust port against the program it replaces.
    rust-anything = {
      url = "github:erkamyaman/rust-anything";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Official upstream Rust toolchains (PGO + BOLT + jemalloc + built-in rust-lld).
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Matt Pocock's agent skills (engineering + productivity buckets).
    mattpocock-skills = {
      url = "github:mattpocock/skills";
      flake = false;
    };

    # DannyMac180's agent skills (be-delusional).
    dannymac180-skills = {
      url = "github:DannyMac180/skills";
      flake = false;
    };
  };

  # ---------------------------------------------------------------------------
  # Outputs
  # ---------------------------------------------------------------------------
  outputs = {
    nixpkgs,
    home-manager,
    nix-index-database,
    ...
  } @ inputs: let
    # ── Machine-wide constants ───────────────────────────────────────────────
    # Edit only here; every module receives these via specialArgs / extraSpecialArgs
    # so nothing is hardcoded inside configuration.nix or home.nix.
    user = "bam";
    system = "x86_64-linux";
    timezone = "Asia/Jakarta";

    # One NixOS system per host folder: shared config + hosts/<host>/. `host` = folder = flake attribute.
    # Target platform comes from each host's hardware-configuration.nix (nixpkgs.hostPlatform).
    mkHost = host:
      nixpkgs.lib.nixosSystem {
        # Passed as named arguments to every NixOS module function.
        specialArgs = {inherit inputs user timezone host;};

        modules = [
          {nixpkgs.overlays = [inputs.rust-overlay.overlays.default];}
          ./configuration.nix
          ./hosts/${host} # this machine's hardware, disk layout and host-only settings

          # Niri compositor system integration.
          inputs.niri.nixosModules.niri

          inputs.arke-packages.nixosModules.default

          # nix-index DB (enables `nix-locate` and command-not-found hook).
          nix-index-database.nixosModules.nix-index

          # Home Manager integrated into nixos-rebuild — no separate `hm switch`.
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true; # share system nixpkgs, no extra eval
              useUserPackages = true; # HM packages land in /etc/profiles
              backupFileExtension = "backup";
              extraSpecialArgs = {
                inherit inputs user host;
              };
              users.${user}.imports = [./home.nix];
            };
          }
        ];
      };

    # Every folder in hosts/ is a host: hosts/laptop -> nixosConfigurations.laptop (add-host.sh creates them).
    hostNames =
      builtins.attrNames
      (nixpkgs.lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./hosts));
  in {
    formatter.${system} = nixpkgs.legacyPackages.${system}.alejandra;
    nixosConfigurations = nixpkgs.lib.genAttrs hostNames mkHost;
  };
}
