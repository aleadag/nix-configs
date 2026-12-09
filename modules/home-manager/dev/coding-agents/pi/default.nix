{
  config,
  lib,
  libEx,
  pkgs,
  ...
}:

let
  agentsCfg = config.home-manager.dev.coding-agents;
  cfg = agentsCfg.pi-coding-agent;
  piCfg = config.programs.pi-coding-agent;

  pluginSkills = lib.concatMapAttrs (
    _: plugin:
    lib.optionalAttrs (builtins.pathExists (plugin + "/skills")) (libEx.loadSkills (plugin + "/skills"))
  ) agentsCfg.plugins;
in
{
  options.home-manager.dev.coding-agents.pi-coding-agent = {
    enable = lib.mkEnableOption "Pi Coding Agent" // {
      default = agentsCfg.enable;
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.home-manager.sops.enable;
        message = "Pi DeepSeek integration requires home-manager.sops.enable.";
      }
    ];

    sops.secrets.deepseek_api_key = {
      key = "deepseek_api_key";
      mode = "0600";
    };

    home = {
      file =
        lib.mapAttrs' (
          name: source:
          lib.nameValuePair "${piCfg.configDir}/skills/${name}" {
            inherit source;
          }
        ) (pluginSkills // agentsCfg.skills)
        // lib.optionalAttrs agentsCfg.herdr.enable {
          "${piCfg.configDir}/skills/subagents".source = ./skills/subagents;
        };

      sessionVariables.PI_SKIP_VERSION_CHECK = "1";
    };

    programs.pi-coding-agent = {
      enable = true;
      package = pkgs.llm-agents.pi;
      inherit (agentsCfg) context;
      models.providers = {
        deepseek = {
          baseUrl = "https://api.deepseek.com";
          api = "openai-completions";
          apiKey = "!${pkgs.coreutils}/bin/cat ${lib.escapeShellArg config.sops.secrets.deepseek_api_key.path}";
          compat = {
            requiresReasoningContentOnAssistantMessages = true;
            thinkingFormat = "deepseek";
            reasoningEffortMap = {
              minimal = "high";
              low = "high";
              medium = "high";
              high = "high";
              xhigh = "max";
            };
          };
          models = [
            {
              id = "deepseek-v4-pro";
              name = "DeepSeek V4 Pro";
              contextWindow = 1000000;
              maxTokens = 384000;
              input = [ "text" ];
              reasoning = true;
              cost = {
                input = 1.74;
                output = 3.48;
                cacheRead = 0.145;
                cacheWrite = 0;
              };
            }
            {
              id = "deepseek-v4-flash";
              name = "DeepSeek V4 Flash";
              contextWindow = 1000000;
              maxTokens = 384000;
              input = [ "text" ];
              reasoning = true;
              cost = {
                input = 0.14;
                output = 0.28;
                cacheRead = 0.028;
                cacheWrite = 0;
              };
            }
          ];
        };
        strata = {
          baseUrl = "http://${agentsCfg.strataHost}:${toString agentsCfg.strataPort}/v1";
          api = "openai-completions";
          apiKey = "strata";
          compat = {
            maxTokensField = "max_tokens";
            thinkingFormat = "qwen-chat-template";
          };
          models = [
            {
              id = agentsCfg.strataModel;
              name = "Strata Coder IQ1_M (RTX 5090)";
              contextWindow = agentsCfg.strataContextTokens;
              maxTokens = 32768;
              input = [
                "text"
                "image"
              ];
              reasoning = true;
              cost = {
                input = 0;
                output = 0;
                cacheRead = 0;
                cacheWrite = 0;
              };
            }
          ];
        };
        t2t = {
          baseUrl = "http://localhost:8899/v1";
          api = "openai-responses";
          apiKey = "local-router";
          models = [
            {
              id = "ticos/auto";
              name = "Ticos Auto";
              contextWindow = 272000;
              maxTokens = 8192;
              input = [
                "text"
                "image"
              ];
            }
          ];
        };
      };
      settings = {
        defaultProvider = "strata";
        defaultModel = agentsCfg.strataModel;
        defaultThinkingLevel = "high";
        defaultTools = [ "+codemode" ];
        enableAnalytics = false;
        enableInstallTelemetry = false;
        enabledModels = [
          "deepseek/deepseek-v4-*"
          "gpt-6*"
          "t2t/ticos/auto"
          "strata/${agentsCfg.strataModel}"
        ];
        compaction.modelOverrides = {
          "strata/${agentsCfg.strataModel}" = {
            reserveTokens = 65536;
          };
        };
        packages = lib.mapAttrsToList (_: source: {
          source = "${source}";
          skills = [ ];
        }) agentsCfg.plugins;
      };
    };
  };
}
