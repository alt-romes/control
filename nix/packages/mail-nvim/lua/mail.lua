-- notmuch:// lists the threads of the maildir folders g:mail_inbox,
-- g:mail_archive and g:mail_trash, under a heading each, edited with vlens:
-- moving a thread under another heading moves its mail there, ga moves
-- lines under the archive's heading, and deleting a thread moves it to the
-- trash. A write shows the commands doing so and runs them, ending with
-- syncing with the server, as gs does.
-- The window on the right shows the thread under the cursor, with its read
-- messages and long quotes folded; <CR> goes there and marks it read, and q
-- comes back.
local vlens = require('vlens')

local M = {}
local ns = vim.api.nvim_create_namespace('mail')

local function run(cmd, cwd)
  local r = vim.system(cmd, { text = true, cwd = cwd }):wait()
  if r.code ~= 0 then error(vim.trim(r.stderr), 0) end
  return r.stdout
end

local function notmuch(args) return run(vim.list_extend({ vim.g.notmuch or 'notmuch' }, args)) end

local function shell(cmd)
  return table.concat(vim.tbl_map(function(a) return a:match('^[%w%.,:=/_+-]+$') and a or "'" .. a:gsub("'", [['\'']]) .. "'" end, cmd), ' ')
end

local function folders() return { vim.g.mail_inbox or 'Inbox', vim.g.mail_archive or 'Archive', vim.g.mail_trash or 'Trash' } end

local function name(folder) return folder:match('[^/]+$') end

local function fit(s, n)
  if vim.fn.strdisplaywidth(s) > n then s = vim.fn.strcharpart(s, 0, n - 1) .. '…' end
  return s .. (' '):rep(n - vim.fn.strdisplaywidth(s))
end

-- The stretch of time a thread is listed under.
local function period(ts)
  local now = os.date('*t')
  local midnight = os.time({ year = now.year, month = now.month, day = now.day, hour = 0 })
  if ts >= midnight then return 'Today' end
  if ts >= midnight - 86400 then return 'Yesterday' end
  if ts >= midnight - 6 * 86400 then return 'This week' end
  return os.date(os.date('%Y', ts) == os.date('%Y') and '%B' or '%Y', ts)
end

local function when(ts)
  local p = period(ts)
  if p == 'Today' or p == 'Yesterday' then return os.date('%H:%M', ts) end
  return os.date(p == 'This week' and '%a' or os.date('%Y', ts) == os.date('%Y') and '%d %b' or '%b %Y', ts)
end

local function search(output, query)
  return vim.json.decode(notmuch({ 'search', '--format=json', '--output=' .. output, '--limit=' .. (vim.g.mail_limit or 200), '--', query }))
end

local function in_folder(folder) return ('folder:"%s"'):format(folder) end

local function load()
  local rows = {}
  for i, folder in ipairs(folders()) do
    table.insert(rows, { id = 'folder' .. i, text = name(folder), place = folder, hl = 'Title' })
    local last
    for _, t in ipairs(search('summary', in_folder(folder))) do
      local unread = vim.list_contains(t.tags, 'unread') and 'MailUnread' or nil
      local subject = t.subject:gsub('%s+', ' ')
      table.insert(rows, { id = i .. '.' .. t.thread, thread = t.thread, text = subject, marks = {
        { col = 0, invalidate = true, virt_text_pos = 'inline', virt_text = {
          { unread and '● ' or '  ', 'Special' }, { ('%6s  '):format(when(t.timestamp)), 'Comment' },
          { fit(vim.trim(t.authors:match('^[^,|]*')), 20) .. '  ', unread },
        } },
        { col = 0, end_col = #subject, hl_group = unread, invalidate = true },
        period(t.timestamp) ~= last and { invalidate = true, virt_lines_above = true, virt_lines = { { { '  ' .. period(t.timestamp), 'MailPeriod' } } } } or nil,
      } })
      last = period(t.timestamp)
    end
    table.insert(rows, { text = '' })
  end
  return rows
end

local function sync()
  vim.system({ vim.g.notmuch or 'notmuch', 'new' }, { text = true }, vim.schedule_wrap(function(r)
    if r.code ~= 0 then vim.notify('notmuch new: ' .. vim.trim(r.stderr), vim.log.levels.ERROR) end
    vlens.refresh(M.source)
  end))
end

-- The commands moving each thread's mail to its new folder, renamed without
-- the UID mbsync gave it for mbsync to upload it there, run in the
-- database's directory, then indexing it and syncing with the server.
local function plan(ops)
  local actions, errs, trash = {}, {}, folders()[3]
  local root = vim.trim(notmuch({ 'config', 'get', 'database.path' }))
  local function cmd(args, hl, f) table.insert(actions, { text = { { shell(args), hl } }, run = f or function() run(args, root) end }) end
  for _, o in ipairs(ops) do
    local n = o.node
    local from, to = o.kind == 'move' and o.from.place or n.place, o.kind == 'move' and n.place or o.kind == 'delete' and trash
    if not (to and n.row and n.row.thread) or n.parent or from == to then
      table.insert(errs, { node = n, message = 'a thread only moves under a heading, or to the trash' })
    else
      if #actions == 0 then table.insert(actions, { text = { { 'cd ' .. shell({ root }), 'Comment' } } }) end
      table.insert(actions, { text = { { ('# %s → %s: %s'):format(name(from), name(to), n.row.text), 'Comment' } } })
      local files = search('files', ('thread:%s and %s'):format(n.row.thread, in_folder(from)))
      table.sort(files)
      for _, file in ipairs(files) do
        local dest = ('%s/%s/%s'):format(to, vim.fs.basename(vim.fs.dirname(file)), (vim.fs.basename(file):gsub(',U=%d+', '')))
        cmd({ 'mv', file:sub(#root + 2), dest }, to == trash and 'DiagnosticError' or nil)
      end
    end
  end
  if #actions > 0 then
    cmd({ vim.g.notmuch or 'notmuch', 'new', '--no-hooks', '--quiet' })
    cmd({ vim.g.notmuch or 'notmuch', 'new' }, nil, sync)
  end
  return actions, errs
end

-- Moves lines `first` to `last` under the archive's heading.
local function archive(first, last)
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for h, l in ipairs(lines) do
    if select(3, vlens.split(l)) == name(folders()[2]) and (h < first or h > last) then
      local moved = vim.list_slice(lines, first, last)
      vim.api.nvim_buf_set_lines(0, first - 1, last, false, {})
      local at = h > last and h - #moved or h
      return vim.api.nvim_buf_set_lines(0, at, at, false, moved)
    end
  end
end

local function html(s)
  local ok, r = pcall(function() return vim.system({ 'w3m', '-dump', '-T', 'text/html', '-cols', '80' }, { stdin = s, text = true }):wait() end)
  return vim.split(ok and r.code == 0 and r.stdout or s, '\n')
end

-- The lines of a message part, preferring text/plain among alternatives,
-- and a line per attachment.
local function body(part, out)
  local ct, c = part['content-type'] or '?', part.content
  if type(c) == 'table' then
    local plain = ct == 'multipart/alternative' and vim.iter(c):find(function(p) return p['content-type'] == 'text/plain' end)
    for _, p in ipairs(plain and { plain } or c) do body(p, out) end
  elseif c and ct == 'text/plain' then vim.list_extend(out, vim.split(c, '\n'))
  elseif c and ct == 'text/html' then vim.list_extend(out, html(c))
  else table.insert(out, ('📎 %s  %s'):format(part.filename or 'unnamed', ct)) end
end

-- Renders `thread` into `buf`, shown in the current window: a heading per
-- message, its sender's domain in bold, and a fold per message read earlier
-- and per long quote.
local function render(buf, thread)
  local messages, lines, heads, folds = {}, {}, {}, {}
  local function walk(pairs_) for _, p in ipairs(pairs_) do table.insert(messages, p[1]) walk(p[2]) end end
  for _, t in ipairs(vim.json.decode(notmuch({ 'show', '--format=json', '--include-html', 'thread:' .. thread }))) do walk(t) end
  table.insert(lines, (messages[1].headers.Subject or ''):match('^[Rr][Ee]: (.*)') or messages[1].headers.Subject or '')
  heads[1] = { 1, 0, #lines[1], 'Title' }
  for i, m in ipairs(messages) do
    local from = m.headers.From or ''
    local who, address = from:match('^%s*"?(.-)"?%s*<(.-)>'), from:match('<(.-)>') or vim.trim(from)
    local head = who and who ~= '' and who .. '  ' or ''
    vim.list_extend(lines, { '', head .. address .. '  ·  ' .. os.date('%a %d %b %Y, %H:%M', m.timestamp), '' })
    local at = #head + (address:find('@', 1, true) or 0)
    vim.list_extend(heads, { { #lines - 1, 0, #head, 'MailUnread' }, { #lines - 1, #head, at, 'Comment' }, { #lines - 1, at, #head + #address, 'MailUnread' } })
    local first, text, quote = #lines - 1, {}, nil
    for _, part in ipairs(m.body or {}) do body(part, text) end
    while #text > 0 and vim.trim(text[#text]) == '' do table.remove(text) end
    for j, l in ipairs(text) do
      table.insert(lines, l)
      if l:match('^>') and not quote then quote = lines[#lines - 1]:match('wrote:%s*$') and #lines - 1 or #lines end
      if quote and not (text[j + 1] or ''):match('^>') then
        if #lines - quote >= 3 then table.insert(folds, { quote, #lines }) end
        quote = nil
      end
    end
    if i < #messages and not vim.list_contains(m.tags, 'unread') then table.insert(folds, { first, #lines }) end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for _, h in ipairs(heads) do vim.api.nvim_buf_set_extmark(buf, ns, h[1] - 1, h[2], { end_col = h[3], hl_group = h[4] }) end
  vim.bo[buf].modifiable, vim.bo[buf].modified, vim.bo[buf].syntax = false, false, 'mail'
  vim.opt_local.number, vim.opt_local.relativenumber, vim.opt_local.wrap, vim.opt_local.linebreak = false, false, true, true
  vim.opt_local.foldmethod, vim.opt_local.foldenable, vim.opt_local.foldtext = 'manual', true, ''
  vim.opt_local.fillchars:append({ fold = ' ' })
  for _, f in ipairs(folds) do vim.cmd(('%d,%dfold'):format(f[1], f[2])) end
  vim.keymap.set('n', 'q', '<C-w>p', { buffer = buf, desc = 'back to the threads' })
end

local function thread_at() return (vlens.split(vim.api.nvim_get_current_line()) or ''):match('^%d+%.(%x+)$') end

-- The window right of the threads showing `thread`, opened if need be.
local function show(thread)
  local win = vim.t.mail_pane
  if not (win and vim.api.nvim_win_is_valid(win)) then
    win = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, { split = 'right', win = 0 })
    vim.t.mail_pane = win
  end
  if thread and vim.w[win].mail_thread ~= thread then
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.api.nvim_win_set_buf(win, buf)
    pcall(vim.api.nvim_buf_set_name, buf, 'notmuch-thread://' .. thread)
    vim.api.nvim_win_call(win, function() render(buf, thread) end)
    vim.w[win].mail_thread = thread
  end
  return win
end

local timer = assert(vim.uv.new_timer())

function M.setup()
  local function highlights()
    vim.api.nvim_set_hl(0, 'MailUnread', { bold = true, default = true })
    vim.api.nvim_set_hl(0, 'MailPeriod', { fg = vim.api.nvim_get_hl(0, { name = 'Comment', link = false }).fg, italic = true, default = true })
  end
  highlights()
  vim.api.nvim_create_autocmd('ColorScheme', { callback = highlights })
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('mail', { clear = true }),
    pattern = 'notmuch',
    callback = function(ev)
      vim.opt_local.number, vim.opt_local.relativenumber, vim.opt_local.wrap, vim.opt_local.cursorline = false, false, false, true
      local function map(mode, lhs, rhs, desc) vim.keymap.set(mode, lhs, rhs, { buffer = ev.buf, desc = desc }) end
      map('n', '<CR>', function()
        local thread = thread_at()
        if not thread then return end
        vim.api.nvim_set_current_win(show(thread))
        pcall(notmuch, { 'tag', '-unread', '--', 'thread:' .. thread })
        vlens.refresh(M.source)
      end, 'read the thread')
      map('n', 'ga', function() archive(vim.fn.line('.'), vim.fn.line('.') + vim.v.count1 - 1) end, 'archive')
      map('x', 'ga', function()
        local a, b = vim.fn.line('v'), vim.fn.line('.')
        vim.cmd('normal! \27')
        archive(math.min(a, b), math.max(a, b))
      end, 'archive')
      map('n', 'gs', sync, 'sync with the server')
      vim.api.nvim_create_autocmd('CursorMoved', { buffer = ev.buf, callback = function()
        timer:stop()
        timer:start(50, 0, vim.schedule_wrap(function()
          if vim.bo.filetype == 'notmuch' and thread_at() then show(thread_at()) end
        end))
      end })
    end,
  })
  M.source = vlens.source({ scheme = 'notmuch', load = load, plan = plan })
end

M.show = show

return M
