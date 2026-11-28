{
  perSystem = { pkgs, lib, self', ... }: {
    # :Control, the control-events dashboard edited in nvim buffers with
    # vlens.nvim, following its WebSocket with websocat.
    packages.control-dashboard-nvim = pkgs.vimUtils.buildVimPlugin {
      pname = "control-dashboard-nvim";
      version = "0.1.0";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [ ./lua ./plugin ];
      };
      dependencies = [ self'.packages.vlens-nvim ];
      postPatch = ''
        substituteInPlace lua/control/dashboard.lua \
          --replace-fail "'curl', 'websocat'" "'${lib.getExe pkgs.curl}', '${lib.getExe pkgs.websocat}'"
      '';
    };
  };
}
