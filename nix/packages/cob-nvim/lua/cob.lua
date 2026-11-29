-- cob://<definition id> buffers, edited with vlens. A field is a line
-- `Name*+ [condition]: description`, with its id hidden, indented under its
-- parent; `*` makes it mandatory, `+` duplicable, and the condition, if any,
-- shows it only when it holds. A line without an id is a new
-- field, a field whose line is gone is deleted, moving a line moves the
-- field, also under another, and a copied field, with its subfields, is a
-- new one. `:w` shows the cobsh commands making each change, as the
-- granular modifications of each edited field, and runs them.
local vlens = require('vlens')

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

local function def() return vim.api.nvim_buf_get_name(0):match('^cob://(%d+)$') end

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
  add(vim.json.decode(table.concat(cobsh(def, { 'json' }), '\n'), { luanil = { object = true } }), 0)
  return all
end

local function load(view)
  if not view.url:match('^%d+$') then error('expected cob://<definition id>', 0) end
  local rows = {}
  for _, f in ipairs(fields(view.url)) do
    if f.description:find('\n') then error(('field %s has a multi-line description'):format(f.id), 0) end
    local text = f.name .. (f.mandatory and '*' or '') .. (f.duplicable and '+' or '') .. (f.condition and ' [' .. f.condition .. ']' or '')
      .. ':' .. (f.description == '' and '' or ' ' .. f.description)
    table.insert(rows, { key = f.id, id = f.id, item = parse(text), text = (' '):rep(2 * f.depth) .. text })
  end
  return rows
end

-- An argument as shown: a field made by this write as its line.
local function show(x)
  if type(x) == 'table' then return (x.kind == 'new' or x.copy) and ('<line %d>'):format(x.lnum) or x.key end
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
    local n = o.kind == 'delete' and o.from or o.node
    local at = o.after and { '--after', o.after } or n.parent and { '--under', n.parent } or { '--first' }
    local new = o.kind == 'create' or o.kind == 'copy'
    local f = new and (o.data or parse(n.text))
    local args = new and vim.list_extend(vim.list_extend({ 'new', f.name }, mods(nil, f)), at)
      or o.kind == 'move' and vim.list_extend({ 'move', n }, at)
      or o.kind == 'edit' and vim.list_extend({ 'field', n }, mods(o.item, o.data))
      or { 'delete', n }
    local url = n.view.url
    if o.kind == 'move' and o.from.view.url ~= url then
      table.insert(errs, { node = n, message = 'a field can\'t move to another definition' })
    elseif not (o.kind == 'edit' and #args == 2) then
      if url ~= last then
        table.insert(actions, { text = 'cobsh -d ' .. url, hl = 'Title' })
        last, known[url] = url, {}
        for _, r in ipairs(n.view.rows) do if r.key then known[url][r.key] = true end end
      end
      table.insert(actions, {
        text = '  ' .. table.concat(vim.tbl_map(show, args), ' '),
        hl = o.kind == 'delete' and 'DiagnosticError' or nil,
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

function M.setup()
  vlens.source({
    scheme = 'cob',
    nest = 'items',
    ordered = true,
    load = load,
    parse = parse,
    plan = plan,
    keymaps = {
      { 'K', function()
        local r = vlens.row()
        if r and r.key then vlens.float('Field ' .. r.key, cobsh(def(), { 'field', r.key })) end
      end, 'the field' },
      { 'gi', function() vlens.float('Definition ' .. def(), cobsh(def(), { 'info' })) end, 'the definition' },
    },
    help = {
      'line     Name*+ [condition]: description, where * is mandatory, + duplicable,',
      '         and the field is shown only when the condition, if any, holds',
      'new      a line without an id; indented under a field: a subfield',
      'dd       delete the field, with its subfields',
      'dd, p    move the field, also under another',
      'yy, p    a new field like it, with its subfields',
    },
    on_buffer = function()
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
end

return M
