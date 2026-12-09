{ ghcVersion, ... }:
{
  flake.homeModules.zsh = { config, lib, pkgs, ... }:
    {
      programs.zsh = {
        enable = true; # will use the same zsh as the one in nixpkgs shared with nix-darwin
        enableCompletion = true;
        syntaxHighlighting.enable = true;
        autosuggestion.enable = true;

        initContent = lib.mkMerge [
        (lib.mkOrder 500 ''
          if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
            source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
          fi
        '')
        ''
          # Force emacs keymap. Otherwise, when $EDITOR contains "vi" (e.g. "vim"
          # as set system-wide on the fukusuke VM), zsh picks the vi keymap and
          # ^A/^E etc. end up bound to self-insert.
          bindkey -e

          # Delete words like bash (up to slash)
          # Very important to usefully do Alt+backspace and friends.
          autoload -U select-word-style
          select-word-style bash

          source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/config/p10k-lean-8colors.zsh
          source ${./p10k.zsh}
        ''
        ];

        plugins = [
          {
            name = "powerlevel10k";
            src = pkgs.zsh-powerlevel10k;
            file = "share/zsh-powerlevel10k/powerlevel10k.zsh-theme";
          }
        ];
      };

      # Also configure bash so aliases are available in bash-based shells
      # (notably `nix-shell`, whose generated rcfile sources ~/.bashrc).
      programs.bash = {
        enable = true;
        enableCompletion = true;
      };

      # Shell-agnostic aliases: home-manager emits these into every enabled
      # shell (zsh AND bash), so a single definition works in `nix-shell` too.
      home.shellAliases = {
        g = "git";

        ".." = "cd ../";
        "..." = "cd ../..";

        mv = "mv -i";
        cp = "cp -i";
        ls = "eza";

        httpserver = "nix-shell -p python3 --run 'python -m http.server 25565'";

        # prefer nix-output-monitor
        nix-shell = "nom-shell";
        nix-build = "nom-build";

        ghc-shell = "nix-shell -p haskell.compiler.${ghcVersion} haskellPackages.alex haskellPackages.happy autoconf automake python3 gmp zlib ncurses";
      };
    };
}
