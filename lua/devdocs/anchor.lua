-- Where on a page does an entry start? Index paths like
-- "library/zlib#zlib.Compress.copy" point at an HTML anchor, which the
-- converted markdown no longer has. The definition is still recognizable: a
-- heading, a bold term or a table row whose text starts with the entry's name.

local M = {}

-- Words that may precede the name in a definition: "class zlib.Compress".
local QUALIFIERS = {
  class = true, exception = true, async = true, static = true, final = true,
  classmethod = true, staticmethod = true, abstractmethod = true,
  property = true, type = true, awaitable = true,
}

-- Definition text of a line without its markup, plus how strongly the line
-- looks like a definition (2 = heading/bold term, 1 = other), or nil.
-- plain: rendered man output, which has no markup left to go by; there a
-- line after a blank one counts as strong, since wrapped prose can start with
-- the name too.
local function definition(line, plain, after_blank)
  local text = line:match("^%s*(.-)%s*$")
  local rank = 2
  if plain then
    if text:match("%(3%)$") then return nil end -- page header and footer
    rank = after_blank and 2 or 1
  elseif text:match("^#+ ") then
    text = text:gsub("^#+ ", "")
  elseif text:match("^%*%*") then
    text = text:sub(3)
  elseif text:match("^`[^`]+`%s*|") then
    rank = 1
  else
    return nil
  end
  text = text:gsub("[`*]", "")
  -- section numbers: "2.11 – Coroutines"
  text = text:gsub("^[%d.]+ – ", "")
  while true do
    local word, rest = text:match("^(%l+) (.+)$")
    if not (word and QUALIFIERS[word]) then break end
    text = rest
  end
  return text, rank
end

local function starts_with_name(text, name)
  if text:sub(1, #name) ~= name then return false end
  -- a whole name: not string.formatter, not string.format.x
  local after = text:sub(#name + 1)
  return not after:match("^[%w_]") and not after:match("^%.[%w_]")
end

-- First line at or after `from` that defines `name`; headings and bold terms
-- win over table rows.
local function find_definition(defs, name, from)
  local weak
  for _, d in ipairs(defs) do
    if d.row >= from and starts_with_name(d.text, name) then
      if d.rank == 2 then return d.row end
      weak = weak or d.row
    end
  end
  return weak
end

-- First definition that declares the C symbol `name`; its line starts with the
-- return type: "PyObject *PyDate_FromDate(int year, ...)".
local function find_c_declaration(defs, name)
  local weak
  for _, d in ipairs(defs) do
    local head = d.text:match("^[^(]*")
    if head:match("%f[%w_]" .. vim.pesc(name) .. "%s*$") then
      if d.rank == 2 then return d.row end
      weak = weak or d.row
    end
  end
  return weak
end

-- 1-based line of the entry `name` in `lines`, or nil when it isn't found.
-- code_blocks: for rendered man output, its { srow, erow } code regions
-- (markdown has fences instead).
function M.locate(lines, name, code_blocks)
  local plain, in_code = code_blocks ~= nil, {}
  for _, b in ipairs(code_blocks or {}) do
    for row = b.srow, b.erow do in_code[row] = true end
  end
  local defs, in_fence = {}, false
  for row, line in ipairs(lines) do
    if not plain and line:match("^%s*```") then
      in_fence = not in_fence
    elseif not in_fence and not in_code[row] then
      local text, rank = definition(line, plain, not (lines[row - 1] or ""):match("%S"))
      if text and text ~= "" then
        defs[#defs + 1] = { row = row, text = text, rank = rank }
      end
    end
  end

  -- the index writes "name()" where the page has "name (args)"
  local bare = name:gsub("%s*%(%)$", "")
  local row = find_definition(defs, bare, 1)
  if row then return row end

  local c_name = bare:match("^c%.([%w_]+)$")
  if c_name then return find_c_declaration(defs, c_name) end

  -- section titles carry their page's name: "Notes (enum)"
  local title = bare:match("^(.+) %([^()]+%)$")
  if title then return find_definition(defs, title, 1) end

  -- Members are listed under their class by a shorter name:
  -- zlib.Compress.copy is "Compress.copy(...)", or "copy()" below the class.
  local short = bare
  while short:find(".", 1, true) do
    short = short:gsub("^[^.]*%.", "", 1)
    if short == "" then return nil end
    local owner = bare:sub(1, #bare - #short - 1)
    local from = find_definition(defs, owner, 1)
      or find_definition(defs, owner:match("[^.]+$") or owner, 1)
    row = (from and find_definition(defs, short, from)) or find_definition(defs, short, 1)
    if row then return row end
  end
  return nil
end

return M
