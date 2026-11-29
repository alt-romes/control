{ inputs, ... }:
{
  flake.nixvimModules.pdf = { config, lib, pkgs, ... }:
    let
      cfg = config.plugins.pdf;
    in
    {
      options.plugins.pdf = {
        enable = lib.mkEnableOption "pdf.nvim";
        settings = lib.mkOption {
          type = lib.types.attrsOf lib.types.anything;
          default = { };
          description = "Options passed to `require('pdf').setup`.";
        };
      };

      config = lib.mkIf cfg.enable {
        plugins.pdf.settings = {
          python = lib.mkDefault "${pkgs.python3.withPackages (ps: [ ps.pymupdf ])}/bin/python3";
          synctex.cmd = lib.mkDefault (lib.getExe' pkgs.texlivePackages.synctex "synctex");
        };

        extraPlugins = [
          (pkgs.vimUtils.buildVimPlugin {
            name = "pdf.nvim";
            src = inputs.pdf-nvim;
            doCheck = false;
          })
        ];

        extraConfigLua = "require('pdf').setup(${lib.nixvim.toLuaObject cfg.settings})";
      };
    };
}
