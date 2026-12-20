{ ... }:
{
  perSystem = { lib, pkgs, ... }: {
    packages.satisago-tech-tree = pkgs.haskell.lib.justStaticExecutables
      (pkgs.haskellPackages.callCabal2nix "satisago-tech-tree" (lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [ ./Main.hs ./satisago-tech-tree.cabal ];
      }) { });
  };
}
