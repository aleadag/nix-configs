{ flake, pkgs }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  stewardPackages = flake.inputs.agent-steward.packages.${system};
  inventory = import ../modules/home-manager/dev/coding-agents/agent-steward/config.nix;
  jsonFormat = pkgs.formats.json { };
  fakeAdapter = pkgs.writeShellScriptBin "agent-steward-herdr-adapter" ''
    printf '%s\n' "$TYPESAFE_API_KEY" "$@"
  '';
  fakePackage = pkgs.symlinkJoin {
    name = "fake-agent-steward";
    src = flake.inputs.agent-steward.packages.${system}.default.src;
    paths = [
      (pkgs.runCommand "fake-steward-recover-plugin" { } ''
        plugin="$out/share/agent-steward/herdr-plugins/agent-steward-recover"
        mkdir -p "$plugin"
        cp -f ${flake.inputs.agent-steward}/herdr-plugins/agent-steward-recover/herdr-plugin.toml "$plugin/herdr-plugin.toml"
        cp -f ${flake.inputs.agent-steward}/herdr-plugins/agent-steward-recover/run.sh "$plugin/run.sh"
        ln -s ${fakeAdapter}/bin/agent-steward-herdr-adapter "$plugin/agent-steward-herdr-adapter"
      '')
      (pkgs.writeShellScriptBin "agent-steward" "exit 0")
      fakeAdapter
    ];
  };
  testFlake = flake // {
    inputs = flake.inputs // {
      agent-steward = flake.inputs.agent-steward // {
        packages.${system} = {
          default = fakePackage;
        };
      };
    };
  };
  home =
    args:
    import ./agent-steward-home.nix (
      {
        flake = testFlake;
        inherit pkgs;
      }
      // args
    );
  enabled = home { };
  withHerdr = home { extra.home-manager.dev.coding-agents.herdr.enable = true; };
  withPackagedHerdr = home {
    inherit flake;
    extra.home-manager.dev.coding-agents.herdr.enable = true;
  };
  approvalEnabled = home {
    extra.home-manager.dev.coding-agents.agent-steward.autoApprove = true;
  };
  approvalDisabled = home {
    extra.home-manager.dev.coding-agents.agent-steward.autoApprove = false;
  };
  approvalMissing = home {
    extra.home-manager.dev.coding-agents.agent-steward.settings = lib.mkForce { };
  };
  passthrough = home {
    extra.home-manager.dev.coding-agents.agent-steward.settings.auto_approve = true;
  };
  approvalJson =
    c:
    c.xdg.configFile."herdr/plugins/config/agent-steward-recover/targets.json".source
      or (jsonFormat.generate "missing-targets.json" { });
  withWaybar = home {
    extra.programs.waybar = {
      enable = pkgs.stdenv.hostPlatform.isLinux;
      settings.top.modules-right = [ "network" ];
    };
  };
  agyOnlyWithWaybar = home {
    extra = {
      programs.waybar.enable = pkgs.stdenv.hostPlatform.isLinux;
      home-manager.dev.coding-agents.agent-steward.settings.quota_buckets = [
        { bucket = "antigravity"; }
      ];
    };
  };
  nativeCodexWithWaybar = home {
    extra = {
      programs.waybar.enable = pkgs.stdenv.hostPlatform.isLinux;
      home-manager.dev.coding-agents.agent-steward.settings.quota_buckets = [
        {
          bucket = "codex";
          auth_source = "codex";
        }
        {
          bucket = "codex";
          auth_source = "pi";
        }
      ];
    };
  };
  disabledWithWaybar = home {
    extra = {
      programs.waybar.enable = pkgs.stdenv.hostPlatform.isLinux;
      home-manager.dev.coding-agents.agent-steward.enable = false;
    };
  };
  disabledWithHerdr = home {
    extra.home-manager.dev.coding-agents = {
      herdr.enable = true;
      agent-steward.enable = false;
    };
  };
  changed = home {
    extra.home-manager.dev.coding-agents.agent-steward.settings = {
      thresholds.risky = 0.7;
      quota_buckets = [ { bucket = "xai"; } ];
    };
  };
  partial = home {
    extra.home-manager.dev.coding-agents.agent-steward.settings.thresholds.risky = 0.8;
  };
  xaiWithWaybar = home {
    extra = {
      programs.waybar.enable = pkgs.stdenv.hostPlatform.isLinux;
      home-manager.dev.coding-agents.agent-steward.settings.quota_buckets = [ { bucket = "xai"; } ];
    };
  };
  poisonFlake = testFlake // {
    inputs = testFlake.inputs // {
      agent-steward = throw "disabled steward forced its source/package";
    };
  };
  disabled = home {
    flake = poisonFlake;
    secretPath = throw "disabled steward forced its secret path";
    extra.home-manager.dev.coding-agents.agent-steward = {
      enable = false;
      settings = throw "disabled steward generated its settings";
    };
  };
  parentDisabled = home { extra.home-manager.dev.coding-agents.enable = false; };
  sopsDisabledModule = import ../modules/home-manager/dev/coding-agents/agent-steward/default.nix {
    inherit pkgs;
    flake = testFlake;
    inherit (pkgs) lib;
    config = {
      home-manager.dev.coding-agents = {
        enable = true;
        herdr.enable = false;
        agent-steward = {
          enable = true;
          settings = inventory;
        };
      };
      home-manager.sops.enable = false;
      sops.secrets.typesafe_api_key.path = "synthetic secret.key";
    };
  };
  wrappers =
    config: lib.filter (p: p == fakePackage || lib.getName p == "agent-steward") config.home.packages;
  defaultJson = enabled.xdg.configFile."agent-steward/config.json".source;
  overrideJson = changed.xdg.configFile."agent-steward/config.json".source;
  partialJson = partial.xdg.configFile."agent-steward/config.json".source;
  absent =
    c:
    wrappers c == [ ]
    && !(c.home.shellAliases ? stw)
    && !(c.home-manager.dev.coding-agents.skills ? agent-steward)
    && !(c.sops.secrets ? typesafe_api_key);
in
assert
  !pkgs.stdenv.hostPlatform.isLinux
  || (
    (withWaybar.programs.waybar.settings.top.modules-right or [ ]) == [
      "custom/agent-steward-0"
      "custom/agent-steward-1"
      "network"
    ]
    && lib.all (name: withWaybar.programs.waybar.settings.top.${name}.return-type == "json") [
      "custom/agent-steward-0"
      "custom/agent-steward-1"
    ]
    &&
      agyOnlyWithWaybar.programs.waybar.settings.top.modules-right == [
        "custom/agent-steward-0"
      ]
    && withWaybar.programs.waybar.style != null
  );
assert enabled.programs.waybar.settings == [ ];
assert disabledWithWaybar.programs.waybar.settings == [ ];
assert enabled.programs.waybar.style == null;
assert disabledWithWaybar.programs.waybar.style == null;
assert enabled.home-manager.dev.coding-agents.agent-steward.enable;
assert enabled.home-manager.dev.coding-agents.agent-steward.settings == inventory;
assert lib.length (wrappers enabled) == 1;
assert enabled.home.shellAliases.stw == "agent-steward";
assert !(lib.any (p: lib.getName p == "steward-spawn") enabled.home.packages);
assert enabled.home-manager.dev.coding-agents.herdr.plugins == [ ];
assert disabledWithHerdr.home-manager.dev.coding-agents.herdr.plugins == [ ];
assert lib.length withHerdr.home-manager.dev.coding-agents.herdr.plugins == 1;
assert lib.length withPackagedHerdr.home-manager.dev.coding-agents.herdr.plugins == 1;
assert enabled.xdg.configFile."agent-steward/config.json".source != null;
assert
  enabled.home-manager.dev.coding-agents.skills.agent-steward
  == flake.inputs.agent-steward + "/skills/agent-steward";
assert !(enabled.sops.secrets ? typesafe_api_key);
assert lib.head (wrappers enabled) == fakePackage;
assert !(enabled.home.sessionVariables ? TYPESAFE_API_KEY_FILE);
assert !(enabled.home.sessionVariables ? AGENT_STEWARD_HERDR_ADAPTER);
assert !(enabled.home.sessionVariables ? TYPESAFE_API_KEY);
assert
  !pkgs.stdenv.hostPlatform.isLinux
  || (
    enabled.systemd.user.timers ? agent-steward-quota-refresh
    && enabled.systemd.user.services ? agent-steward-quota-refresh
  );
assert !(disabled.systemd.user.timers or { } ? agent-steward-quota-refresh);
assert absent disabled && absent parentDisabled;
assert !(disabled.xdg.configFile ? "herdr/plugins/config/agent-steward-recover/targets.json");
assert lib.all (a: a.assertion) (sopsDisabledModule.config.content.assertions or [ ]);
assert builtins.readFile ../modules/home-manager/dev/coding-agents/pi/default.nix != "";
pkgs.runCommand "agent-steward-module-check"
  {
    nativeBuildInputs = [
      pkgs.nodejs
      pkgs.python3
    ];
    waybarStyle = pkgs.writeText "agent-steward-waybar.css" (
      if withWaybar.programs.waybar.style == null then "" else withWaybar.programs.waybar.style
    );
    waybarCommands = pkgs.writeText "agent-steward-waybar-commands.json" (
      builtins.toJSON (
        lib.listToAttrs (
          lib.imap0
            (
              index: pool:
              lib.nameValuePair pool.bucket (
                if pkgs.stdenv.hostPlatform.isLinux then
                  withWaybar.programs.waybar.settings.top."custom/agent-steward-${toString index}".exec
                else
                  "${pkgs.python3}/bin/python3 ${../modules/home-manager/dev/coding-agents/agent-steward/waybar.py} ${pool.bucket} ${pool.pool} ${lib.escapeShellArg pool.label} ${pool.tool}"
              )
            )
            [
              {
                label = "Codex";
                bucket = "codex";
                pool = "primary";
                tool = "codex";
              }
              {
                label = "Gemini";
                bucket = "antigravity";
                pool = "gemini";
                tool = "agy";
              }
            ]
        )
        // {
          pi_codex =
            if pkgs.stdenv.hostPlatform.isLinux then
              nativeCodexWithWaybar.programs.waybar.settings.top."custom/agent-steward-1".exec
            else
              "${pkgs.python3}/bin/python3 ${../modules/home-manager/dev/coding-agents/agent-steward/waybar.py} pi_codex primary 'Codex' pi";
          pi_xai =
            if pkgs.stdenv.hostPlatform.isLinux then
              xaiWithWaybar.programs.waybar.settings.top."custom/agent-steward-0".exec
            else
              "${pkgs.python3}/bin/python3 ${../modules/home-manager/dev/coding-agents/agent-steward/waybar.py} pi_xai primary xAI pi";
        }
      )
    );
    fixture = pkgs.writeText "agent-steward-module-fixture.json" (
      builtins.toJSON {
        inherit system;
        upstreamRecover = flake.inputs.agent-steward + "/herdr-plugins/agent-steward-recover";
        packagedRecover = "${fakePackage}/share/agent-steward/herdr-plugins/agent-steward-recover";
        stopPlugin = toString (lib.head withHerdr.home-manager.dev.coding-agents.herdr.plugins);
        realStopPlugin = toString (lib.head withPackagedHerdr.home-manager.dev.coding-agents.herdr.plugins);
        realPackagedRecover = "${stewardPackages.default}/share/agent-steward/herdr-plugins/agent-steward-recover";
        packagedContracts = "${stewardPackages.default}/lib/agent-steward/dist/src/contracts.js";
        packagedConfig = toString withPackagedHerdr.xdg.configFile."agent-steward/config.json".source;
        legacySchema = stewardPackages ? steward-spawn;
        approvalEnabledJson = toString (approvalJson approvalEnabled);
        approvalDisabledJson = toString (approvalJson approvalDisabled);
        approvalMissingJson = toString (approvalJson approvalMissing);
        approvalEnabledCliJson = toString approvalEnabled.xdg.configFile."agent-steward/config.json".source;
        passthroughJson = toString passthrough.xdg.configFile."agent-steward/config.json".source;
        passthroughApprovalJson = toString (approvalJson passthrough);
        defaultJson = toString defaultJson;
        overrideJson = toString overrideJson;
        partialJson = toString partialJson;
        defaultWrapper = "${lib.head (wrappers enabled)}/bin/agent-steward";
        overrideWrapper = "${lib.head (wrappers changed)}/bin/agent-steward";
        piModule = builtins.readFile ../modules/home-manager/dev/coding-agents/pi/default.nix;
        stewardModule = builtins.readFile ../modules/home-manager/dev/coding-agents/agent-steward/default.nix;
        defaultModule = builtins.readFile ../modules/home-manager/dev/coding-agents/default.nix;
        newModule = builtins.pathExists ../modules/home-manager/dev/coding-agents/agent-steward/default.nix;
        newConfig = builtins.pathExists ../modules/home-manager/dev/coding-agents/agent-steward/config.nix;
        newWrapper = builtins.pathExists ../modules/home-manager/dev/coding-agents/agent-steward/wrapper.nix;
        oldModule = builtins.pathExists ../modules/home-manager/dev/coding-agents/agent-steward.nix;
        oldConfig = builtins.pathExists ../configs/agent-steward.nix;
        oldWrapper = builtins.pathExists ../modules/home-manager/dev/coding-agents/scripts/agent-steward.nix;
        sopsModule = builtins.readFile ../modules/home-manager/sops.nix;
      }
    );
  }
  ''
    node ${./agent-steward-module.mjs} "$fixture"
    python3 ${./agent-steward-waybar.test.py} "$waybarCommands" \
      ${lib.getLib pkgs.pango}/lib/libpango-1.0${pkgs.stdenv.hostPlatform.extensions.sharedLibrary}
    ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
      mkdir -p "$TMPDIR/gtk-cache"
      XDG_CACHE_HOME="$TMPDIR/gtk-cache" ${pkgs.xvfb-run}/bin/xvfb-run -a python3 ${./agent-steward-waybar-css.test.py} \
        "$waybarStyle" ${lib.getLib pkgs.gtk3}/lib/libgtk-3.so
    ''}
    touch "$out"
  ''
