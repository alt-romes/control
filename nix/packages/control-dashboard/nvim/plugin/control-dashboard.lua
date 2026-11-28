-- `:Control` opens the control-events dashboard, `:Control <topic>` a topic of it
-- (see lua/control/dashboard.lua); g:control_dashboard_url is where it is served.
local dashboard = require('control.dashboard')
dashboard.setup()

vim.api.nvim_create_user_command('Control', function(opts) dashboard.open(opts.args ~= '' and opts.args or nil) end, { nargs = '?' })
