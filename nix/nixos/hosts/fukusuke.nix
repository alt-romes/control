# Linux machine named 福助
# microvm.nix using vfkit (with Rosetta support)
# Start and stop with `run-linux-vm` and `stop-linux-vm`
# Login with `ssh fukusuke`
{ self, inputs, ... }:
let
  ip = "192.168.64.200";
  mac = "02:00:00:01:01:08";
in
{
  # The VM as a launchd agent, neither run at load nor kept alive.
  # It runs whatever `run-linux-vm` last built into vms/fukusuke-runner.
  # vfkit's stdio console needs a tty, which `script` provides.
  flake.darwinModules.fukusuke-vm = {
    launchd.user.agents.fukusuke-vm.serviceConfig = {
      ProgramArguments = [ "/usr/bin/script" "-q" "/dev/null" "/Users/romes/control/vms/fukusuke-runner/bin/microvm-run" ];
      WorkingDirectory = "/Users/romes/control/vms";
      StandardOutPath = "/tmp/org.romes.fukusuke-vm.out.log";
      StandardErrorPath = "/tmp/org.romes.fukusuke-vm.err.log";
    };

    home-manager.users.romes = {
      # The VM regenerates its ssh host keys on every boot
      programs.ssh.settings.fukusuke = {
        HostName = ip;
        User = "romes";
        ForwardAgent = "yes";
        StrictHostKeyChecking = "no";
        UserKnownHostsFile = "/dev/null";
        LogLevel = "ERROR";
      };

      programs.zsh.initContent = ''
        run-linux-vm() {
          nom build '/Users/romes/control/.?submodules=1#fukusuke-vm' -o /Users/romes/control/vms/fukusuke-runner || return 1
          launchctl kickstart gui/$UID/org.nixos.fukusuke-vm || return 1
          echo "==> Waiting for ssh on fukusuke (log: /tmp/org.romes.fukusuke-vm.out.log)..."
          local waited=0
          until nc -z -G 1 ${ip} 22 2>/dev/null; do
            sleep 1
            (( ++waited < 120 )) || { echo "==> Timed out, see the log." >&2; return 1; }
          done
          if [ -n "$REX_BIN_DIR" ]; then
            "$REX_BIN_DIR/rex" hosts edit fukusuke --endpoint ssh://romes@${ip} 2>/dev/null \
              || "$REX_BIN_DIR/rex" hosts add fukusuke ssh://romes@${ip} || return 1
          fi
          echo "==> fukusuke is up: ssh fukusuke"
        }

        stop-linux-vm() {
          curl -s --unix-socket /Users/romes/control/vms/fukusuke-vm.sock -X POST -d '{"state":"Stop"}' http://localhost/vm/state
        }
      '';
    };
  };

  flake.nixosConfigurations.fukusuke = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      inputs.microvm.nixosModules.microvm
      self.nixosModules.fukusuke
    ];
    system = "aarch64-linux";
  };

  flake.nixosModules.fukusuke = { config, pkgs, ... }: {

    imports = [
      self.nixosModules.base
    ];

    # Configuration for when run as a VM using microvm.nix
    microvm = {
      hypervisor = "vfkit";
      vcpu = 8;
      mem = 32768; # I guess these should depend on where the VM is run from but OK
      graphics.enable = false;
      # Enable ability to run x86 binaries in the VM using rosetta
      vfkit.rosetta = {
        enable = false;
        install = false; # install if not available
      };
      shares = [
        # Share (read-only) Nix store
        {
          source = "/nix/store";
          mountPoint = "/nix/.ro-store";
          tag = "ro-store";
          proto = "virtiofs";
        }
        # ghc-dev
        {
          source = "/Users/romes/ghc-dev";
          mountPoint = "/home/romes/ghc-dev";
          tag = "ghc-dev";
          proto = "virtiofs";
        }
        # Developer
        {
          source = "/Users/romes/Developer";
          mountPoint = "/home/romes/Developer";
          tag = "Developer";
          proto = "virtiofs";
        }
      ];
      interfaces = [{
        type = "user";
        id = "usernet";
        inherit mac;
      }];
      socket = "fukusuke-vm.sock";
      # Only supported with qemu hypervisor
      # forwardPorts = [
      #   { from = "host"; host.port = 2222; guest.port = 22; }
      # ];
      # Add writable nix store to build derivations inside the VM
      writableStoreOverlay = "/nix/.rw-store";
      volumes = [
        # Volume for writable nix store
        {
          image = "/Users/romes/control/vms/nix-store-overlay.img";
          mountPoint = config.microvm.writableStoreOverlay;
          size = 32768; # 32GB
        }
      ];
      vmHostPackages = inputs.nixpkgs.legacyPackages.aarch64-darwin;
    };
  
    # Disable SME/SVE support because they are causing bugs with lldb and gdb in VM
    boot.kernelParams = [ "arm64.nosve" "arm64.nosme" ];
  
    nix.settings = {
      sandbox = false; # see https://abhinavsarkar.net/notes/2026-microvm-nix/#cb2-10
    };
  
    time.timeZone = "Europe/Portugal";
    
    networking = {
      hostName = "fukusuke";
      # Disable firewall for faster boot and less hassle;
      # we are behind a layer of NAT anyway.
      firewall.enable = false;
      useNetworkd = true;
      useDHCP = false;
    };

    # A static address in macOS's NAT subnet, far above what its DHCP hands out
    systemd.network.networks."10-usernet" = {
      matchConfig.MACAddress = mac;
      address = [ "${ip}/24" ];
      gateway = [ "192.168.64.1" ];
      dns = [ "192.168.64.1" ];
    };
  
    environment = {
      systemPackages = with pkgs; [
        gdb
        # Stock `rr` is built with `gccMultiStdenv`, which pulls in the i686
        # (32-bit multilib) package set and errors out on aarch64. There is no
        # 32-bit multilib on aarch64, so build it with the plain stdenv instead.
        (rr.override { gccMultiStdenv = stdenv; })
        # lldb clangd llvm
        # Rex server, reached from the host over ssh
        inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];
    };

    # Keep the Rex server and its sessions running between ssh logins
    users.users.romes.linger = true;

    # See the xterm-256color note in base.nix
    home-manager.users.romes.home.file.".terminfo/x/xterm-rex".source = pkgs.runCommand "xterm-rex" { } ''
      cp ${inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.default}/share/terminfo/x/xterm-rex $out
    '';

    services.getty.autologinUser = "romes";
  
    # environment.etc."motd".text = ''
    #   vfkit Test VM - Apple Silicon
    #   Features:
    #     - Graphics (virtio-gpu + GUI, if enabled)
    #     - Rosetta (x86_64 emulation)
    #     - virtiofs /nix/store sharing
    #     - NAT networking
    #   Test commands:
    #     uname -m                    # aarch64
    #     file $(which hello-x86_64)  # x86-64
    #     hello-x86_64                # runs via Rosetta!
    #     ping -c 3 1.1.1.1           # network test
    # '';
    # programs.bash.loginShellInit = "cat /etc/motd";
  
    # The microvm module already sets up the rosetta filesystem and binfmt
    # We just need to set the state version
    system.stateVersion = "25.11";
  };
}
