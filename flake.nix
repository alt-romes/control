{
  description = "Core Control System";

  inputs = {
    # Structural deps
    nixpkgs.url      = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url  = "github:hercules-ci/flake-parts";
    import-tree.url  = "github:vic/import-tree";
    nix-darwin.url   = "github:LnL7/nix-darwin";
    home-manager.url = "github:nix-community/home-manager";
    nixvim.url       = "github:nix-community/nixvim";

    # More deps
    control-events.url  = "github:alt-romes/control-events";
    microvm.url         = "github:microvm-nix/microvm.nix";
    agenix.url          = "github:ryantm/agenix";
    kimai-client.url    = "git+ssh://git@gitlab.well-typed.com/well-typed/kimai-client.git";
      # ^ When this doesn't work directly and asks for password,
      # `nix flake update kimai-client` manually fixes it
    hadrian-util.url    = "git+https://gitlab.haskell.org/bgamari/hadrian-util";
    mercury-cli.url     = "github:MercuryTechnologies/mercury-cli";
    activobank-hs.url   = "github:alt-romes/activobank-hs";
    activobank-hs.flake = false;
    mercurybank-hs.url  = "git+ssh://git@github.com/alt-romes/mercurybank-hs";
    mercurybank-hs.flake = false;
    invoicexpress-hs.url = "github:alt-romes/invoicexpress-hs";
    invoicexpress-hs.flake = false;
    cob-hs.url          = "github:alt-romes/cob-hs";
    cob-hs.flake        = false;
    kanjideck-fulfillment.url   = "git+ssh://git@github.com/alt-romes/kanjideck-fulfillment";
    kanjideck-fulfillment.flake = false;
    codex-cli-nix.url   = "github:sadjow/codex-cli-nix";
    claude-code-nix.url = "github:sadjow/claude-code-nix";
    nix-doom-emacs-unstraightened.url = "github:marienz/nix-doom-emacs-unstraightened";
    cob-cli.url         = "github:alt-romes/cob-cli";
    supvan-cups.url     = "github:heeen/supvan-cups";
    supvan-cups.flake   = false;
    janestreet-agent-skills.url   = "github:janestreet/agent_skills";
    janestreet-agent-skills.flake = false;
    fetch-gitlab.url    = "github:AndreasPK/fetch-gitlab";
    fetch-gitlab.flake  = false;
    vlens-nvim.url      = "git+ssh://git@github.com/alt-romes/vlens.nvim";
    satisago.url        = "git+ssh://git@github.com/alt-romes/satisago.system";
    pdf-nvim.url        = "github:ajccosta/pdf.nvim";
    pdf-nvim.flake      = false;
    rex.url             = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";

    # Follow nixpkgs
    nix-darwin.inputs.nixpkgs.follows      = "nixpkgs";
    home-manager.inputs.nixpkgs.follows    = "nixpkgs";
    nixvim.inputs.nixpkgs.follows          = "nixpkgs";
    microvm.inputs.nixpkgs.follows         = "nixpkgs";
    agenix.inputs.nixpkgs.follows          = "nixpkgs";
    kimai-client.inputs.nixpkgs.follows    = "nixpkgs";
    hadrian-util.inputs.nixpkgs.follows    = "nixpkgs";
    mercury-cli.inputs.nixpkgs.follows     = "nixpkgs";
    codex-cli-nix.inputs.nixpkgs.follows   = "nixpkgs";
    claude-code-nix.inputs.nixpkgs.follows = "nixpkgs";
    nix-doom-emacs-unstraightened.inputs.nixpkgs.follows = "nixpkgs";
    cob-cli.inputs.nixpkgs.follows         = "nixpkgs";
    control-events.inputs.nixpkgs.follows  = "nixpkgs";
    vlens-nvim.inputs.nixpkgs.follows      = "nixpkgs";
    satisago.inputs.nixpkgs.follows        = "nixpkgs";
    rex.inputs.nixpkgs.follows             = "nixpkgs";

    # Follow flake-utils (we don't use it, flake-parts is much better, but many deps do)
    flake-utils.url = "github:numtide/flake-utils";
    codex-cli-nix.inputs.flake-utils.follows   = "flake-utils";
    mercury-cli.inputs.flake-utils.follows     = "flake-utils";
    hadrian-util.inputs.flake-utils.follows    = "flake-utils";

    # Follow flake-parts
    nixvim.inputs.flake-parts.follows       = "flake-parts";
    kimai-client.inputs.flake-parts.follows = "flake-parts";
    cob-cli.inputs.flake-parts.follows      = "flake-parts";
    control-events.inputs.flake-parts.follows = "flake-parts";
    control-events.inputs.import-tree.follows = "import-tree";
    satisago.inputs.flake-parts.follows = "flake-parts";
    satisago.inputs.import-tree.follows = "import-tree";

    # Follow vlens-nvim
    satisago.inputs.vlens-nvim.follows = "vlens-nvim";

    # Follow systems (many deps pull it in independently)
    systems.url = "github:nix-systems/default";
    flake-utils.inputs.systems.follows                        = "systems";
    nixvim.inputs.systems.follows                             = "systems";
    claude-code-nix.inputs.systems.follows                    = "systems";

    # Collapse nixpkgs-lib into nixpkgs (flake-parts only needs lib)
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; }
    {
      imports = [
        (inputs.import-tree [./nix ./finances/nix])
      ];

      # Flake-wide constants shared with every module as an extra module arg.
      _module.args = {
        # Default GHC across the flake.
        ghcVersion = "ghc914";
      };
    };
}
