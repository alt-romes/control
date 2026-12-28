-- notmuch:// buffers against a throwaway notmuch database, never the real one:
-- VLENS=~/Developer/vlens.nvim nvim --headless --clean -u NONE -l test/mail.lua
local dir = vim.fn.tempname()
local mail = dir .. '/mail'
vim.fn.mkdir(mail, 'p')
vim.fn.writefile({ '[database]', 'path=' .. mail, 'hook_dir=' .. dir .. '/nohooks', '[new]', 'tags=unread;inbox;', '[user]', 'primary_email=me@example.com' }, dir .. '/config')
vim.env.NOTMUCH_CONFIG = dir .. '/config'
vim.opt.rtp:prepend(assert(vim.env.VLENS, 'VLENS: the vlens.nvim directory'))
vim.opt.rtp:prepend('.')
vim.o.showmode, vim.o.report = false, 9999
vim.cmd.runtime('plugin/mail.lua')

local function eq(got, want, what)
  if not vim.deep_equal(got, want) then error(('%s\n  got  %s\n  want %s'):format(what or '', vim.inspect(got), vim.inspect(want)), 2) end
end

local function sh(args)
  local r = vim.system(args, { text = true }):wait()
  assert(r.code == 0, r.stderr)
  return r.stdout
end

local function message(n, folder, headers, body)
  vim.fn.writefile(vim.list_extend(vim.list_extend(headers, { 'Message-ID: <' .. n .. '@example.com>', 'Date: Mon, 21 Dec 2026 1' .. n .. ':00:00 +0000', '' }), body),
    ('%s/%s/cur/%d.x,U=%d:2,'):format(mail, folder, n, n))
end

-- Each subject with its tags.
local function tags()
  local r = {}
  for _, t in ipairs(vim.json.decode(sh({ 'notmuch', 'search', '--format=json', '*' }))) do r[t.subject] = t.tags end
  return r
end

-- Each folder's files.
local function files()
  local r = {}
  for _, f in ipairs({ 'Inbox', 'Archive', 'Trash' }) do r[f] = vim.tbl_map(vim.fs.basename, vim.fn.glob(mail .. '/' .. f .. '/cur/*', false, true)) end
  return r
end

local failed, ran = 0, 0
local function test(name, f)
  ran = ran + 1
  vim.fn.delete(mail, 'rf')
  for _, d in ipairs({ 'Inbox', 'Archive', 'Trash' }) do
    for _, s in ipairs({ 'cur', 'new', 'tmp' }) do vim.fn.mkdir(mail .. '/' .. d .. '/' .. s, 'p') end
  end
  message(1, 'Inbox', { 'From: Alice <alice@example.com>', 'To: me@example.com', 'Subject: Hello' }, { 'Hi there.' })
  message(2, 'Inbox', { 'From: Bob <bob@example.com>', 'To: me@example.com', 'Subject: Report', 'MIME-Version: 1.0',
    'Content-Type: multipart/alternative; boundary=b' },
    { '--b', 'Content-Type: text/plain', '', 'The plain report.', '--b', 'Content-Type: text/html', '', '<p>The html report.</p>', '--b--' })
  message(3, 'Inbox', { 'From: Carol <carol@example.com>', 'To: me@example.com', 'Subject: Re: Hello', 'In-Reply-To: <1@example.com>' },
    { 'Hi back.', '', 'On Mon, Alice wrote:', '> Hi', '> there', '> again' })
  message(4, 'Archive', { 'From: Dan <dan@example.com>', 'To: me@example.com', 'Subject: Old' }, { 'Long ago.' })
  sh({ 'notmuch', 'new', '--quiet' })
  local ok, e = pcall(f)
  if not ok then
    failed = failed + 1
    print('FAIL ' .. name .. ': ' .. tostring(e))
  end
  vim.cmd('silent! %bwipeout!')
end

local function texts() return vim.tbl_map(function(l) return select(3, require('vlens').split(l)) end, vim.api.nvim_buf_get_lines(0, 0, -1, false)) end
local function subjects()
  return vim.tbl_filter(function(t) return t ~= '' end, texts())
end
local function at(text)
  for i, l in ipairs(texts()) do
    if l:find(text, 1, true) then return vim.api.nvim_win_set_cursor(0, { i, 0 }) end
  end
  error('no line with ' .. text)
end
local function keys(k) vim.api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
-- Writes, answering the confirmation, and waits for the sync with the server.
local function write(answer)
  pcall(vim.cmd.write)
  vim.wait(20, function() return false end)
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative == '' then return nil end
  local shown = vim.tbl_map(vim.trim, vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false))
  if answer then keys(answer) end
  if vim.list_contains(shown, 'notmuch new') then
    vim.wait(5000, function() return vim.list_contains(texts(), 'Inbox') and not vim.bo.modified end)
    vim.wait(200, function() return false end)
  end
  return vim.list_slice(shown, 1, #shown - 2)
end
local function errors() return vim.tbl_map(function(d) return { d.lnum + 1, d.message } end, vim.diagnostic.get(0)) end

local function pane_lines() return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(vim.t.mail_pane), 0, -1, false) end
local function preview_at(text)
  at(text)
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = 0 })
  vim.wait(1000, function() return pane_lines()[1] == text end)
  eq(pane_lines()[1], text)
end

test('the threads are under a heading per folder', function()
  vim.cmd('Mail')
  eq(subjects(), { 'Inbox', 'Hello', 'Report', 'Archive', 'Old', 'Trash' })
end)

test('the threads are sectioned by when they came', function()
  vim.cmd('Mail')
  local labels = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
    if m[4].virt_lines then table.insert(labels, { m[2] + 1, m[4].virt_lines[1][1][1] }) end
  end
  local label = os.time() - os.time({ year = 2026, month = 12, day = 21, hour = 12 }) < 5 * 86400 and '  This week' or '  December'
  eq(labels, { { 2, label }, { 6, label } })
end)

test('ga archives, moving the mail without its UID', function()
  vim.cmd('Mail')
  at('Hello')
  keys('ga')
  eq(subjects(), { 'Inbox', 'Report', 'Archive', 'Hello', 'Old', 'Trash' })
  eq(write('y'), { 'cd ' .. mail, '# Inbox → Archive: Hello', 'mv Inbox/cur/1.x,U=1:2, Archive/cur/1.x:2,',
    'mv Inbox/cur/3.x,U=3:2, Archive/cur/3.x:2,', 'notmuch new --no-hooks --quiet', 'notmuch new' })
  eq(files(), { Inbox = { '2.x,U=2:2,' }, Archive = { '1.x:2,', '3.x:2,', '4.x,U=4:2,' }, Trash = {} })
  eq(subjects(), { 'Inbox', 'Report', 'Archive', 'Old', 'Hello', 'Trash' })
end)

test('ga on a selection archives every line', function()
  vim.cmd('Mail')
  at('Hello')
  keys('Vjga')
  eq(subjects(), { 'Inbox', 'Archive', 'Hello', 'Report', 'Old', 'Trash' })
end)

test('deleting moves to the trash, and moving back restores', function()
  vim.cmd('Mail')
  at('Report')
  keys('dd')
  at('Old')
  keys('dd')
  at('Inbox')
  keys('p')
  eq(write('y'), { 'cd ' .. mail, '# Archive → Inbox: Old', 'mv Archive/cur/4.x,U=4:2, Inbox/cur/4.x:2,',
    '# Inbox → Trash: Report', 'mv Inbox/cur/2.x,U=2:2, Trash/cur/2.x:2,', 'notmuch new --no-hooks --quiet', 'notmuch new' })
  eq(files(), { Inbox = { '1.x,U=1:2,', '3.x,U=3:2,', '4.x:2,' }, Archive = {}, Trash = { '2.x:2,' } })
end)

test('anything but moving a thread is a mistake', function()
  vim.cmd('Mail')
  at('Hello')
  vim.api.nvim_set_current_line((vim.api.nvim_get_current_line():gsub('Hello', 'Bye')))
  at('Report')
  keys('yy')
  at('Archive')
  keys('p')
  at('Trash')
  keys('dd')
  eq(write(), nil)
  local m = 'a thread only moves under a heading, or to the trash'
  eq(errors(), { { 2, m }, { 6, m }, { 8, m } })
end)

test('the window on the right shows the thread under the cursor, and <CR> reads it there', function()
  vim.cmd('Mail')
  local list = vim.api.nvim_get_current_win()
  preview_at('Report')
  eq(vim.list_slice(pane_lines(), 4), { '', 'The plain report.' })
  eq(tags()['Report'], { 'inbox', 'unread' })
  keys('<CR>')
  eq(vim.api.nvim_get_current_win(), vim.t.mail_pane)
  eq(tags()['Report'], { 'inbox' })
  keys('q')
  eq(vim.api.nvim_get_current_win(), list)
end)

test('read messages and long quotes are folded', function()
  sh({ 'notmuch', 'tag', '-unread', '--', 'id:1@example.com' })
  vim.cmd('Mail')
  preview_at('Hello')
  local lines = pane_lines()
  eq(vim.tbl_map(function(l) return (l:gsub('  ·  .*', '')) end, lines),
    { 'Hello', '', 'Alice  alice@example.com', '', 'Hi there.', '', 'Carol  carol@example.com', '', 'Hi back.', '', 'On Mon, Alice wrote:', '> Hi', '> there', '> again' })
  vim.api.nvim_win_call(vim.t.mail_pane, function()
    eq({ vim.fn.foldclosed(3), vim.fn.foldclosedend(3), vim.fn.foldclosed(7), vim.fn.foldclosed(11), vim.fn.foldclosedend(11) }, { 3, 5, -1, 11, 14 })
  end)
end)

print(('%d/%d passed'):format(ran - failed, ran))
vim.fn.delete(dir, 'rf')
os.exit(failed == 0 and 0 or 1)
