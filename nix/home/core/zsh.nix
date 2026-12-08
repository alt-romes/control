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

          # Build and launch the fukusuke Linux microVM.
          #
          # The build runs in the FOREGROUND so its (often long and
          # error-prone) nix output is visible -- if evaluation or the build
          # fails, you see exactly why and we bail out instead of hanging.
          # Only the actual VM run is sent to a Rex split (or a detached
          # tmux window outside Rex); since the runner is already built by then,
          # `nix run` starts instantly. In Rex, the VM becomes the host fukusuke.
          run-linux-vm() {
            local flake='/Users/romes/control/.?submodules=1#fukusuke-vm'
            local ip_file=/Users/romes/control/vms/fukusuke/ip

            local prev_mtime=0
            [ -e "$ip_file" ] && prev_mtime=$(stat -f %m "$ip_file")

            echo "==> Building VM runner (nix output below)..."
            if ! nom build "$flake" --no-link; then
              echo "==> VM build FAILED -- see the nix output above." >&2
              return 1
            fi

            local console='tmux attach -t microvm'
            if [ -n "$REX_BIN_DIR" ]; then
              echo "==> Build OK. Launching VM in a Rex split..."
              "$REX_BIN_DIR/rex" run --split=right --focus=false --label fukusuke-vm -- nix run "$flake" >/dev/null || return 1
              console='the fukusuke-vm Rex block'
            else
              echo "==> Build OK. Launching VM in tmux session 'microvm'..."
              ${pkgs.tmux}/bin/tmux new -s microvm -d 2>/dev/null
              ${pkgs.tmux}/bin/tmux new-window -t microvm: -n vm-console "exec nix run '$flake'"
              echo "    Attach to the console with: $console"
            fi

            echo "==> Waiting for VM to update IP at $ip_file..."
            local waited=0
            while true; do
              if [ -e "$ip_file" ]; then
                local mtime=$(stat -f %m "$ip_file")
                [ "$mtime" -gt "$prev_mtime" ] && break
              fi
              sleep 0.2
              waited=$((waited + 1))
              if [ "$waited" -ge 600 ]; then
                echo "==> Timed out (120s) waiting for the VM IP." >&2
                echo "    The VM likely failed to boot -- inspect the console:" >&2
                echo "      $console" >&2
                return 1
              fi
            done

            local ip=$(cat "$ip_file")
            if [ -n "$REX_BIN_DIR" ]; then
              local rex="$REX_BIN_DIR/rex"
              "$rex" hosts edit fukusuke --endpoint "ssh://romes@$ip" 2>/dev/null \
                || "$rex" hosts add fukusuke "ssh://romes@$ip" || return 1
              echo "==> VM is up, as the Rex host fukusuke (ssh://romes@$ip)."
            fi
            echo "==> Connect with agent forwarding (-A):"
            echo "  ssh -A $ip"
          }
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

      # The microVM (see run-linux-vm) regenerates its ssh host keys on every
      # boot, and vfkit's NAT reuses the same addresses across boots.
      programs.ssh.settings = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        # builtin subnet for virtualization on macOS
        "192.168.64.*" = {
          StrictHostKeyChecking = "no";
          UserKnownHostsFile = "/dev/null";
          LogLevel = "ERROR";
        };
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
