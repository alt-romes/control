{
  perSystem = { pkgs, lib, self', ... }: {
    # :Mail [query], notmuch threads in nvim buffers edited with vlens.nvim,
    # through the notmuch on the PATH (or g:notmuch).
    packages.mail-nvim = pkgs.vimUtils.buildVimPlugin {
      pname = "mail-nvim";
      version = "0.1.0";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [ ./lua ./plugin ];
      };
      dependencies = [ self'.packages.vlens-nvim ];
    };
  };
}
