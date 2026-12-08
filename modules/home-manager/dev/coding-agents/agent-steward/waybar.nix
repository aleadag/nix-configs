{
  config,
  lib,
  pkgs,
  ...
}:
let
  agentsCfg = config.home-manager.dev.coding-agents;
  cfg = agentsCfg.agent-steward;
  waybarEnabled = pkgs.stdenv.hostPlatform.isLinux && config.programs.waybar.enable;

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
in
{
  config = lib.mkIf cfg.enable {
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
  };
}
