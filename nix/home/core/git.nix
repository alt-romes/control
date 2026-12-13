{
  flake.homeModules.git = { config, lib, pkgs, ... }: {

    programs.git = {
      enable = true;
      signing.format = null; # use the builtin default
      signing.key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIKdREVP76ISSwCnKzqMCeaMwgETLtnKqWPF7ORZSReZ";
      signing.signByDefault = true;

      settings = {
        user.name = "Rodrigo Mesquita";
        user.email = "rodrigo.m.mesquita@gmail.com";

        gpg.format = "ssh";

        push.default = "current";
        pull.default = "origin";
        pull.rebase = true;
        rebase.autosquash = true;

        # Helps with stacked PRs by automatically updating branches that point
        # to commits that are being rebased.
        # See https://andrewlock.net/working-with-stacked-branches-in-git-is-easier-with-update-refs/
        rebase.updateRefs = true;

        log.graph = true;
        diff.colorMoved = "default";

        merge.conflictstyle = "zdiff3";
        rerere.enabled = true;

        commit.verbose = true; # show diff below message on "git commit"

        url."git@github.com:".insteadOf = "https://github.com";
        url."git@gitlab.com:".insteadOf = "https://gitlab.com";
        url."git@gitlab.haskell.org:".insteadOf = "https://gitlab.haskell.org";

        # Frequent workflow shortcuts
        alias.ap = "add -p";
        alias.cma = "commit --amend";
        alias.cm = "commit -m";
        alias.d = "diff";
        alias.ds = "diff --staged";
        alias.difft = "-c diff.external=difft diff";
        alias.showt = "-c diff.external=difft show --ext-diff";
        alias.hunk = "-c pager.diff=\"hunk pager\" diff";
        alias.pfwl = "push --force-with-lease";
        alias.s = "status";
        alias.rp = "restore -p";
        alias.rsp = "restore --staged -p";

        alias.fixup = "!git log -n 50 --pretty=format:'%h %s' --no-merges | fzf | cut -c -7 | xargs -o git commit --fixup";

        # Repository inspection commands adapted from:
        # https://piechowski.io/post/git-commands-before-reading-code/
        # What Changes the Most
        alias.churn = "!git log --format=format: --name-only --since=\"1 year ago\" | sort | uniq -c | sort -nr | head -20";
        # Who Built This
        alias.authors = "!git shortlog -sn --no-merges";
        # Where Do Bugs Cluster
        alias.bughotspots = "!git log -i -E --grep=\"fix|bug|broken\" --name-only --format='' | sort | uniq -c | sort -nr | head -20";
        # Is This Project Accelerating or Dying
        alias.velocity = "!git log --format='%ad' --date=format:'%Y-%m' | sort | uniq -c";
        # How Often Is the Team Firefighting
        alias.firefighting = "!git log --oneline --since=\"1 year ago\" | grep -iE 'revert|hotfix|emergency|rollback'";
      } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        "gpg \"ssh\"".program = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
      };

      # Global ignores
      ignores =
        [ ".DS_Store" "dist-newstyle/" "__pycache__" ".idea" ".vim/undofiles/%*"
          "*.orig" "*.swp" "*.class" "*.aux" "*.log" "*.out" "*.hi" "*.o" "tags" ];
    };

    programs.jujutsu = {
      enable = true;
      settings = {
        user = { inherit (config.programs.git.settings.user) name email; };
        signing = {
          behavior = "own";
          backend = "ssh";
          key = config.programs.git.signing.key;
        } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          backends.ssh.program = config.programs.git.settings."gpg \"ssh\"".program;
        };
        snapshot.auto-track = "none()";
      };
    };

    programs.difftastic.enable = true;

    programs.delta = {
      enable = true;
      enableGitIntegration = true;
    };

  };
}
