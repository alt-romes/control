{ inputs, ... }:
{
  perSystem = { pkgs, system, ... }: {
    # Edit RecordM definitions, also used by cob-nvim
    packages.cobsh =
    let
      hpkgs = pkgs.haskellPackages.override {
        overrides = self: super: {
          control-events = inputs.control-events.packages.${system}.default;
        };
      };
    in with pkgs.haskell.lib; justStaticExecutables (dontCheck (setBuildTarget (hpkgs.callCabal2nix "cob" inputs.cob-hs { }) "exe:cobsh"));
  };
}
