{ config, lib, pkgs, user, ... }:
let
  muxConfig = mode: pkgs.writeText "tuf-${mode}.json" (builtins.toJSON {
    inherit mode;
    vfio_enable = false;
    vfio_save = false;
    always_reboot = false;
    no_logind = false;
    logout_timeout_s = 180;
    hotplug_type = "None";
  });

  profile = { mode, cpu ? false, gpu ? false, audit ? false }: {
    services.tuf-control = {
      nativeCooling = !audit;
      nativeAccessories = !audit;
      managedCpu = cpu;
      dynamicBoostTrial = gpu || (cpu && mode == "AsusMuxDgpu");
      dynamicBoostSession = cpu && mode == "AsusMuxDgpu";
      renderTrial = gpu;
      lactCurve = audit;
      privateLactAudit = audit;
    };
    services.lact.enable = audit;
    systemd.services.supergfxd = {
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      serviceConfig = {
        ExecStartPre = "-${pkgs.systemd}/bin/udevadm settle --timeout=10";
        BindReadOnlyPaths = [ "${muxConfig mode}:/etc/supergfxd.conf" ];
        ReadOnlyPaths = [ "/sys" ];
        TimeoutStartSec = 20;
      };
    };
  };
in {
  config = lib.mkMerge [
    {
      services.tuf-control = {
        enable = true;
        users = [ user ];
        mode = "managed";
        graphicsSwitch = true;
        nvmlProbe = true;
        niriSession = true;
      };
      powerManagement.cpuFreqGovernor = null;
      systemd.services.nvidia-powerd.enable = false;
    }
    (lib.mkIf (!config.isSpecialisation) (lib.mkMerge [
      (profile { mode = "AsusMuxDgpu"; cpu = true; })
      {
        specialisation = {
          tuf-hybrid.configuration = profile { mode = "Hybrid"; cpu = true; };
          tuf-gpu.configuration = profile { mode = "AsusMuxDgpu"; gpu = true; };
          tuf-lact-audit.configuration = profile { mode = "AsusMuxDgpu"; audit = true; };
        };
      }
    ]))
  ];
}
