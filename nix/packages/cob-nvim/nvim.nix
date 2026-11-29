{
  perSystem = { pkgs, lib, self', ... }: {
    # :Cob <definition id>, a RecordM definition's fields edited in nvim
    # buffers with vlens.nvim, through the cobsh on the PATH (or g:cobsh).
    packages.cob-nvim = pkgs.vimUtils.buildVimPlugin {
      pname = "cob-nvim";
      version = "0.1.0";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [ ./lua ./plugin ];
      };
      dependencies = [ self'.packages.vlens-nvim ];
    };
  };
}
