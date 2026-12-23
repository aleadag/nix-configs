{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home-manager.desktop.wps;
in
{
  options.home-manager.desktop.wps = {
    enable = lib.mkEnableOption "WPS Office config";
  };

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      wpsoffice-cn-fcitx
      corefonts
      vista-fonts
      wqy_zenhei
      wqy_microhei
    ];
  };
}
