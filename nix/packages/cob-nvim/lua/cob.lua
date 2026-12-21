-- cob://<definition id> buffers, edited with vlens. A field is a line
-- `Name*+ [condition]: description`, with its id hidden, indented under its
-- parent; `*` makes it mandatory, `+` duplicable, and the condition, if any,
-- shows it only when it holds. A line without an id is a new
-- field, a field whose line is gone is deleted, moving a line moves the
-- field, also under another, and a copied field, with its subfields, is a
-- new one. `:w` shows the cobsh commands making each change, as the
-- granular modifications of each edited field, and runs them.
--
-- cob://<definition id>/instances[?query] lists the instances of a
-- definition, read-only. gd goes to the definition, and gl to its instances.
local vlens = require('vlens')
local float = require('vlens.float')

local M = {}

-- The output lines of cobsh on definition `def`.
local function cobsh(def, args, input)
  local cmd = { vim.g.cobsh or 'cobsh' }
  if vim.g.cobsh_config then vim.list_extend(cmd, { '-c', vim.g.cobsh_config }) end
  vim.list_extend(cmd, { '-d', def })
  local r = vim.system(vim.list_extend(cmd, args), { text = true, stdin = input }):wait()
  if r.code ~= 0 then error(vim.trim(r.stderr), 0) end
  return vim.split(r.stdout, '\n', { trimempty = true })
end

local function json(lines) return vim.json.decode(table.concat(lines, '\n'), { luanil = { object = true } }) end

-- The definition of the current view.
local function def() return vim.b.cob_definition end

local function flat(s) return (s:gsub('\n', ' ↵ ')) end

local KEYWORDS = { instanceLabel = true, instanceDescription = true, readonly = true, number = true, datetime = true, date = true, time = true, text = true }

-- The keyword at `s` of a description, as cob-hs parses it.
local function keyword(desc, s)
  local w = desc:match('^%$(%a*)', s)
  return desc:match('^%$%b[]', s) or desc:match('^%$ref%b()', s) or desc:match('^%$references%b()', s)
    or KEYWORDS[w] and not desc:sub(s + 1 + #w, s + 1 + #w):match('%w') and '$' .. w
    or desc:match('^%$%S*', s)
end

-- A line `Name*+ [condition]: description` as its name, flags, condition,
-- keywords, and the rest of the description, its blanks collapsed.
local function parse(text)
  local name, flags, cond, desc = text:match('^([^:%[]-)([*+]*)%s*%[([^%]]*)%]:%s?(.*)$')
  if not name then name, flags, desc = text:match('^([^:]-)([*+]*):%s?(.*)$') end
  if not name or name == '' then return nil, 'expected `Name: description`' end
  cond = cond and vim.trim(cond)
  local kws, rest, i = {}, {}, 1
  while true do
    local s = desc:find('$', i, true)
    table.insert(rest, desc:sub(i, (s or 0) - 1))
    if not s then break end
    local k = keyword(desc, s)
    kws[#kws + 1], i = k, s + #k
  end
  return {
    name = name, mandatory = flags:find('*', 1, true) ~= nil, duplicable = flags:find('+', 1, true) ~= nil,
    cond = cond ~= '' and cond or nil, kws = kws, text = vim.trim((table.concat(rest):gsub('%s+', ' '))),
  }
end

-- The cobsh modifications making field `a` (a new one when nil) field `b`.
local function mods(a, b)
  a = a or { name = b.name, mandatory = false, duplicable = false, kws = {}, text = '' }
  local args = {}
  local function add(...) vim.list_extend(args, { ... }) end
  if a.name ~= b.name then add('--name', b.name) end
  if a.mandatory ~= b.mandatory then add(b.mandatory and '--mandatory' or '--optional') end
  if a.duplicable ~= b.duplicable then add(b.duplicable and '--duplicable' or '--single') end
  if a.cond ~= b.cond then if b.cond then add('--if', b.cond) else add('--always') end end
  local na, nb = {}, {}
  for _, k in ipairs(a.kws) do na[k] = (na[k] or 0) + 1 end
  for _, k in ipairs(b.kws) do nb[k] = (nb[k] or 0) + 1 end
  for _, k in ipairs(a.kws) do if na[k] > (nb[k] or 0) then add('--remove', k) na[k] = na[k] - 1 end end
  for _, k in ipairs(b.kws) do if (na[k] or 0) < nb[k] then add('--add', k) na[k] = (na[k] or 0) + 1 end end
  if a.text ~= b.text then add('--desc', b.text) end
  return args
end

-- The fields of definition `def`, each with its depth, subfields right
-- after their parent.
local function fields(def)
  local all = {}
  local function add(fs, depth)
    for _, f in ipairs(fs) do
      f.depth = depth
      table.insert(all, f)
      add(f.fields, depth + 1)
    end
  end
  add(json(cobsh(def, { 'json' })), 0)
  return all
end

local function definition_rows(d)
  local rows = {}
  for _, f in ipairs(fields(d)) do
    if f.description:find('\n') then error(('field %s has a multi-line description'):format(f.id), 0) end
    local text = f.name .. (f.mandatory and '*' or '') .. (f.duplicable and '+' or '') .. (f.condition and ' [' .. f.condition .. ']' or '')
      .. ':' .. (f.description == '' and '' or ' ' .. f.description)
    table.insert(rows, { id = f.id, item = parse(text), text = (' '):rep(2 * f.depth) .. text })
  end
  return rows
end

-- An instance per line, its label and then its description, dimmed.
local function instances_rows(d, query)
  local r = json(cobsh(d, { 'search', query, '--json' }))
  local shown = #r.instances < r.total and #r.instances .. ' of ' or ''
  local rows = { { id = 'definition', text = ('%s: %s%d instance%s'):format(r.definition, shown, r.total, r.total == 1 and '' or 's'), hl = 'Title' } }
  local labels = vim.tbl_map(function(i) return i.label == '' and '#' .. i.id or flat(i.label) end, r.instances)
  local width = math.max(0, unpack(vim.tbl_map(vim.fn.strdisplaywidth, labels)))
  for n, i in ipairs(r.instances) do
    local desc = flat(table.concat(vim.tbl_map(function(x) return x.value end, i.description), '  '))
    local label = desc == '' and labels[n] or labels[n] .. (' '):rep(width - vim.fn.strdisplaywidth(labels[n]) + 2)
    table.insert(rows, { id = 'i' .. i.id, text = label .. desc,
      marks = { { col = #label, end_col = #label + #desc, hl_group = 'Comment' } } })
  end
  return rows
end

local function load(view)
  local d = view.url:match('^(%d+)$') or view.url:match('^(%d+)/instances')
  vim.b[view.buf].cob_definition = d
  local q = view.url:match('^%d+/instances%?(.+)$') or view.url:match('^%d+/instances$') and '*'
  if q then return instances_rows(d, q) end
  if d == view.url then return definition_rows(d) end
  error('expected cob://<definition id>[/instances[?query]]', 0)
end

-- An argument as shown: a field made by this write as its line.
local function show(x)
  if type(x) == 'table' then return x.kind ~= 'item' and ('<line %d>'):format(x.lnum) or x.id end
  return x:match('^[%w-]+$') and x or "'" .. x:gsub("'", [['\'']]) .. "'"
end

-- A cobsh command per operation, placed after the field before it, or
-- first under its parent; an edit changing nothing cobsh can, such as the
-- order of the keywords, is none. Its arguments are strings, and lines for
-- fields. A new field is the one whose id the definition's buffer and the
-- earlier commands haven't shown.
local function plan(ops)
  local actions, errs, last, known = {}, {}, nil, {}
  for _, o in ipairs(ops) do
    local n = o.node
    local at = n.after and { '--after', n.after } or n.parent and { '--under', n.parent } or { '--first' }
    local new = o.kind == 'create' or o.kind == 'copy'
    local f, msg
    if new or o.kind == 'edit' then f, msg = parse(n.text) end
    local args = f and new and vim.list_extend(vim.list_extend({ 'new', f.name }, mods(nil, f)), at)
      or o.kind == 'move' and vim.list_extend({ 'move', n }, at)
      or f and vim.list_extend({ 'field', n }, mods(n.row.item, f))
      or { 'delete', n }
    local url = n.view.url
    if not url:match('^%d+$') then
      table.insert(errs, { node = n, message = 'only a definition\'s fields can be edited' })
    elseif msg then
      table.insert(errs, { node = n, message = msg })
    elseif o.kind == 'move' and o.from.view.url ~= url then
      table.insert(errs, { node = n, message = 'a field can\'t move to another definition' })
    elseif not (o.kind == 'edit' and #args == 2) then
      if url ~= last then
        table.insert(actions, { text = { { 'cobsh -d ' .. url, 'Title' } } })
        last, known[url] = url, {}
        for _, r in ipairs(n.view.rows) do if r.id then known[url][r.id] = true end end
      end
      table.insert(actions, {
        text = { { '  ' .. table.concat(vim.tbl_map(show, args), ' '), o.kind == 'delete' and 'DiagnosticError' or nil } },
        node = new and n or nil,
        run = function(ref)
          cobsh(url, vim.tbl_map(function(x) return type(x) == 'table' and ref(x) or x end, args), o.kind == 'delete' and 'yes\n' or nil)
          if not new then return nil end
          for _, field in ipairs(fields(url)) do
            if not known[url][field.id] then known[url][field.id] = true return field.id end
          end
          error('cobsh made no new field', 0)
        end,
      })
    end
  end
  return actions, errs
end

local function definition()
  local ok, out = pcall(cobsh, def(), { 'info' })
  if not ok then return vim.notify('cob: ' .. out, vim.log.levels.ERROR) end
  float('Definition ' .. def(), out)
end

function M.setup()
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('cob', { clear = true }),
    pattern = 'cob',
    callback = function(ev)
      vim.bo.expandtab, vim.bo.shiftwidth = true, 2
      vim.keymap.set('n', 'gi', definition, { buffer = ev.buf, desc = 'the definition' })
      vim.keymap.set('n', 'gd', function() vim.cmd.edit('cob://' .. def()) end, { buffer = ev.buf, desc = 'the definition\'s fields' })
      vim.keymap.set('n', 'gl', function() vim.cmd.edit('cob://' .. def() .. '/instances') end, { buffer = ev.buf, desc = 'the definition\'s instances' })
      vim.cmd([=[
        syntax match CobKeyword /\$\S\+/
        syntax match CobFlags /[*+]\+\ze\%( \[[^\]]*\]\)\=:/
        syntax match CobCondition /\[[^\]]*\]\ze:/
        highlight default link CobKeyword Type
        highlight default link CobFlags Special
        highlight default link CobCondition PreProc
      ]=])
    end,
  })
  vlens.source({
    scheme = 'cob',
    ordered = true,
    load = load,
    plan = plan,
    info = function(id)
      if vim.api.nvim_buf_get_name(0):match('^cob://%d+$') then return 'Field ' .. id, cobsh(def(), { 'field', id }) end
    end,
  })
end

return M
