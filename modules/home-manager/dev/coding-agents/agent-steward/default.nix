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
  waybarEnabled = pkgs.stdenv.hostPlatform.isLinux && config.programs.waybar.enable;
  jsonFormat = pkgs.formats.json { };
  # Pill display names. These strings are ours; the source vocabulary is upstream's.
  products = {
    codex = "Codex";
    xai = "xAI";
    antigravity = "Gemini";
  };
  # Snapshot ids say where a credential came from: a `pi_` prefix means Pi's store,
  # an unprefixed id means the tool's own login. A bucket whose entry omits
  # auth_source has exactly one possible source upstream, named here; the codex
  # bucket requires auth_source, so it has no implied source.
  impliedSource = {
    xai = "pi";
    antigravity = "agy";
  };
  # settings.quota_buckets is the only place a quota source is named. Entries use
  # upstream's own vocabulary (bucket plus an optional auth_source), and everything
  # the pill needs is derived from that declaration instead of a second registry of
  # sources. Invalid bucket/auth_source combinations are rejected by upstream's
  # ConfigSchema when the generated config is checked.
  sourceOf =
    entry:
    let
      bucket = entry.bucket or (throw "agent-steward: quota_buckets entry needs a bucket");
      source =
        entry.auth_source or (
          if lib.any (name: name == bucket) (builtins.attrNames impliedSource) then
            impliedSource.${bucket}
          else
            throw "agent-steward: quota_buckets bucket ${bucket} has no known credential source; add auth_source"
        );
      id = if source == "pi" then "pi_${bucket}" else bucket;
      tool = source;
      pool = if bucket == "antigravity" then "gemini" else "primary";
      # The pill names the product; the auth source belongs in the tooltip.
      label = products.${bucket};
    in
    {
      inherit
        id
        tool
        pool
        label
        ;
    };
  enabledSources = map sourceOf (cfg.settings.quota_buckets or [ ]);
  enabledBuckets = map (source: source.id) enabledSources;
  quotaInfo = lib.listToAttrs (
    map (
      source:
      lib.nameValuePair source.id {
        inherit (source)
          tool
          pool
          label
          ;
      }
    ) enabledSources
  );
  # The old pin discovers buckets from candidates. Synthetic models preserve
  # collection without implying a model selection or enabling reset hints.
  cliSettings =
    if stewardPackages ? steward-spawn then
      removeAttrs cfg.settings [ "quota_buckets" ]
      // {
        tools = lib.unique (map (bucket: quotaInfo.${bucket}.tool) enabledBuckets);
        candidates = map (bucket: {
          id = bucket;
          inherit (quotaInfo.${bucket}) tool;
          provider = "quota-only";
          model = "quota-only-${bucket}";
          quota_bucket = bucket;
          quota_pool = quotaInfo.${bucket}.pool;
          cost = 1;
          capabilities = "Quota mapping (legacy schema only)";
          thinking_levels = [
            {
              id = "default";
              description = "Native default";
            }
          ];
        }) enabledBuckets;
      }
    else
      cfg.settings;
  configFile = jsonFormat.generate "agent-steward.json" cliSettings;
  waybarPools = lib.imap0 (index: bucket: {
    inherit bucket;
    inherit (quotaInfo.${bucket})
      tool
      pool
      label
      ;
    name = "agent-steward-${toString index}";
  }) enabledBuckets;
  waybarModules = lib.listToAttrs (
    map (
      pool:
      lib.nameValuePair "custom/${pool.name}" {
        exec = lib.getExe (
          pkgs.writeShellApplication {
            name = "${pool.name}-waybar";
            text = ''
              exec ${pkgs.python3}/bin/python3 ${./waybar.py} ${
                lib.escapeShellArgs [
                  pool.bucket
                  pool.pool
                  pool.label
                  pool.tool
                ]
              }
            '';
          }
        );
        return-type = "json";
        escape = false;
        interval = 30;
      }
    ) waybarPools
  );
  waybarSelectors =
    suffix: lib.concatMapStringsSep ", " (pool: "#custom-${pool.name}${suffix}") waybarPools;
  approvalConfigFile = jsonFormat.generate "agent-steward-targets.json" {
    auto_approve = cfg.autoApprove;
  };
  stewardPackages = flake.inputs.agent-steward.packages.${pkgs.stdenv.hostPlatform.system};
  package = stewardPackages.default;
  recoverPlugin = "${package}/share/agent-steward/herdr-plugins/agent-steward-recover";
  stopPlugin =
    pkgs.runCommandLocal "agent-steward-recover-plugin"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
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
    programs.waybar.settings = lib.mkIf waybarEnabled {
      top = {
        modules-right = lib.mkBefore (map (pool: "custom/${pool.name}") waybarPools);
      }
      // waybarModules;
    };
    programs.waybar.style = lib.mkIf (waybarEnabled && waybarPools != [ ]) (
      lib.mkAfter ''
        ${waybarSelectors ""} {
          background: @base0C;
          color: @base00;
          border-radius: 4px;
          padding: 0 6px;
          margin: 0 2px;
        }
        ${waybarSelectors ".critical"} {
          background: @base08;
        }
        ${waybarSelectors ".unknown"} {
          background: @base01;
          color: @base04;
        }
      ''
    );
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
