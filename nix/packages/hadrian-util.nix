{ inputs, ... }:
{
  perSystem = { pkgs, system, ... }: {
    packages.hadrian-util = with pkgs.haskell.lib;
      justStaticExecutables (doJailbreak inputs.hadrian-util.packages.${system}.default);
  };
}
