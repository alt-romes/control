{ ... }:
{
  flake.homeModules.rex = { config, lib, ... }:
    {
      options.programs.rex.enable = lib.mkEnableOption "Rex config, with the tmux prefix and default bindings";

      config = lib.mkIf config.programs.rex.enable {
        xdg.configFile."rex/init.lua".text = ''
          rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

          for key, dir in pairs({ h = "left", l = "right", k = "up", j = "down" }) do
            rex.bind("ctrl+b>" .. key, "pane.focus", { direction = dir })
            rex.bind("ctrl+b>ctrl+" .. key, "pane.focus", { direction = dir })
          end
          rex.bind("ctrl+b>o", "pane.focus_next")
          rex.bind("ctrl+b>;", "client.navigate.back")

          rex.bind("ctrl+b>shift+5", "pane.split", { direction = "right" })
          rex.bind("ctrl+b>shift+'", "pane.split", { direction = "down" })
          rex.bind("ctrl+b>shift+2", "pane.split", { direction = "down" })
          rex.bind("ctrl+b>x", "pane.close")
          rex.bind("ctrl+b>z", "pane.zoom")
          rex.bind("ctrl+b>shift+1", "pane.move_to_new_tab")
          for _, dir in ipairs({ "left", "right", "up", "down" }) do
            rex.bind("ctrl+b>alt+" .. dir, "pane.resize", { direction = dir })
          end

          rex.bind("ctrl+b>c", "client.tab.new")
          rex.bind("ctrl+b>shift+7", "client.tab.close")
          rex.bind("ctrl+b>,", "client.tab.rename")
          rex.bind("ctrl+b>ctrl+,", "client.tab.rename")
          rex.bind("ctrl+b>n", "client.tab.next")
          rex.bind("ctrl+b>ctrl+n", "client.tab.next")
          rex.bind("ctrl+b>p", "client.tab.previous")
          rex.bind("ctrl+b>ctrl+p", "client.tab.previous")
          for i = 0, 9 do
            rex.bind("ctrl+b>" .. i, "client.tab.goto", { index = i + 1 })
          end
          rex.bind("ctrl+b>w", "pane.go_to")

          rex.bind("ctrl+b>s", "session.switch")
          rex.bind("ctrl+b>shift+4", "session.rename")
          rex.bind("ctrl+b>shift+9", "session.previous")
          rex.bind("ctrl+b>shift+0", "session.next")

          rex.bind("ctrl+b>shift+;", "client.palette.toggle")

          rex.bind("ctrl+b>[", "pane.copy_mode.enter")
          rex.bind("ctrl+b>shift+v", "pane.copy_mode.enter")
          rex.bind("ctrl+b>]", "pane.paste")
          rex.bind("ctrl+b>shift+p", "pane.paste")
        '';
      };
    };
}
