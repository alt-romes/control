{ inputs, ... }:
{
  perSystem = { pkgs, system, ... }: {
    packages.kanjideck-fulfillment =
    let
      hpkgs = pkgs.haskellPackages.override {
        overrides = self: super: {
          cob = self.callCabal2nix "cob" inputs.cob-hs { };
          control-events = inputs.control-events.packages.${system}.default;
        };
      };
    in pkgs.haskell.lib.dontCheck (hpkgs.callCabal2nix "kanjideck-fulfillment" inputs.kanjideck-fulfillment { });
  };
}
