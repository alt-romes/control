# romes home configuration
{ self, inputs, ghcVersion, ... }:
{
  flake.homeModules.romes = { config, lib, pkgs, osConfig, ... }:
    let
      self-pkgs = self.packages.${pkgs.stdenv.hostPlatform.system};
      hs-comp = pkgs.haskell.compiler.${ghcVersion};
      hs-pkgs = pkgs.haskell.packages.${ghcVersion};

      # mattermost-api is broken in nixpkgs: crypton-connection 0.4 added a
      # TLS.Supported field to TLSSettingsSimple
      matterhorn = with pkgs.haskell.lib.compose; lib.lowPrio (dontCheck (doJailbreak
        (pkgs.haskellPackages.override {
          overrides = self: super: {
            mattermost-api = overrideCabal (o: {
              broken = false;
              libraryHaskellDepends = o.libraryHaskellDepends ++ [ self.data-default ];
              postPatch = (o.postPatch or "") + ''
                substituteInPlace mattermost-api.cabal \
                  --replace-fail ', crypton-connection' ', crypton-connection, data-default'
                substituteInPlace src/Network/Mattermost/Util.hs \
                  --replace-fail 'import           Data.Monoid ((<>))' 'import Data.Monoid ((<>)); import Data.Default (def)' \
                  --replace-fail 'TLSSettingsSimple (not requireTrustedCert) False False' 'TLSSettingsSimple (not requireTrustedCert) False False def'
              '';
            }) super.mattermost-api;
          };
        }).matterhorn));
    in
    {
      imports = [
        # Private
        self.homeModules.ssh
        self.homeModules.kimai

        # Core
        self.homeModules.vim
        inputs.satisago.homeModules.default
        self.homeModules.satisago-automations
        self.homeModules.git
        self.homeModules.zsh
        self.homeModules.rex

        # More
        self.homeModules.ghc
        self.homeModules.llm
        self.homeModules.emacs
        self.homeModules.email
        self.homeModules.colors
        self.homeModules.fonts
        self.homeModules.static_haskell
      ];

      # --------------------------------------------------------------------------------
      # My modules

      # style.colors.theme = "melange-light";
      style.colors.theme = "rose-pine-dawn";
      # style.colors.theme = "groovy-lambda";
      # style.colors.theme = "kanso-pearl";
      # Other options: see colors.nix

      # style.fonts.font = "martian-mono";
      # style.fonts.font = "fantasque-sans-mono";
      # style.fonts.font = "victor-mono";
      style.fonts.font = "menlo";
      # Other options: ioskeley, iosevka, maple-mono, jetbrains-mono,
      # fira-code, cascadia-code, victor-mono, hack, commit-mono, geist-mono,
      # zed-mono, departure-mono, monaspace-neon, monaspace-argon,
      # monaspace-krypton, monaspace-xenon, monaspace-radon, intel-one-mono,
      # recursive-mono, martian-mono, mononoki, fantasque-sans-mono, lilex, menlo

      # Enable kimai only when agenix secrets are available (skipped in VMs like fukusuke)
      programs.kimai.enable = osConfig ? age && osConfig.age.secrets ? kimai;

      programs.satisago = {
        enable = true;
        root = "${config.home.homeDirectory}/control/satisago";
        sync = lib.mkIf (osConfig ? age && osConfig.age.secrets ? taskwarrior-sync) {
          url = "https://tasks.mogbit.com";
          clientId = "4408f5f8-0d81-4693-b894-a0bd0348f875"; # allowed in mogbit's taskchampion.nix
          encryptionSecretFile = osConfig.age.secrets.taskwarrior-sync.path;
        };
      };
      programs.taskwarrior.colorTheme = "light-256";

      home.file.".fetch-gitlab/gitlab-token" = lib.mkIf (osConfig ? age && osConfig.age.secrets ? gitlab-haskell) {
        source = config.lib.file.mkOutOfStoreSymlink osConfig.age.secrets.gitlab-haskell.path;
      };

      xdg.configFile."hunk/config.toml".text = ''
        theme = "terminal"

        [keybindings]
        "hunk.review.stepDown" = ["down", "j", "ctrl+e"]
        "hunk.review.stepUp" = ["up", "k", "ctrl+y"]
      '';

      xdg.configFile."matterhorn/config.ini" =lib.mkIf (osConfig ? age && osConfig.age.secrets ? wt-mattermost-token) {
        text = ''
          [mattermost]
          host: mattermost.well-typed.com
          team: well-typed
          user: rodrigo
          tokencmd: cat ${osConfig.age.secrets.wt-mattermost-token.path}
          activityNotifyCommand: ${pkgs.writeShellScript "matterhorn-notify" ''
            ${pkgs.terminal-notifier}/bin/terminal-notifier \
              -title "Mattermost: $2" \
              -message "$3" \
              -group matterhorn \
              -activate com.mitchellh.ghostty
          ''}

          [keybindings]
          focus-next-channel = M-Down
          focus-prev-channel = M-Up
        '';
      };

      haskell.env.STATIC_HASKELL_CABAL_OPTS = false; # cabal build $(echo $STATIC_HASKELL_CABAL_OPTS)

      # --------------------------------------------------------------------------------
      # Packages / programs

      home.packages = with pkgs; [
        ripgrep
        eza

        # Haskell
        hs-comp
        cabal-install
        haskell-language-server
        (haskell.lib.justStaticExecutables haskellPackages.fast-tags)
        haskellPackages.hoogle

        nix-output-monitor

        # nixos-rebuild # to deploy to remote nixos machines directly
        nixos-rebuild-ng # better version?

        gh glab # github/gitlab cli
        self-pkgs.fetch-gitlab sqlite # local sqlite store of GHC issues/MRs
        self-pkgs.prof-diff-test # differential GHC compiler flamegraphs across two trees
        self-pkgs.speedscope # open profiles in the speedscope flamegraph viewer: speedscope <file>
        self-pkgs.cobsh # edit RecordM definitions, also in nvim with :Cob <id>

        mosh
        taskwarrior-tui

        # imhex

        # For (building) GHC
        alex happy autoconf automake

        (python3.withPackages(ps: [ps.jupyter])) # required by GHC and org +jupyter

        # Make this available by default
        pkgs.pkg-config
        pkgs.zlib pkgs.zlib.dev
        pkgs.gmp pkgs.gmp.dev
        pkgs.ncurses pkgs.ncurses.dev

        # Fonts
        nerd-fonts.symbols-only # emacs uses it

        # Other
        inputs.cob-cli.packages.${pkgs.stdenv.hostPlatform.system}.default
        pkgs.programmer-calculator
        pkgs.tree
        pkgs.cloc
        pkgs.fd
        pkgs.hunk # review diffs, also with agents: hunk diff --watch
        pkgs.bat
        pkgs.haskellPackages.pretty-show # ppsh
        matterhorn # mattermost TUI client

      ] ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [

        # macOS only
        caffeine
      ];
      fonts.fontconfig.enable = true;

      programs.w3m = {
        enable = true;

        # Open the current page (Shift-M / EXTERN) in the system default browser
        # via `open`, instead of a hardcoded Safari path.
        settings.extbrowser = "open";

        bindings = {
          # vim-style scrolling
          "C-f" = "NEXT_PAGE";       # full page forward
          "C-b" = "PREV_PAGE";       # full page back
          "C-d" = "NEXT_HALF_PAGE";  # half page down
          "C-u" = "PREV_HALF_PAGE";  # half page up
          "C-e" = "DOWN";            # scroll down one line
          "C-y" = "UP";              # scroll up one line

          # vim-style motions
          "0" = "LINE_BEGIN";
          "b" = "PREV_WORD";
          "/" = "SEARCH";

          # Activate the thing under the cursor, like Enter: edits the text
          # when on a form field (and follows the link when on a hyperlink).
          "i" = "GOTO_LINK";
          "a" = "GOTO_LINK";
          "o" = "GOTO_LINK";

          # Relocate the defaults displaced above:
          "O" = "OPTIONS";      # was o: option setting panel
          "M-i" = "PEEK_IMG";   # was i: show the image address
          "A" = "ADD_BOOKMARK"; # was a: add current page to bookmarks
        };
      };

      programs.ghostty = {
        enable = true;
        # Broken on MacOS, so use the homebrew app. Configuration is still managed here.
        package = null;
        systemd.enable = false;
        enableZshIntegration = true;
        settings = {
            # This fixes the awful problem where the vim colorscheme doesn't extend to the border of the terminal window.
            window-padding-color = "extend";

            unfocused-split-opacity = 0.95; # don't dim unfocused panes
            macos-option-as-alt = "left";
            # background-opacity = 0.95;
            # background-blur = true;
        };
      };

      programs.fzf = {
        enable = true;
        enableZshIntegration = true;
      };

      programs.rex.enable = true;

      programs.tmux = {
        enable = true;
        shell = "${pkgs.zsh}/bin/zsh";
        focusEvents = true;
        keyMode = "vi";
        escapeTime = 0;
        mouse = true;
        plugins = [
          pkgs.tmuxPlugins.extrakto
          pkgs.tmuxPlugins.resurrect
        ];
        extraConfig = ''
          set -g history-limit 50000
          set -g default-terminal "tmux-256color"

          # Emacs key bindings in tmux command prompt (prefix + :) are better than
          # vi keys, even for vim users
          set -g status-keys emacs

          bind C-h select-pane -L
          bind h   select-pane -L
          bind C-l select-pane -R
          bind l   select-pane -R
          bind C-k select-pane -U
          bind k   select-pane -U
          bind C-j select-pane -D
          bind j   select-pane -D

          # Split into a new pane in the same CWD as the current pane
          bind % split-window -h -c "#{pane_current_path}"
          bind '"' split-window -v -c "#{pane_current_path}"

          # Open a new window in the same CWD as the current pane
          bind c new-window -c "#{pane_current_path}"

          # For shift+enter
          set -g allow-passthrough on
          set -s extended-keys on
          set -as terminal-features 'xterm*:extkeys'
          set -as terminal-features 'xterm*:RGB'

          # Better than <prefix>-[ and <prefix>-] for copy/paste
          # Better bindings for navigating visual mode
          bind V copy-mode
          bind P paste-buffer
          bind -T copy-mode-vi v   send -X begin-selection
          bind -T copy-mode-vi C-v send -X rectangle-toggle
          bind -T copy-mode-vi y   send -X copy-selection-and-cancel
        '';
      };

      # --------------------------------------------------------------------------------
      # Home

      # Home Manager needs a bit of information about you and the
      # paths it should manage.
      home.username = "romes";
      home.homeDirectory = if pkgs.stdenv.hostPlatform.isLinux then "/home/romes" else "/Users/romes";

      home.sessionVariables = {
        # Commonly needed in the env for building haskell pkgs
        # ncurses, gmp, zlib
        PKG_CONFIG_PATH = "${pkgs.zlib.dev}/lib/pkgconfig:${pkgs.gmp.dev}/lib/pkgconfig:${pkgs.ncurses.dev}/lib/pkgconfig";
        C_INCLUDE_PATH = "${pkgs.zlib.dev}/include:${pkgs.gmp.dev}/include:${pkgs.ncurses.dev}/include";
        LIBRARY_PATH = "${pkgs.zlib}/lib:${pkgs.gmp}/lib:${pkgs.ncurses}/lib";
        LD_LIBRARY_PATH = "${pkgs.zlib}/lib:${pkgs.gmp}/lib:${pkgs.ncurses}/lib";
      };

      home.sessionPath = [
        "$HOME/.local/bin"
      ];

      home.shell.enableZshIntegration = true;

      # --------------------------------------------------------------------------------
      # Meta

      # You can update Home Manager without changing this value.
      home.stateVersion = "24.11";

      # Let Home Manager install and manage itself.
      programs.home-manager.enable = true;

    };

}
