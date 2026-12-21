-- cob:// buffers against a stub cobsh that serves fields and records the commands it runs:
-- VLENS=~/Developer/vlens.nvim nvim --headless --clean -u NONE -l test/cob.lua
local stub = vim.fn.tempname()
vim.fn.mkdir(stub, 'p')
vim.fn.writefile({
  '#!/bin/sh',
  'while [ $# -gt 0 ]; do case $1 in -c) shift 2;; -d) def=$2; shift 2;; *) break;; esac; done',
  'if [ "$1" = json ]; then exec cat "$STUB/$def.json"; fi',
  'if [ "$1" = search ] && [ "$3" = --json ]; then printf "%s\\n" "$2" > "$STUB/query"; exec cat "$STUB/$def.search"; fi',
  'if [ -f "$STUB/fail.$1" ]; then cat "$STUB/fail.$1" >&2; exit 1; fi',
  'if [ "$1" = delete ] && [ "$(head -n 1)" != yes ]; then echo Aborted; exit; fi',
  'printf "%s\\n" "$@" "" >> "$STUB/$def.ran"',
  [[if [ "$1" = new ]; then n=$(cat "$STUB/next"); echo $((n + 1)) > "$STUB/next"]],
  [[  sed 's/]$/,{"id":"'"$n"'","name":"x","mandatory":false,"duplicable":false,"description":"","fields":[]}]/' "$STUB/$def.json" > "$STUB/$def.tmp"]],
  [[  mv "$STUB/$def.tmp" "$STUB/$def.json"; fi]],
}, stub .. '/cobsh')
vim.fn.setfperm(stub .. '/cobsh', 'rwxr-xr-x')
vim.env.STUB, vim.g.cobsh = stub, stub .. '/cobsh'
vim.opt.rtp:prepend(assert(vim.env.VLENS, 'VLENS: the vlens.nvim directory'))
vim.opt.rtp:prepend('.')
vim.o.showmode, vim.o.report = false, 9999
vim.cmd.runtime('plugin/cob.lua')

local notes = {}
vim.notify = function(msg) table.insert(notes, msg) end

local function eq(got, want, what)
  if not vim.deep_equal(got, want) then error(('%s\n  got  %s\n  want %s'):format(what or '', vim.inspect(got), vim.inspect(want)), 2) end
end

local function file(name, lines)
  if lines then return vim.fn.writefile(lines, stub .. '/' .. name) end
  return vim.fn.filereadable(stub .. '/' .. name) == 1 and vim.fn.readfile(stub .. '/' .. name) or nil
end

-- Serves the definition's fields as cobsh json, each given as { id, depth, 'Name*+ [condition]: description' },
-- subfields right after their parent.
local function fields(def, fs)
  local top, last = {}, {}
  for _, f in ipairs(fs) do
    local name, flags, cond, desc = f[3]:match('^(.-)([*+]*) %[(.-)%]:%s?(.*)$')
    if not name then name, flags, desc = f[3]:match('^(.-)([*+]*):%s?(.*)$') end
    local field = { id = f[1], name = name, mandatory = flags:find('*', 1, true) ~= nil, duplicable = flags:find('+', 1, true) ~= nil, condition = cond, description = desc, fields = {} }
    table.insert(f[2] == 0 and top or last[f[2] - 1].fields, field)
    last[f[2]] = field
  end
  file(def .. '.json', { vim.json.encode(top) })
end

local failed, ran = 0, 0
local function test(name, f)
  ran = ran + 1
  for _, n in ipairs({ 'fail.new', '341.ran', '342.ran' }) do vim.fn.delete(stub .. '/' .. n) end
  file('next', { '100' })
  fields('341', { { '1', 0, 'Email*: $instanceLabel' }, { '2', 1, 'Confirmed: $[Yes,No]' }, { '3', 0, 'Name:' } })
  fields('342', { { '7', 0, 'Title:' } })
  file('341.search', { vim.json.encode({ definition = 'Clients', total = 3, instances = {
    { id = '50', label = 'a@x.pt', description = { { name = 'Name', value = 'Alice' } } },
    { id = '51', label = '', description = { { name = 'Name', value = 'Bob\nJr' } } },
  } }) })
  notes = {}
  local ok, e = pcall(f)
  if not ok then
    failed = failed + 1
    print('FAIL ' .. name .. ': ' .. tostring(e))
  end
  vim.cmd('silent! %bwipeout!')
end

-- The arguments of each command run on the definition.
local function commands(def)
  local cmds, cmd = {}, {}
  for _, l in ipairs(file(def .. '.ran') or {}) do
    if l == '' then cmds[#cmds + 1], cmd = cmd, {} else cmd[#cmd + 1] = l end
  end
  return cmds
end

local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
local function set(lnum, text) vim.api.nvim_buf_set_lines(0, lnum - 1, lnum, false, { text }) end
local function keys(k) vim.api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
-- Writes, answering the confirmation, and returns what it showed, if it did.
local function write(answer)
  pcall(vim.cmd.write)
  vim.wait(20, function() return false end)
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(win).relative == '' then return nil end
  local shown = vim.tbl_map(vim.trim, vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false))
  if answer then keys(answer) end
  return vim.list_slice(shown, 1, #shown - 2)
end
local function errors(buf)
  return vim.tbl_map(function(d) return { d.lnum + 1, d.message } end, vim.diagnostic.get(buf or 0))
end

test('fields are lines with their ids hidden, indented under their parent', function()
  vim.cmd.edit('cob://341')
  eq(lines(), { '/1 Email*: $instanceLabel', '/2   Confirmed: $[Yes,No]', '/3 Name:' })
end)

test('edits and new fields are commands, run after confirming them', function()
  vim.cmd.edit('cob://341')
  set(3, '/3 Name: x')
  keys('2Go  New+:<esc>')
  eq(write('y'), { 'cobsh -d 341', 'new New --duplicable --after 2', 'field 3 --desc x' })
  eq(commands('341'), { { 'new', 'New', '--duplicable', '--after', '2' }, { 'field', '3', '--desc', 'x' } })
end)

test('an edit is the granular modifications of the field', function()
  vim.cmd.edit('cob://341')
  set(1, '/1 Mail: $text Some email')
  eq(write('y'), { 'cobsh -d 341', "field 1 --name Mail --optional --remove '$instanceLabel' --add '$text' --desc 'Some email'" })
  eq(commands('341'), { { 'field', '1', '--name', 'Mail', '--optional', '--remove', '$instanceLabel', '--add', '$text', '--desc', 'Some email' } })
end)

test('a condition is in brackets before the colon, set with --if and removed with --always', function()
  fields('342', { { '7', 0, 'Title: $text' }, { '8', 0, 'Kind* [Title=A || Title=B]: $[x: y,z]' } })
  vim.cmd.edit('cob://342')
  eq(lines(), { '/7 Title: $text', '/8 Kind* [Title=A || Title=B]: $[x: y,z]' })
  set(1, '/7 Title [=Yes]: $text')
  set(2, '/8 Kind* []: $[x: y,z]')
  keys('GoNew+ [Title=C]:<esc>')
  eq(write('y'), { 'cobsh -d 342', "field 7 --if '=Yes'", 'field 8 --always', "new New --duplicable --if 'Title=C' --after 8" })
  eq(commands('342'), { { 'field', '7', '--if', '=Yes' }, { 'field', '8', '--always' }, { 'new', 'New', '--duplicable', '--if', 'Title=C', '--after', '8' } })
end)

test('a copied field keeps its condition', function()
  fields('342', { { '7', 0, 'Title [=Yes]:' } })
  vim.cmd.edit('cob://342')
  keys('yyp')
  eq(write('n'), { 'cobsh -d 342', "new Title --if '=Yes' --after 7" })
end)

test('reordering the keywords changes nothing', function()
  fields('342', { { '7', 0, 'Title: $text $readonly' } })
  vim.cmd.edit('cob://342')
  set(1, '/7 Title: $readonly $text')
  eq(write('y'), nil)
  eq(commands('342'), {})
end)

test('a repeated keyword is added and removed once per occurrence', function()
  fields('342', { { '7', 0, 'Title: $text $text $readonly' } })
  vim.cmd.edit('cob://342')
  set(1, '/7 Title: $text $readonly $readonly')
  eq(write('y'), { 'cobsh -d 342', "field 7 --remove '$text' --add '$readonly'" })
end)

test('keywords are what cob-hs parses as keywords', function()
  fields('342', { { '7', 0, 'Total: $number, in euros $auto.number $[Very good,Bad]' } })
  vim.cmd.edit('cob://342')
  set(1, '/7 Total: $number, in dollars $auto.number $[Very good,Bad]')
  eq(write('y'), { 'cobsh -d 342', "field 7 --desc ', in dollars'" })
end)

test('reordering moves only what is out of order', function()
  vim.cmd.edit('cob://341')
  keys('GddggP')
  eq(write('n'), { 'cobsh -d 341', 'move 1 --after 3' })
  eq(commands('341'), {})
end)

test('a field moves under another field, or to the top', function()
  vim.cmd.edit('cob://341')
  keys('Gdd2Gp')
  set(2, '/2 Confirmed: $[Yes,No]')
  set(3, '/3   Name:')
  eq(write('n'), { 'cobsh -d 341', 'move 2 --after 1', 'move 3 --under 2' })
end)

test('a copied field, with its subfields, is new fields', function()
  vim.cmd.edit('cob://341')
  keys('gg2yyGp')
  eq(write('y'), { 'cobsh -d 341', "new Email --mandatory --add '$instanceLabel' --after 3", "new Confirmed --add '$[Yes,No]' --under <line 4>" })
  eq(commands('341'), {
    { 'new', 'Email', '--mandatory', '--add', '$instanceLabel', '--after', '3' },
    { 'new', 'Confirmed', '--add', '$[Yes,No]', '--under', '100' },
  })
end)

test('a field moves into a new field', function()
  vim.cmd.edit('cob://341')
  keys('GddggOTop:<esc>p')
  set(2, '/3   Name:')
  eq(write('y'), { 'cobsh -d 341', 'new Top --first', 'move 3 --under <line 1>' })
  eq(commands('341'), { { 'new', 'Top', '--first' }, { 'move', '3', '--under', '100' } })
end)

test('deleting a field deletes its subfields with it', function()
  vim.cmd.edit('cob://341')
  keys('ggdj')
  eq(write('y'), { 'cobsh -d 341', 'delete 1' })
  eq(commands('341'), { { 'delete', '1' } })
end)

test('the changes of each definition run on it', function()
  vim.cmd.edit('cob://341')
  set(3, '/3 Name: x')
  vim.cmd.edit('cob://342')
  set(1, '/7 Title: x')
  eq(write('y'), { 'cobsh -d 341', 'field 3 --desc x', 'cobsh -d 342', 'field 7 --desc x' })
  eq(commands('341'), { { 'field', '3', '--desc', 'x' } })
  eq(commands('342'), { { 'field', '7', '--desc', 'x' } })
end)

test('a field can\'t move to another definition', function()
  vim.cmd.edit('cob://342')
  local other = vim.api.nvim_get_current_buf()
  vim.cmd.edit('cob://341')
  keys('Gdd')
  vim.cmd.buffer(other)
  keys('p')
  eq(write('y'), nil)
  eq(errors(other), { { 2, 'a field can\'t move to another definition' } })
end)

test('a field with a multi-line description can\'t be shown', function()
  fields('342', { { '7', 0, 'Title: one\ntwo' } })
  vim.cmd.edit('cob://342')
  eq(notes, { 'cob: field 7 has a multi-line description' })
end)

test('a line without `Name:` is a mistake on its line', function()
  vim.cmd.edit('cob://341')
  keys('Gonameless<esc>')
  eq(write('y'), nil)
  eq(errors(), { { 4, 'expected `Name: description`' } })
end)

test('a failing command stops the write, saying why', function()
  vim.cmd.edit('cob://341')
  keys('GoNew:<esc>')
  set(3, '/3 Name: x')
  file('fail.new', { 'Field "New" already exists' })
  write('y')
  eq(commands('341'), { { 'field', '3', '--desc', 'x' } })
  eq(notes, { 'cob: Field "New" already exists' })
end)

test('K shows the field, gi the definition, and keywords are highlighted', function()
  vim.cmd.edit('cob://341')
  local function shown(k)
    keys(k)
    local title = vim.api.nvim_win_get_config(0).title
    vim.cmd.close()
    return title and title[1][1]
  end
  eq({ shown('K'), shown('gi') }, { ' Field 1 ', ' Definition 341 ' })
  eq(commands('341'), { { 'field', '1' }, { 'info' } })
  local col = lines()[1]:find('$', 1, true)
  eq(vim.fn.synIDattr(vim.fn.synID(1, col, 1), 'name'), 'CobKeyword')
end)

test('the instances of a definition are listed, read-only, with their labels and descriptions', function()
  vim.cmd.edit('cob://341/instances?name:a*')
  eq(lines(), { '/definition Clients: 2 of 3 instances', '/i50 a@x.pt  Alice', '/i51 #51     Bob ↵ Jr' })
  eq(file('query'), { 'name:a*' })
  vim.cmd.edit('cob://341/instances')
  eq(file('query'), { '*' })
  set(2, '/i50 b@x.pt  Alice')
  eq(write('y'), nil)
  eq(errors(), { { 2, 'only a definition\'s fields can be edited' } })
  vim.cmd.edit({ bang = true })
  keys('GoNew:<esc>')
  eq(write('y'), nil)
  eq(errors(), { { 4, 'only a definition\'s fields can be edited' } })
  eq(commands('341'), {})
end)

test('gl lists the instances of the definition, and gd goes back to its fields', function()
  vim.cmd.edit('cob://341')
  keys('gl')
  eq(vim.api.nvim_buf_get_name(0), 'cob://341/instances')
  keys('gd')
  eq(vim.api.nvim_buf_get_name(0), 'cob://341')
end)

print(('%d/%d passed'):format(ran - failed, ran))
vim.fn.delete(stub, 'rf')
vim.cmd(failed == 0 and 'qa!' or 'cq!')
