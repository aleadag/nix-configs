{
  config,
  flake,
  lib,
  pkgs,
  ...
}:
let
  agentsCfg = config.home-manager.dev.coding-agents;
  cfg = agentsCfg.agent-steward;
  jsonFormat = pkgs.formats.json { };
  configFile = jsonFormat.generate "agent-steward.json" cfg.settings;
  approvalConfigFile = jsonFormat.generate "agent-steward-targets.json" {
    auto_approve = cfg.autoApprove;
  };
  stewardPackages = flake.inputs.agent-steward.packages.${pkgs.stdenv.hostPlatform.system};
  package = stewardPackages.default;
  recoverPlugin = "${package}/share/agent-steward/herdr-plugins/agent-steward-recover";
  stopPlugin =
    pkgs.runCommandLocal "agent-steward-recover-plugin"
      {
        nativeBuildInputs = [
          pkgs.makeWrapper
        ];
      }
      ''
        mkdir -p "$out"
        cp -f ${recoverPlugin}/herdr-plugin.toml "$out/herdr-plugin.toml"
        makeWrapper ${pkgs.runtimeShell} "$out/run.sh" \
          --add-flags ${lib.escapeShellArg "${recoverPlugin}/run.sh"} \
          --prefix PATH : ${pkgs.coreutils}/bin
      '';
in
{
  imports = [ ./waybar.nix ];

  options.home-manager.dev.coding-agents.agent-steward = {
    enable = lib.mkEnableOption "agent-steward" // {
      default = agentsCfg.enable;
    };
    autoApprove = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable best-effort permission approval through the Herdr recover plugin";
    };
    settings = lib.mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = "Declarative nonsensitive agent-steward settings";
    };
  };
  config = lib.mkIf cfg.enable {
    home.packages = [ package ];
    home.shellAliases.stw = "agent-steward";
    xdg.configFile."agent-steward/config.json".source = configFile;
    xdg.configFile."herdr/plugins/config/agent-steward-recover/targets.json".source =
      approvalConfigFile;
    systemd.user.services.agent-steward-quota-refresh = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      Unit = {
        Description = "Refresh agent-steward quota snapshots";
        Wants = [ "network-online.target" ];
        After = [ "network-online.target" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${package}/bin/agent-steward quota refresh";
        Nice = 10;
      };
    };
    systemd.user.timers.agent-steward-quota-refresh = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      Unit.Description = "Hourly agent-steward quota refresh";
      Timer = {
        OnCalendar = "*:0/15";
        Persistent = true;
        RandomizedDelaySec = 300;
      };
      Install.WantedBy = [ "timers.target" ];
    };
    home-manager.dev.ollama.enable = true;
    home-manager.dev.coding-agents.herdr.plugins = lib.mkIf agentsCfg.herdr.enable [
      stopPlugin
    ];
    home-manager.dev.coding-agents.agent-steward.settings = lib.mapAttrsRecursive (
      _: value: lib.mkDefault value
    ) (import ./config.nix);
    home-manager.dev.coding-agents.skills.agent-to-agent = ../skills/agent-to-agent;
    home-manager.dev.coding-agents.skills.agent-steward =
      flake.inputs.agent-steward + "/skills/agent-steward";
  };
}
