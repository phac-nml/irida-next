# Local W3C Nu HTML Checker (vnu), used by
# test/test_helpers/w3c_validation_helpers.rb so system tests don't need a
# separately managed vnu Docker container.
#
# A service like devenv's Postgres: `services.vnu.enable = false` drops the
# process (and its port reservation) entirely, so a git worktree sharing the
# main checkout's vnu doesn't clash with it under strict_ports.
{ pkgs, lib, config, ... }:

let
  cfg = config.services.vnu;
in
{
  options.services.vnu = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to run the local W3C Nu HTML Checker (vnu).";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 8888;
      description = "Port to allocate for vnu.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.validator-nu;
      defaultText = lib.literalExpression "pkgs.validator-nu";
      description = "The validator-nu package providing vnu.jar.";
    };
  };

  # Readiness uses devenv's automatic TCP check on the allocated port (vnu
  # only binds once its schemas are loaded).
  config = lib.mkIf cfg.enable {
    processes.vnu = {
      exec = "${lib.getExe' pkgs.jdk_headless "java"} -Dnu.validator.servlet.bind-address=127.0.0.1 -cp ${cfg.package}/share/java/vnu.jar nu.validator.servlet.Main ${toString config.processes.vnu.ports.http.value}";
      ports.http.allocate = cfg.port;
    };
  };
}
