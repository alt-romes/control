-- control:// buffers against test/server.py, never the real dashboard; needs websocat:
-- VLENS=~/Developer/vlens.nvim nvim --headless --clean -u NONE -l test/dashboard.lua
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local port = 40000 + math.random(9999)
local server = vim.system({ 'python3', '-I', 'test/server.py', tostring(port), dir })
vim.g.control_dashboard_url = 'http://127.0.0.1:' .. port
vim.opt.rtp:prepend(assert(vim.env.VLENS, 'VLENS: the vlens.nvim directory'))
vim.opt.rtp:prepend('.')
vim.o.showmode, vim.o.report = false, 9999
vim.cmd.runtime('plugin/control-dashboard.lua')

local function eq(got, want, what)
  if not vim.deep_equal(got, want) then error(('%s\n  got  %s\n  want %s'):format(what or '', vim.inspect(got), vim.inspect(want)), 2) end
end

local run = 'aaaaaaaa-1111-2222-3333-444444444444'
local function system(requests)
  return {
    summary = { connected = true, status = 'bad', bad = 1, waiting = #requests },
    actions = { { topic = 'trigger/backup' } },
    requests = requests,
    nodes = {
      { id = 'system/mac', status = 'fine', problems = {}, ticks = { 'fine' } },
      { id = 'healthcheck/web', status = 'bad', problems = { 'Down for 5m.' }, ticks = { 'fine', 'bad' },
        latest = { label = 'Checked', start = '2026-11-28T10:00:00Z' } },
      { id = '?trigger/x', status = 'ghost' },
    },
    edges = {},
  }
end
local ship = { run = run, index = 0, label = 'Ship 3 orders?', topic = 'trigger/ship', from = 'kanjideck/fulfil', asked = '2026-11-28T10:00:00Z' }
local function serve(name, value) vim.fn.writefile({ vim.json.encode(value) }, dir .. '/' .. name) end
-- What was POSTed: each { path, body }.
local function posts()
  local ls = vim.fn.filereadable(dir .. '/posts') == 1 and vim.fn.readfile(dir .. '/posts') or {}
  return vim.tbl_map(function(l)
    local path, body = l:match('^(%S+) (.*)$')
    return { path, vim.json.decode(body) }
  end, ls)
end

vim.wait(5000, function() return vim.system({ 'curl', '-s', vim.g.control_dashboard_url .. '/x' }):wait().code == 0 end)

local failed, ran = 0, 0
local function test(name, f)
  ran = ran + 1
  serve('system.json', system({ ship }))
  serve('topic.json', { topic = 'kanjideck/fulfil', runs = { { id = run, label = 'Fulfilled', health = 'waiting', start = '2026-11-28T10:00:00Z', problems = {}, sends = { ship } } } })
  vim.fn.delete(dir .. '/posts')
  local ok, e = pcall(f)
  if not ok then
    failed = failed + 1
    print('FAIL ' .. name .. ': ' .. tostring(e))
  end
  vim.cmd('silent! %bwipeout!')
end

local function texts() return vim.tbl_map(function(l) return select(3, require('vlens').split(l)) end, vim.api.nvim_buf_get_lines(0, 0, -1, false)) end
local function at(text)
  for i, l in ipairs(texts()) do
    if l:find(text, 1, true) then return vim.api.nvim_win_set_cursor(0, { i, 0 }) end
  end
  error('no line with ' .. text)
end
local function keys(k) vim.api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function retype(text)
  local l = vim.api.nvim_get_current_line()
  vim.api.nvim_set_current_line(l:match('^/%S+ %s*') .. text)
end
local function write(answer)
  pcall(vim.cmd.write)
  vim.wait(20, function() return false end)
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative == '' then return nil end
  local shown = vim.tbl_map(vim.trim, vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false))
  if answer then keys(answer) end
  return vim.list_slice(shown, 1, #shown - 2)
end
local function errors() return vim.tbl_map(function(d) return { d.lnum + 1, d.message } end, vim.diagnostic.get(0)) end

test('the overview: requests, triggers, and topics worst first with their problems', function()
  vim.cmd('Control')
  eq(texts(), {
    'control: connected · bad · 1 bad · 1 waiting', '',
    '## Requests', '- [ ] Ship 3 orders?', '',
    '## Triggers', '- [ ] trigger/backup', '',
    '## Topics', '✗ healthcheck/web', 'Down for 5m.', '✓ system/mac',
  })
end)

test('a request ticked is sent, one removed dismisses its run', function()
  vim.cmd('Control')
  at('Ship 3 orders?')
  retype('- [x] Ship 3 orders?')
  eq(write('y'), { 'send trigger/ship, as kanjideck/fulfil asked' })
  eq(posts(), { { '/api/send', { run = run, index = 0 } } })
  vim.fn.delete(dir .. '/posts')
  at('Ship 3 orders?')
  keys('dd')
  eq(write('y'), { 'dismiss the run of kanjideck/fulfil that asked: Ship 3 orders?' })
  eq(posts(), { { '/api/dismiss', { run = run } } })
end)

test('a trigger ticked is sent with what follows its topic', function()
  vim.cmd('Control')
  at('trigger/backup')
  retype('- [x] trigger/backup now please')
  eq(write('y'), { 'send trigger/backup with now please' })
  eq(posts(), { { '/api/trigger', { topic = 'trigger/backup', content = 'now please' } } })
end)

test('topics and their problems are read-only', function()
  vim.cmd('Control')
  at('Down for 5m.')
  keys('dd')
  eq(write('y'), nil)
  eq(errors(), { { 11, 'read-only line removed' } })
end)

test('a request only gets ticked, and nothing is added', function()
  vim.cmd('Control')
  at('Ship 3 orders?')
  retype('- [ ] Ship 4 orders?')
  keys('Go- [ ] something new<esc>')
  eq(write('y'), nil)
  eq(errors(), { { 4, 'tick it, [x], to send it, or remove it to dismiss its run' }, { 13, 'nothing can be added to the dashboard' } })
  eq(posts(), {})
end)

test('a topic shows its runs, with their requests, the same as the overview\'s', function()
  vim.cmd('Control kanjideck/fulfil')
  eq(texts(), { 'kanjideck/fulfil', '', '? Fulfilled', '- [ ] Ship 3 orders?' })
  local topic = vim.api.nvim_get_current_buf()
  vim.cmd('Control')
  vim.cmd.buffer(topic)
  at('Ship 3 orders?')
  retype('- [x] Ship 3 orders?')
  eq(write('y'), { 'send trigger/ship, as kanjideck/fulfil asked' })
end)

test('a failed run shows why, and the end of its log', function()
  serve('topic.json', { topic = 'script/ship', log = 'CTT rejected a row\n', runs = {
    { id = run, label = 'ship', health = 'bad', start = '2026-11-28T10:00:00Z', success = false,
      problems = { 'Failed: An exception occurred' }, result = 'callProcess: upload (exit 1)\nfailed' } } })
  vim.cmd('Control script/ship')
  eq(texts(), { 'script/ship', '', '✗ ship', 'Failed: An exception occurred', 'callProcess: upload (exit 1)', 'failed', '', '## Log', 'CTT rejected a row' })
end)

test('a refusal is reported, and the edits kept', function()
  serve('system.json', system({ vim.tbl_extend('force', ship, { run = 'refused0-1111-2222-3333-444444444444', label = 'refuse' }) }))
  vim.cmd('Control')
  at('refuse')
  retype('- [x] refuse')
  local said = {}
  local notify = vim.notify
  vim.notify = function(msg) table.insert(said, msg) end
  write('y')
  vim.notify = notify
  eq(said, { "control: This trigger doesn't wait to be sent.; nothing written, edits kept" })
  eq(vim.bo.modified, true)
end)

test('the buffers are redrawn when the dashboard says something changed', function()
  vim.cmd('Control')
  vim.wait(1000, function() return false end)
  serve('system.json', system({}))
  vim.fn.writefile({ '{"status":"fine"}' }, dir .. '/push')
  eq(vim.wait(3000, function() return not vim.tbl_contains(texts(), '- [ ] Ship 3 orders?') end), true)
end)

test('K shows all about the line, and <cr> opens its topic', function()
  vim.cmd('Control')
  at('Ship 3 orders?')
  keys('K')
  eq(vim.api.nvim_win_get_config(0).title[1][1], ' - [ ] Ship 3 orders? ')
  vim.cmd.close()
  keys('<cr>')
  eq(vim.api.nvim_buf_get_name(0), 'control://kanjideck/fulfil')
end)

print(('%d/%d passed'):format(ran - failed, ran))
server:kill(15)
vim.fn.delete(dir, 'rf')
vim.cmd(failed == 0 and 'qa!' or 'cq!')
