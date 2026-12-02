-- spectra-dots control center panel.
--
-- Sections: workspace layout (Umbriel), palette variant, theme and keymap
-- profile (spectra-dots CLI), text snippets (plugin setting).
-- State comes from `spectra-dots status --json` and `umbriel workspaces --json`;
-- every change goes through the same commands as the keybinds.

local CLI = noctalia.expandPath("~/.local/bin/spectra-dots")
local LAYOUTS = { "scrolling", "dwindle", "master", "stacking" }
local LAYOUT_GLYPHS = {
  scrolling = "layout-columns",
  dwindle = "layout-grid",
  master = "layout-sidebar",
  stacking = "stack-2",
}

local status = nil -- decoded `spectra-dots status --json`
local layout = nil -- layout of the focused workspace
local busy = nil -- label of the running action, if any
local errorText = nil

local function decode(text)
  if text == nil or text == "" then
    return nil
  end
  local ok, value = pcall(noctalia.json.decode, text)
  if ok then
    return value
  end
  return nil
end

local render -- forward declaration

local function refresh()
  noctalia.runAsync({ CLI, "status", "--json" }, function(result)
    if result.exitCode == 0 then
      status = decode(result.stdout)
      errorText = nil
    else
      status = nil
      errorText = noctalia.tr("panel.cli_missing")
    end
    render()
  end)
  noctalia.runAsync({ "umbriel", "workspaces", "--json" }, function(result)
    local list = decode(result.stdout)
    if type(list) == "table" and list.data ~= nil then
      list = list.data
    end
    layout = nil
    if type(list) == "table" then
      for _, ws in ipairs(list) do
        if ws.focused then
          layout = ws.layout
        end
      end
    end
    render()
  end)
end

-- Run a command, then reload the panel state. `label` is shown while it runs.
local function run(argv, label)
  busy = label
  render()
  noctalia.runAsync(argv, function(result)
    busy = nil
    if result.exitCode ~= 0 then
      noctalia.notifyError(noctalia.tr("panel.failed", { action = label }), result.stderr)
    end
    refresh()
  end)
end

local function heading(text)
  return ui.label({ text = text, fontSize = 13, color = "primary" })
end

-- Buttons laid out in rows of `perRow`, the current value highlighted.
local function choices(prefix, values, current, perRow, onPick, glyphs)
  local rows = {}
  local row = {}
  for i, value in ipairs(values) do
    table.insert(row, ui.button({
      key = prefix .. "-" .. value,
      text = value,
      glyph = glyphs and glyphs[value] or nil,
      variant = (value == current) and "primary" or "ghost",
      enabled = busy == nil,
      flexGrow = 1,
      onClick = function()
        if value ~= current then
          onPick(value)
        end
      end,
    }))
    if #row == perRow or i == #values then
      table.insert(rows, ui.row({ gap = 6 }, row))
      row = {}
    end
  end
  return ui.column({ gap = 6 }, rows)
end

local function layoutSection()
  return ui.column({ gap = 6 }, {
    heading(noctalia.tr("panel.layout")),
    choices("layout", LAYOUTS, layout, 2, function(mode)
      run({ "umbriel", "msg", "workspace-set-layout", mode }, noctalia.tr("panel.layout"))
    end, LAYOUT_GLYPHS),
  })
end

local function paletteSection()
  local variants = status and status.palette and status.palette.variants or {}
  if #variants == 0 then
    return nil
  end
  return ui.column({ gap = 6 }, {
    heading(noctalia.tr("panel.palette")),
    choices("palette", variants, status.palette.current, 2, function(v)
      run({ CLI, "palette", "set", v }, noctalia.tr("panel.palette"))
    end),
  })
end

local function themeSection()
  local ids = {}
  for _, t in ipairs(status and status.theme and status.theme.installed or {}) do
    if t.valid then
      table.insert(ids, t.id)
    end
  end
  if #ids == 0 then
    return nil
  end
  return ui.column({ gap = 6 }, {
    heading(noctalia.tr("panel.theme")),
    choices("theme", ids, status.theme.current, 2, function(id)
      run({ CLI, "theme", "apply", id }, noctalia.tr("panel.theme"))
    end),
  })
end

local function keymapSection()
  local profiles = status and status.keymap and status.keymap.profiles or {}
  if #profiles == 0 then
    return nil
  end
  return ui.column({ gap = 6 }, {
    heading(noctalia.tr("panel.keymap")),
    choices("keymap", profiles, status.keymap.current, 2, function(name)
      run({ CLI, "keymap", "apply", name }, noctalia.tr("panel.keymap"))
    end),
  })
end

local function snippetsSection()
  local map = noctalia.getConfig("snippets") or {}
  local names = {}
  for name in pairs(map) do
    table.insert(names, name)
  end
  table.sort(names)
  local items = { heading(noctalia.tr("panel.snippets")) }
  if #names == 0 then
    table.insert(items, ui.button({
      text = noctalia.tr("snippets.empty_hint"),
      glyph = "settings",
      variant = "ghost",
      onClick = function()
        noctalia.openSettings()
      end,
    }))
  end
  for _, name in ipairs(names) do
    table.insert(items, ui.button({
      key = "snippet-" .. name,
      text = name,
      glyph = "clipboard-text",
      variant = "ghost",
      tooltip = map[name],
      onClick = function()
        if noctalia.copyToClipboard(map[name], "text/plain") then
          noctalia.notify(noctalia.tr("snippets.copied"), name)
          panel.close()
        end
      end,
    }))
  end
  return ui.column({ gap = 4 }, items)
end

render = function()
  local sections = {
    ui.row({ gap = 8, align = "center" }, {
      ui.glyph({ name = "adjustments-horizontal" }),
      ui.label({ text = "Spectra", fontSize = 16, flexGrow = 1 }),
      ui.label({ text = busy and noctalia.tr("panel.busy", { action = busy }) or "", fontSize = 11 }),
    }),
  }
  if errorText ~= nil then
    table.insert(sections, ui.label({ text = errorText, color = "error", maxLines = 3 }))
  end
  for _, section in ipairs({
    layoutSection(),
    paletteSection(),
    themeSection(),
    keymapSection(),
    snippetsSection(),
  }) do
    if section ~= nil then
      table.insert(sections, section)
    end
  end
  panel.render(ui.scroll({ flexGrow = 1 }, {
    ui.column({ gap = 14, padding = 14 }, sections),
  }))
end

function onOpen()
  render()
  refresh()
end

function onConfigChanged()
  render()
end
