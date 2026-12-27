# Build darwin system using:
#
# $ darwin-rebuild build --flake <path>?submodules=1
# (no need to specify attr with `#` because darwin-rebuild uses the hostname as
# default attribute, e.g., for $(hostname)=romes-mbp it will read romes-mbp's
# configuration)
#
# `?submodules=1` is needed because some modules live inside of git submodules

# Mac Mini M4
{ self, inputs, ... }:
{
  flake.darwinConfigurations.romes-macmini = inputs.nix-darwin.lib.darwinSystem {
    modules = [
      self.darwinModules.romes-macmini
    ];
  };

  flake.darwinModules.romes-macmini = { pkgs, lib, config, ... }:
  let
    # A step of kanjideck-ship, run with these arguments and the trigger's
    # content as more; it reports itself. See the automations below.
    kanjideckShip = name: args: {
      on = "trigger/kanjideck/${name}";
      path = [ config.nix.package ]; # nix-shell runs the CTT scripts and WeasyPrint
      environment.NIX_PATH = "nixpkgs=${pkgs.path}";
      script = ''
        export PATH=$PATH:/etc/profiles/per-user/romes/bin # msmtp emails the clients
        cd ${inputs.kanjideck-fulfillment} # for the CTT scripts and the sheet template
        exec ${self.packages.${pkgs.stdenv.hostPlatform.system}.kanjideck-fulfillment}/bin/kanjideck-ship \
          mimes.cultofbits.com ${config.age.secrets.cob-kanjideck-token.path} --triggered ${args}
      '';
    };
  in {
  
    imports = [
      self.darwinModules.base
      self.darwinModules.duckdns
      self.darwinModules.finances
      self.darwinModules.backups
      self.darwinModules.dashboard-dot
    ];

    services.control-events-node = {
      enable   = true;
      listenOn = "10.0.0.1"; # wireguard net private address
      proxyTo  = "10.0.0.3"; # mogbit server on wireguard VPN
      bridge2  = true;       # we want mogbit msgs here too, for local dashboard
      nodeId   = "m4-macmini-2024";
      system-healthcheck = true;
    };

    control-dashboard.dot.enable = true;

    # --------------------------------------------------------------------------------
    # My modules
 
    finances = {
      enable = true;
      daemons = {
        fetchers.enable = true;
        gen-invoice.enable = true;
        fava-server.enable = true;
      };

      all.ledger = "/Users/romes/control/finances/all.journal";
      personal.ledger = "/Users/romes/control/finances/2026.journal";
      mogbit.ledger = "/Users/romes/control/finances/mogbit/2026.journal";
      prices.ledger = "/Users/romes/control/finances/prices.journal";

      secrets.mercuryTokenFile = config.age.secrets.mercury-api.path;
      secrets.invoicexpressApiKeyFile = config.age.secrets.invoicexpress-api.path;
      secrets.cobKanjideckTokenFile = config.age.secrets.cob-kanjideck-token.path;

      # Packages needed to build some of the finance utilities
      packages = {
        kimai = config.home-manager.users.romes.programs.kimai.package;
        run-things-url = self.packages.${pkgs.stdenv.hostPlatform.system}.Shortcut-Run-Things-URL;
      };

      # Note: finances.daemons must be set per-machine depending on
      # whether the periodically scheduled launchd daemons are wanted
      # Currently, this is macmini = ON, mbp = OFF
    };

    # Allow localhost reverse proxy resolution for custom domains
    # The specific virtualHosts are defined where necessary (e.g. in "ledger.localhost" in finances.nix)
    services.caddy.enable = true;
  
    home-manager.users.romes.programs.custom.doom-emacs = true;
    home-manager.users.romes.programs.custom.mail-events = true;
    home-manager.users.romes.programs.satisago.backup = "git@github.com:alt-romes/satisago-tasks-export.git";
    home-manager.users.romes.programs.satisago.backupSshKey = config.age.secrets.satisago-backup-key.path;

    # --- Users ------------------------------------------------------------------

    # UID is necessary. I listed mine out.
    # The rest is in `base.nix` and in the home-manager `romes` config.
    users.users."romes".uid = 501;
  
    # --- Builders ---------------------------------------------------------------
  
    # Background linux VM runner process is enabled per-machine as needed
    process.linux-builder.enable = true;

    # --- Automations ------------------------------------------------------------
    
    # A taskwarrior task for each mail to todo@mogbit.com, dashboard problem and announced trigger
    automations.task-events = {
      on = "#";
      path = [ config.home-manager.users.romes.programs.taskwarrior.package ];
      script = "exec ${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.task-events}";
    };

    # Prints the shipping label of each paid Kanjideck order as it is fulfilled
    automations.kanjideck-label-printer = {
      on = "server/kanjideck/fulfillment-server/paid-order";
      path = [ pkgs.python3Packages.weasyprint ]; # renders the labels, /usr/bin/lp prints them
      # DejaVu Sans as before, with IPAex Gothic for CJK (TrueType, which macOS's CUPS renders)
      environment.FONTCONFIG_FILE = "${pkgs.writeText "fonts.conf" ''
        <fontconfig>
          <include>${pkgs.fontconfig.out}/etc/fonts/fonts.conf</include>
          <dir>${pkgs.ipaexfont}</dir>
          <alias><family>sans-serif</family><prefer><family>DejaVu Sans</family><family>IPAexGothic</family></prefer></alias>
        </fontconfig>
      ''}";
      script = "exec ${self.packages.${pkgs.stdenv.hostPlatform.system}.kanjideck-fulfillment}/bin/kanjideck-label-printer Supvan_T50M /var/tmp/kanjideck-labels";
    };

    # Ships the paid Kanjideck orders we post with CTT: the dashboard sends the
    # ship trigger to prepare a batch, whose run announces the trigger to
    # expedite it, whose run announces the one to mark it Sent. A batch is also
    # prepared every Monday night.
    automations.kanjideck-ship = kanjideckShip "ship" "/var/tmp/kanjideck-ship/$(date +%Y-%m-%d-%H%M%S)" // { dashboardTrigger = true; };
    automations.kanjideck-expedite = kanjideckShip "expedite" "";
    automations.kanjideck-sent = kanjideckShip "sent" "";
    automations.kanjideck-ship-weekly = kanjideckShip "ship" "/var/tmp/kanjideck-ship/$(date +%Y-%m-%d-%H%M%S)"
      // { on = null; at = { Weekday = 2; Hour = 6; Minute = 0; }; }; # Tuesday 6 AM

    # Records Kanjideck's App Store search ranks daily and serves them
    automations.kanjideck-ranks = {
      keepAlive = true;
      topic = "kanjideck/ranks";
      script = ''
        mkdir -p "$HOME/.local/share"
        exec ${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.kanjideck-ranks} 5002 "$HOME/.local/share/kanjideck-ranks.csv"
      '';
    };
    services.caddy.virtualHosts."ranks.localhost" = "127.0.0.1:5002";

    # Serves the satisago tasks as tech trees
    automations.satisago-tech-tree = {
      keepAlive = true;
      topic = "satisago/tech-tree";
      path = [ config.home-manager.users.romes.programs.taskwarrior.package ];
      environment.PORT = "5003";
      script = "exec ${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.satisago-tech-tree}";
    };
    services.caddy.virtualHosts."satisago.localhost" = "127.0.0.1:5003";

    # Media server, on port 8096 of every interface (LAN and wireguard)
    launchd.user.agents.jellyfin.serviceConfig = {
      ProgramArguments = [ "${pkgs.jellyfin}/bin/jellyfin" ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/tmp/jellyfin.out.log";
      StandardErrorPath = "/tmp/jellyfin.err.log";
    };
    services.caddy.virtualHosts."jellyfin.localhost" = "127.0.0.1:8096";

  
    # --- Packages ---------------------------------------------------------------
  
    homebrew = {
      brews = [
      ];
      casks = [
          # Creative
          "blender"
          "autodesk-fusion"
          "bambu-studio"
  
          # Recreative
          "8bitdo-ultimate-software"
          "steam"
          "minecraft"
          "curseforge"
          "jellyfin-media-player"
          # "ultrastardeluxe"
  
          # Utilities
          "qbittorrent"
          "vorta" # borgbackup gui
  
          # Xperiments
          "claude"

          # Development
          { name = "android-studio"; args.appdir = "/Volumes/ROMES_BLACK/Applications"; }
      ];
    };

    # Android SDK, AVDs and Gradle caches live on the external drive too
    home-manager.users.romes.home.file =
      let ext = p: config.home-manager.users.romes.lib.file.mkOutOfStoreSymlink "/Volumes/ROMES_BLACK/Android/${p}";
      in {
        "Library/Android".source = ext "Library-Android";
        ".android".source        = ext "dot-android";
        ".gradle".source         = ext "dot-gradle";
      };

    environment.systemPackages = [
       pkgs.iina   # video player
    ];
  
    # --- Secrets ----------------------------------------------------------------

    age.secrets.duckdns.file              = ../modules/_agenix/duckdns.age;
    age.secrets.duckdns.owner             = "romes"; # read by the duckdns user agent
    age.secrets.wireguard-macmini.file    = ../modules/_agenix/wireguard-macmini.age;
    age.secrets.mercury-api.file          = ../modules/_agenix/mercury-api.age;
    age.secrets.mercury-api.owner         = "romes"; # read by the gen-invoice and mercury-fetch user agents
    age.secrets.invoicexpress-api.file    = ../modules/_agenix/invoicexpress-api.age;
    age.secrets.invoicexpress-api.owner   = "romes"; # read by gen-invoice user agent
    age.secrets.cob-kanjideck-token.file  = ../modules/_agenix/cob-kanjideck-token.age;
    age.secrets.cob-kanjideck-token.owner = "romes";
    age.secrets.ctt-login.file            = ../modules/_agenix/ctt-login.age;
    age.secrets.ctt-login.owner           = "romes";
    age.secrets.satisago-backup-key.file  = ../modules/_agenix/satisago-backup-key.age;
    age.secrets.satisago-backup-key.owner = "romes"; # read by the satisago-backup user agent

    # --- Network ----------------------------------------------------------------
  
    # Dynamic DNS
    services.duckdns = {
      enable = true;
      domains = [ "alt-romes" ];
      passwordFile = config.age.secrets.duckdns.path;
      interval = 1800; # every 30min
    };
  
    # Wake on LaN
    networking.wakeOnLan.enable = true;
  
    # Wireguard
    networking.wg-quick.interfaces = {
      wg0 = {
        autostart = true;
        address = [ "10.0.0.1/24" ];
        listenPort = 55902;
        privateKeyFile = config.age.secrets.wireguard-macmini.path; # for hroqsfMWbBsCYhZTiPLNeE/3AK+AdBV3Zn16EJspPX8=
        peers = [
          # wireguard-mbp
          {
            publicKey = "kmpmnUIFpfS4mdOzi7RlGShhSqOcelwIDG+/8mJUAzM=";
            allowedIPs = [ "10.0.0.2/32" ];
          }
          # mogbit.com
          {
            publicKey = "jXdArfJv5HWvPgCWiaCtslExWXKn5PQgSSBnw0Kn0h8=";
            allowedIPs = [ "10.0.0.3/32" ];
            # use mail subdomain bc it is not proxied
            endpoint = "mail.mogbit.com:55820";
          }
          # wireguard-mercury
          {
            publicKey = "wtZ6//+e+aoNCL4bbAnDHnevgFQ4cVD7PhTyMY9Wuw8=";
            allowedIPs = [ "10.0.0.4/32" ];
          }
          # iPhone
          {
            publicKey = "L6GrOV6+CC/ghkmj5z8C6AKArkIb4LoB31QK4jb4cx0=";
            allowedIPs = [ "10.0.0.5/32" ];
          }
          # pi
          {
            publicKey = "1ZXDTe2wQOUhyQ7CjwqhIxww4ft8NVNu9rFb8AVl+TQ=";
            allowedIPs = [ "10.0.0.6/32" ];
          }
        ];
      };
    };

    # The fukusuke VM runs on mercury, reachable only from there
    home-manager.users.romes.programs.ssh.settings.fukusuke = {
      HostName = "192.168.64.200";
      User = "romes";
      ProxyJump = "romes@10.0.0.4";
      ForwardAgent = "yes";
      StrictHostKeyChecking = "no";
      UserKnownHostsFile = "/dev/null";
      LogLevel = "ERROR";
    };
  };
}
