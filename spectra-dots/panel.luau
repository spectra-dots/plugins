-- spectra-dots control center panel.
--
-- Sections: workspace layout (Umbriel), palette variant, theme and keymap
-- profile (spectra-dots CLI), key menu slots (Mod+A apps, Mod+D scratchpads,
-- stored in ~/.config/umbriel/user.toml), text snippets (plugin setting).
-- State comes from `spectra-dots status --json`, `spectra-dots slot list --json`
-- and `umbriel workspaces --json`; every change goes through the same commands
-- as the keybinds and the CLI.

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
local slots = nil -- decoded `spectra-dots slot list --json`
local busy = nil -- label of the running action, if any
local errorText = nil

-- Menu editor (collapsed by default) and its form fields. Inputs are
-- uncontrolled (the host keeps their text): bumping `formGen` gives them new
-- keys, so they are rebuilt empty after a submit.
local showMenus = false
local formGen = 0
local form = {
  appKey = "",
  appCmd = "",
  appFloating = false,
  padKey = "",
  padChoice = nil, -- selected scratchpad name, or the "new" entry
  padName = "",
  padSpawn = "",
  padAppId = "",
}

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
  noctalia.runAsync({ CLI, "slot", "list", "--json" }, function(result)
    slots = (result.exitCode == 0) and decode(result.stdout) or nil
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

-- One existing slot: key, action, and a remove button for user.toml slots.
local function slotRow(menu, slot)
  return ui.row({ gap = 8, align = "center" }, {
    ui.label({ text = slot.key, width = 64, color = "primary" }),
    ui.label({ text = slot.action, flexGrow = 1, maxLines = 1, fontSize = 12 }),
    ui.button({
      glyph = "x",
      variant = "ghost",
      visible = slot.user == true,
      enabled = busy == nil,
      tooltip = noctalia.tr("menus.remove"),
      onClick = function()
        local argv = { CLI, "slot", "remove", menu, slot.key }
        if menu == "scratch" then
          -- Drop the scratchpad itself when no other keybind uses it.
          table.insert(argv, "--purge")
        end
        run(argv, noctalia.tr("menus.title"))
      end,
    }),
  })
end

local function slotList(menu)
  local rows = {}
  local list = slots and slots.menus and slots.menus[menu] or {}
  for _, slot in ipairs(list) do
    table.insert(rows, slotRow(menu, slot))
  end
  return ui.column({ gap = 2 }, rows)
end

-- Text field bound to `form[field]` (value only seeds the field).
local function input(field, placeholder, width)
  return ui.input({
    key = field .. "-" .. formGen,
    value = form[field],
    placeholder = placeholder,
    width = width,
    flexGrow = (width == nil) and 1 or nil,
    onChange = function(text)
      form[field] = text
    end,
  })
end

local function addButton(onClick)
  return ui.button({
    text = noctalia.tr("menus.add"),
    glyph = "plus",
    variant = "primary",
    enabled = busy == nil,
    onClick = onClick,
  })
end

local function appsEditor()
  return ui.column({ gap = 6 }, {
    ui.label({ text = noctalia.tr("menus.apps"), fontSize = 12 }),
    slotList("apps"),
    ui.row({ gap = 6, align = "center" }, {
      input("appKey", noctalia.tr("menus.key"), 64),
      input("appCmd", noctalia.tr("menus.command")),
    }),
    ui.row({ gap = 6, align = "center" }, {
      ui.toggle({
        checked = form.appFloating,
        onChange = function(v)
          form.appFloating = (v == "true")
        end,
      }),
      ui.label({ text = noctalia.tr("menus.floating"), flexGrow = 1, fontSize = 12 }),
      addButton(function()
        local argv = { CLI, "slot", "set-app", form.appKey, form.appCmd }
        if form.appFloating then
          table.insert(argv, "--floating")
        end
        form.appKey, form.appCmd = "", ""
        formGen += 1
        run(argv, noctalia.tr("menus.title"))
      end),
    }),
  })
end

local function scratchEditor()
  local NEW = noctalia.tr("menus.new_pad")
  local options = {}
  for _, name in ipairs(slots and slots.scratchpads or {}) do
    table.insert(options, name)
  end
  table.insert(options, NEW)
  if form.padChoice == nil then
    form.padChoice = options[1]
  end
  local isNew = form.padChoice == NEW
  local items = {
    ui.label({ text = noctalia.tr("menus.scratch"), fontSize = 12 }),
    slotList("scratch"),
    choices("pad", options, form.padChoice, 3, function(name)
      form.padChoice = name
      render()
    end),
    ui.row({ gap = 6, align = "center" }, {
      input("padKey", noctalia.tr("menus.key"), 64),
      isNew and input("padName", noctalia.tr("menus.pad_name")) or ui.label({ text = "", flexGrow = 1 }),
    }),
  }
  if isNew then
    table.insert(items, input("padSpawn", noctalia.tr("menus.command")))
    table.insert(items, input("padAppId", noctalia.tr("menus.app_id")))
  end
  table.insert(items, ui.row({ gap = 6 }, {
    ui.label({ text = "", flexGrow = 1 }),
    addButton(function()
      local argv
      if isNew then
        argv = { CLI, "slot", "set-scratch", form.padKey, form.padName, "--spawn", form.padSpawn }
        if form.padAppId ~= "" then
          table.insert(argv, "--app-id")
          table.insert(argv, form.padAppId)
        end
      else
        argv = { CLI, "slot", "set-scratch", form.padKey, form.padChoice }
      end
      form.padKey, form.padName, form.padSpawn, form.padAppId = "", "", "", ""
      formGen += 1
      run(argv, noctalia.tr("menus.title"))
    end),
  }))
  return ui.column({ gap = 6 }, items)
end

local function menusSection()
  local header = ui.button({
    text = noctalia.tr("menus.title"),
    glyph = showMenus and "chevron-down" or "chevron-right",
    variant = "ghost",
    onClick = function()
      showMenus = not showMenus
      render()
    end,
  })
  if not showMenus then
    return header
  end
  if slots == nil then
    return ui.column({ gap = 6 }, {
      header,
      ui.label({ text = noctalia.tr("menus.unavailable"), maxLines = 3 }),
    })
  end
  return ui.column({ gap = 10 }, { header, appsEditor(), scratchEditor() })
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
    menusSection(),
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
