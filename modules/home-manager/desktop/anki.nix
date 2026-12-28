{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home-manager.desktop.anki;
  ankiMcpPythonDeps = pkgs.python3.withPackages (
    ps: with ps; [
      anyio
      httpx
      # Upstream pins `mcp<2` (v2 is a breaking rewrite, stable 2026-07-28);
      # default `mcp` is 2.x, but nixpkgs maintains `mcp_1` (v1.29.0) for
      # old-major consumers — use it instead of a local build.
      mcp_1
      packaging
      pydantic
      pydantic-settings
      starlette
      uvicorn
      websockets
    ]
  );
  ankiMcpServer = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "anki-mcp-server";
    version = "0.42.0";
    src = pkgs.fetchFromGitHub {
      owner = "ankimcp";
      repo = "anki-mcp-server-addon";
      rev = "v${finalAttrs.version}";
      hash = "sha256-VTUq/ttcv3ngna+3aKmoxVHZgSIAuXKMjpOKcY9vDMA=";
    };
    sourceRoot = "${finalAttrs.src.name}/anki_mcp_server";
    # Since 0.41.x upstream stopped shipping vendor/ in-tree (package.sh
    # vendors wheels at release time) and its dependency_loader downloads
    # native deps (pydantic_core, rpds) at runtime unless importable. The
    # nixpkgs env symlinks below make every required import resolvable from
    # vendor/shared, so the loader short-circuits with no network access.
    postFixup = ''
      addonDir="$out/share/anki/addons/anki-mcp-server"

      rm -rf "$addonDir/vendor/shared"
      mkdir -p "$addonDir/vendor/shared"
      for entry in ${ankiMcpPythonDeps}/${pkgs.python3.sitePackages}/*; do
        ln -s "$entry" "$addonDir/vendor/shared/"
      done

      rm -rf "$addonDir/_cache"
    '';
  });
in
{
  options.home-manager.desktop.anki.enable = lib.mkEnableOption "Anki config" // {
    default = config.home-manager.desktop.enable;
  };

  config = lib.mkIf cfg.enable {
    programs.anki = {
      enable = true;
      # nixpkgs-unstable's orjson is an alias shim that depends on meteorjson,
      # but anki's pythonDeps (which feed its offline uv wheel dir) omit
      # meteorjson, so anki cannot resolve its build requirements there. Upstream
      # nixpkgs master fixes this and nixos-unstable will carry it; until then,
      # the nixos-26.11 channel has the same anki 26.11 with the real orjson.
      package = pkgs.stable.anki;
      addons = [
        ankiMcpServer
      ];
      profiles."Alexander" = {
        default = true;
        sync = {
          username = "ylsdwang@gmail.com";
          syncMedia = true;
        };
      };
    };
  };
}
