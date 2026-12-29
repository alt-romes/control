{ self, ... }:
{
  flake.homeModules.satisago-automations = { config, lib, pkgs, ... }:
    let
      cfg = config.programs.satisago;
    in
    {
      imports = [ self.homeModules.automations ];

      options.programs.satisago = {
        backup = lib.mkOption {
          description = "Git remote to which the tasks are exported and pushed every hour, from a clone in ~/.local/share/satisago-backup.";
          default = null;
          type = lib.types.nullOr lib.types.str;
          example = "git@example.com:tasks.git";
        };
        backupSshKey = lib.mkOption {
          description = "SSH private key used to push to `backup` (e.g. a deploy key), bypassing the ssh agent.";
          default = null;
          type = lib.types.nullOr lib.types.str;
        };
      };

      config = lib.mkIf cfg.enable {
        automations.taskwarrior-sync = lib.mkIf (cfg.sync != null) {
          every = 300;
          runAtLoad = true;
          topic = "satisago/taskwarrior-sync";
          script = "exec ${lib.getExe config.programs.taskwarrior.package} sync";
        };

        automations.satisago-backup = lib.mkIf (cfg.backup != null) {
          every = 3600;
          expected = 2 * 3600;
          runAtLoad = true;
          topic = "satisago/backup";
          path = [ config.programs.taskwarrior.package pkgs.git pkgs.jq pkgs.openssh ];
          script = ''
            set -euo pipefail
            ${lib.optionalString (cfg.backupSshKey != null) ''
              export GIT_SSH_COMMAND="ssh -i ${cfg.backupSshKey} -o IdentitiesOnly=yes -o IdentityAgent=none"
            ''}
            dir="$HOME/.local/share/satisago-backup"
            [ -d "$dir/.git" ] || git clone ${lib.escapeShellArg cfg.backup} "$dir"
            task rc.context=none rc.verbose=nothing export | jq -c 'sort_by(.uuid) | .[] | del(.id, .urgency)' > "$dir/tasks.jsonl"
            git -C "$dir" add tasks.jsonl
            git -C "$dir" diff --cached --quiet || git -C "$dir" -c user.name="Taskwarrior sync" -c user.email=taskwarrior@mogbit.com commit --quiet --no-gpg-sign --message "$(date -u +%FT%TZ)"
            git -C "$dir" push --quiet origin HEAD
          '';
        };

        automations.satisago-tasks-weekly = lib.mkIf cfg.nvim.enable {
          at = { Weekday = 1; Hour = 8; Minute = 0; };
          topic = "satisago/tasks-weekly";
          path = [ config.programs.nixvim.build.package config.programs.taskwarrior.package ];
          script = ''
            set -euo pipefail
            nvim --headless +'lua local ok, e = pcall(require("satisago.week").write, 1); if not ok then io.stderr:write(e, "\n") vim.cmd.cquit() end' +qa
            task rc.verbose=nothing add +in -- "Review last week in projects/tasks-weekly.md"
          '';
        };
      };
    };
}
