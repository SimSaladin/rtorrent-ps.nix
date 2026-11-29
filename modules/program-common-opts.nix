{ lib
, pkgs
, config
, ...
}:

let
  inherit (lib) types;
  programCfg = config.programs.rtorrent-ps;
  serviceCfg = config.services.rtorrent-ps;
in

{
  options = {
    programs.rtorrent-ps = {
      enable = lib.mkEnableOption "rTorrent-PS";

      package = lib.mkPackageOption pkgs "rtorrent-ps" { };

      finalPackage = lib.mkOption {
        type = types.package;
        visible = false;
        readOnly = true;
        description = "The final rtorrent-ps package (read-only).";
      };

      baseDir = lib.mkOption {
        type = types.nullOr types.str;
        default = null;
        description = ''
          The rTorrent base directory to use.
          Defaults to `~/.rtorrent` (when `null`).
        '';
      };

      workDir = lib.mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Override RT_DOWNLOAD_PATH
        '';
      };

      settings = lib.mkOption {
        type = types.submodule [
          { config._module.args.pkgs = pkgs; }
          { config._module.args.package = programCfg.package; }
          ./rtorrent-options.nix
        ];
        default = { };
        description = ''
          Additional rtorrent.rc settings.
          Custom settings are written to `{baseDir}/_rtlocal.rc` when using
          the home-manager module.
        '';
      };
    };
  };

  config.programs.rtorrent-ps = {
    # could just set RT_HOME in the session env
    finalPackage = programCfg.package.override (
      lib.optionalAttrs (!isNull programCfg.baseDir)
        {
          RT_HOME = programCfg.baseDir;
        }
      // lib.optionalAttrs (!isNull programCfg.workDir) {
        RT_DOWNLOAD_PATH = programCfg.workDir;
      }
      // lib.optionalAttrs (!isNull serviceCfg.scgiLocal && serviceCfg.enable) {
        RT_SOCKET = serviceCfg.scgiLocal;
      }
      // lib.optionalAttrs (!isNull programCfg.settings.pyroscope."config.ini") {
        pyroscopeConfig = programCfg.settings.pyroscope."config.ini";
      }
    );
  };
}
