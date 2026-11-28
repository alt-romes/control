-- control:// buffers: the control-events dashboard (see ../../../protocol.md),
-- edited with vlens. control:// is the overview: the requests runs made,
-- the triggers offered, and every topic with its health and problems;
-- control://<topic> a topic's latest runs. Topics and runs are read-only.
-- `[x]` on a waiting request sends it, and removing it dismisses its run;
-- `[x]` on a trigger sends it, with whatever follows its topic as content.
-- The buffers follow the dashboard's WebSocket, redrawn when it says so.
local vlens = require('vlens')

local M = {}
local curl, websocat = 'curl', 'websocat'

local function url() return (vim.g.control_dashboard_url or 'http://127.0.0.1:5001'):gsub('/$', '') end

local function http(method, path, body)
  local cmd = { curl, '-sS', '-X', method, '-w', '\n%{http_code}', url() .. path }
  if body then vim.list_extend(cmd, { '-H', 'Content-Type: application/json', '--data-binary', '@-' }) end
  local r = vim.system(cmd, { text = true, stdin = body and vim.json.encode(body) or nil }):wait()
  if r.code ~= 0 then error(vim.trim(r.stderr), 0) end
  local out, status = r.stdout:match('^(.*)\n(%d+)$')
  if status ~= '200' then error(vim.trim(out or r.stdout), 0) end
  return out
end

local function get(path) return vim.json.decode(http('GET', path), { luanil = { object = true, array = true } }) end

local mark = { bad = '✗', waiting = '?', running = '▶', fine = '✓', unseen = '·' }
local hl = { bad = 'DiagnosticError', waiting = 'DiagnosticWarn', running = 'DiagnosticInfo', fine = 'DiagnosticOk', unseen = 'Comment' }
local rank = { bad = 1, waiting = 2, running = 3, fine = 4, unseen = 5 }

-- How long ago a timestamp of the server was.
local function ago(t)
  if not t then return '' end
  local y, m, d, H, M, S = t:match('(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)')
  local s = os.time() - os.time({ year = y, month = m, day = d, hour = H, min = M, sec = S, isdst = false })
    - (os.time() - os.time(os.date('!*t')))
  for _, u in ipairs({ { 86400, 'd' }, { 3600, 'h' }, { 60, 'm' } }) do
    if s >= u[1] then return math.floor(s / u[1]) .. u[2] .. ' ago' end
  end
  return 'now'
end

local function comment(s) return { '  ' .. s, 'Comment' } end

-- A request a run made, under `indent`: waiting, or sent and read-only.
local function request(r, indent)
  local row = { key = ('send %s %d'):format(r.run, r.index), id = r.run:sub(1, 8) .. '.' .. r.index, item = r }
  if r.sent then
    row.text, row.readonly, row.hl = indent .. '- [x] ' .. r.label, true, 'Comment'
    row.virt = { comment('sent ' .. ago(r.sent.at)) }
  else
    row.text, row.virt = indent .. '- [ ] ' .. r.label, { comment(r.from), comment(ago(r.asked)) }
  end
  return row
end

local function problems(rows, ps)
  for _, p in ipairs(ps or {}) do table.insert(rows, { text = '    ' .. p, hl = 'DiagnosticError' }) end
end

local function overview()
  local s = get('/api/system')
  local sum = s.summary
  local rows = {
    { text = ('control: %s · %s · %d bad · %d waiting'):format(sum.connected and 'connected' or 'disconnected', sum.status, sum.bad, sum.waiting),
      hl = sum.connected and hl[sum.status] or 'DiagnosticError' },
  }
  local function heading(text, place, none, n)
    table.insert(rows, { text = '' })
    table.insert(rows, { text = text, place = place, hl = 'Title', virt_lines = n == 0 and { { comment(none) } } or nil })
  end
  heading('## Requests', 'requests', 'Nothing asked', #s.requests)
  for _, r in ipairs(s.requests) do table.insert(rows, request(r, '')) end
  heading('## Triggers', 'triggers', 'Nothing to send', #s.actions)
  for _, a in ipairs(s.actions) do
    table.insert(rows, { key = 'trigger ' .. a.topic, item = a, text = '- [ ] ' .. a.topic, virt = a.last and { comment('sent ' .. ago(a.last.at)) } })
  end
  local nodes = vim.tbl_filter(function(n) return rank[n.status] ~= nil end, s.nodes)
  table.sort(nodes, function(a, b)
    if a.status ~= b.status then return rank[a.status] < rank[b.status] end
    return a.id < b.id
  end)
  heading('## Topics', 'topics', 'None seen', #nodes)
  for _, n in ipairs(nodes) do
    local virt = { { '  ' } }
    for _, t in ipairs(n.ticks or {}) do table.insert(virt, { '▮', hl[t] or 'Comment' }) end
    if n.latest then vim.list_extend(virt, { comment(n.latest.label or ''), comment(ago(n.latest['end'] or n.latest.start)) }) end
    table.insert(rows, { key = 'node ' .. n.id, item = n, readonly = true, text = mark[n.status] .. ' ' .. n.id, hl = hl[n.status], virt = virt })
    problems(rows, n.problems)
  end
  return rows
end

local function topic(t)
  local d = get('/api/topic?topic=' .. vim.uri_encode(t))
  local rows = { { text = t, hl = 'Title' }, { text = '' } }
  for _, r in ipairs(d.runs) do
    table.insert(rows, {
      key = 'run ' .. r.id, id = r.id:sub(1, 8), item = r, readonly = true,
      text = mark[r.health] .. ' ' .. (r.label and r.label ~= '' and r.label or r.topic),
      hl = hl[r.health], virt = { comment(ago(r['end'] or r.start)), comment(r.summary or '') },
    })
    problems(rows, r.problems)
    for _, s in ipairs(r.sends or {}) do table.insert(rows, request(s, '    ')) end
  end
  if d.log then
    vim.list_extend(rows, { { text = '' }, { text = '## Log', place = 'log', hl = 'Title' } })
    for _, l in ipairs(vim.split(vim.trim(d.log), '\n')) do table.insert(rows, { text = l, hl = 'Comment' }) end
  end
  return rows
end

local function load(view) return view.url == '' and overview() or topic(view.url) end

local function parse(text)
  local m, rest = text:match('^%- %[(.)%]%s*(.*)$')
  if not m then return nil, 'expected `- [ ] ...`' end
  return { mark = m:lower(), text = rest }
end

-- Sends the requests and triggers ticked, and dismisses the runs of the requests removed.
local function plan(ops)
  local actions, errs, dismissed = {}, {}, {}
  local function err(n, msg) table.insert(errs, { node = n, message = msg }) end
  local function post(text, path, body) table.insert(actions, { text = text, run = function() http('POST', path, body) end }) end
  for _, o in ipairs(ops) do
    local n, it, d = o.node, o.item, o.data
    local kind = o.key and o.key:match('^%S+')
    if o.kind == 'create' or o.kind == 'copy' then
      err(n, 'nothing can be added to the dashboard')
    elseif o.kind == 'move' then
      err(n, 'nothing moves on the dashboard')
    elseif o.kind == 'delete' and kind == 'send' then
      if not dismissed[it.run] then
        dismissed[it.run] = true
        post(('dismiss the run of %s that asked: %s'):format(it.from, it.label), '/api/dismiss', { run = it.run })
      end
    elseif o.kind == 'delete' then
      err(o.from, 'a trigger stays offered')
    elseif kind == 'send' then
      if d.mark ~= 'x' or d.text ~= it.label then
        err(n, 'tick it, [x], to send it, or remove it to dismiss its run')
      else
        post(('send %s, as %s asked'):format(it.topic, it.from), '/api/send', { run = it.run, index = it.index })
      end
    else
      local content = d.text:match('^' .. vim.pesc(it.topic) .. '%s*(.*)$')
      if d.mark ~= 'x' or not content then
        err(n, 'tick it, [x], to send it, with any content after its topic')
      else
        post(('send %s%s'):format(it.topic, content ~= '' and ' with ' .. content or ''), '/api/trigger',
          { topic = it.topic, content = content ~= '' and content or nil })
      end
    end
  end
  return actions, errs
end

-- Redraws the buffers whenever the dashboard's WebSocket says something
-- changed, reconnecting while there are control:// buffers.
local watching
local function watch()
  if watching or vim.g.control_dashboard_watch == false then return end
  watching = vim.system({ websocat, (url():gsub('^http', 'ws')) .. '/' }, {
    stdin = true,
    stdout = function(_, data) if data then vim.schedule(function() vlens.refresh('control') end) end end,
  }, function()
    watching = nil
    vim.defer_fn(function()
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_get_name(b):match('^control://') then return watch() end
      end
    end, 5000)
  end)
end

local function open(t) vim.cmd.edit('control://' .. (t or '')) end

function M.setup()
  vlens.source({
    scheme = 'control',
    nest = 'parts',
    load = load,
    parse = parse,
    plan = plan,
    on_buffer = watch,
    keymaps = {
      { '<cr>', function()
        local r = vlens.row()
        local it = r and r.item
        if it and it.id and r.key:match('^node ') then open(it.id) elseif it and it.from then open(it.from) end
      end, 'the topic of the line' },
      { '-', function() open() end, 'the overview' },
      { 'K', function()
        local r = vlens.row()
        if r and r.item then vlens.float(r.key, vim.split(vim.inspect(r.item), '\n')) end
      end, 'all about the line' },
    },
    help = {
      '[x]      on a waiting request: send it; on a trigger: send it, with what follows its topic',
      'dd       on a waiting request: dismiss its run',
    },
  })
end

M.open = open

return M
