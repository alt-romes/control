{ ... }:
{
  perSystem = { pkgs, ... }: {
    packages.kanjideck-ranks = pkgs.haskell.lib.justStaticExecutables
      (pkgs.haskellPackages.callCabal2nix "kanjideck-ranks" ./. { });
  };
}
