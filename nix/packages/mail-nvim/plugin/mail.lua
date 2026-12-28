-- `:Mail` opens the inbox, archive and trash folders, and the thread window beside them (see lua/mail.lua).
require('mail').setup()

vim.api.nvim_create_user_command('Mail', function()
  vim.cmd.edit('notmuch://')
  require('mail').show()
end, {})
