-- spectra-dots control center: a centered floating window with a sidebar.
--
-- Tabs: appearance (workspace layout, palette variant, theme), keyboard
-- (keymap profile, keybind references), menus (Mod+A apps and Mod+D
-- scratchpads slots, stored in ~/.config/umbriel/user.toml), apps (optional
-- app theming, `spectra-dots apps`) and snippets (plugin setting).
-- State comes from `spectra-dots status --json`, `spectra-dots slot list --json`,
-- `spectra-dots apps list --json` and `umbriel workspaces --json`; every change
-- goes through the same commands as the keybinds and the CLI.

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
local apps = nil -- decoded `spectra-dots apps list --json`
local busy = nil -- label of the running action, if any
local errorText = nil

local TABS = {
  { id = "appearance", glyph = "palette" },
  { id = "keyboard", glyph = "keyboard" },
  { id = "menus", glyph = "menu-2" },
  { id = "apps", glyph = "apps" },
  { id = "snippets", glyph = "clipboard-text" },
}
local tab = "appearance"

-- Fixed sizes (logical px): the window is 900 wide, minus padding, sidebar and
-- gaps. Flex growth does not give buttons room for their text, so grids use
-- explicit widths.
local SIDEBAR_W = 190
local CONTENT_W = 620
local COLUMN_W = 290 -- each of the two menu editors (room left for the scrollbar)
local GAP = 6

-- Menu editor form. Inputs are uncontrolled (the host keeps their text):
-- bumping `formGen` gives them new keys, so they are rebuilt empty after a submit.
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
  noctalia.runAsync({ CLI, "apps", "list", "--json" }, function(result)
    apps = (result.exitCode == 0) and decode(result.stdout) or nil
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

local function hint(text)
  return ui.label({ text = text, fontSize = 11, maxLines = 3 })
end

-- Buttons laid out in a grid of `perRow` columns over `total` px, the current
-- value highlighted.
local function choices(prefix, values, current, perRow, onPick, glyphs, total)
  local width = math.floor(((total or CONTENT_W) - GAP * (perRow - 1)) / perRow)
  local rows = {}
  local row = {}
  for i, value in ipairs(values) do
    table.insert(row, ui.button({
      key = prefix .. "-" .. value,
      text = value,
      glyph = glyphs and glyphs[value] or nil,
      variant = (value == current) and "primary" or "ghost",
      enabled = busy == nil,
      width = width,
      onClick = function()
        if value ~= current then
          onPick(value)
        end
      end,
    }))
    if #row == perRow or i == #values then
      table.insert(rows, ui.row({ gap = GAP }, row))
      row = {}
    end
  end
  return ui.column({ gap = 6 }, rows)
end

local function group(title, children)
  local items = { heading(title) }
  for _, child in ipairs(children) do
    table.insert(items, child)
  end
  return ui.column({ gap = 8 }, items)
end

-- Appearance ---------------------------------------------------------------

local function appearanceTab()
  local items = {
    group(noctalia.tr("panel.layout"), {
      choices("layout", LAYOUTS, layout, 4, function(mode)
        run({ "umbriel", "msg", "workspace-set-layout", mode }, noctalia.tr("panel.layout"))
      end, LAYOUT_GLYPHS),
    }),
  }
  local variants = status and status.palette and status.palette.variants or {}
  if #variants > 0 then
    table.insert(items, group(noctalia.tr("panel.palette"), {
      choices("palette", variants, status.palette.current, 3, function(v)
        run({ CLI, "palette", "set", v }, noctalia.tr("panel.palette"))
      end),
    }))
  end
  local ids = {}
  for _, t in ipairs(status and status.theme and status.theme.installed or {}) do
    if t.valid then
      table.insert(ids, t.id)
    end
  end
  if #ids > 0 then
    table.insert(items, group(noctalia.tr("panel.theme"), {
      choices("theme", ids, status.theme.current, 3, function(id)
        run({ CLI, "theme", "apply", id }, noctalia.tr("panel.theme"))
      end),
      hint(noctalia.tr("panel.theme_hint")),
    }))
  end
  return ui.column({ gap = 18 }, items)
end

-- Keyboard -----------------------------------------------------------------

local function keyboardTab()
  local items = {}
  local profiles = status and status.keymap and status.keymap.profiles or {}
  if #profiles > 0 then
    table.insert(items, group(noctalia.tr("panel.keymap"), {
      choices("keymap", profiles, status.keymap.current, 3, function(name)
        run({ CLI, "keymap", "apply", name }, noctalia.tr("panel.keymap"))
      end),
    }))
  end
  local notify = not (status and status.settings and status.settings["menus.notify"] == false)
  table.insert(items, group(noctalia.tr("keyboard.menus"), {
    ui.row({ gap = 10, align = "center" }, {
      ui.toggle({
        key = "notify-" .. tostring(notify),
        checked = notify,
        enabled = busy == nil and status ~= nil,
        onChange = function(v)
          local on = (v == true or v == "true")
          run({ CLI, "config", "set", "menus.notify", on and "on" or "off" }, noctalia.tr("keyboard.menus"))
        end,
      }),
      ui.label({ text = noctalia.tr("keyboard.notify") }),
    }),
    hint(noctalia.tr("keyboard.notify_hint")),
  }))
  table.insert(items, group(noctalia.tr("keyboard.references"), {
    ui.row({ gap = 6 }, {
      ui.button({
        text = noctalia.tr("keyboard.full"),
        glyph = "list-details",
        variant = "secondary",
        width = math.floor((CONTENT_W - GAP) / 2),
        onClick = function()
          panel.close()
          noctalia.runAsync({
            "foot", "--app-id", "spectra-keys", "-e", "sh", "-c",
            CLI .. " keys | fzf --ansi --no-sort --reverse --prompt 'keys> ' || " .. CLI .. " keys | less -R",
          })
        end,
      }),
      ui.button({
        text = noctalia.tr("keyboard.cheatsheet"),
        glyph = "keyboard",
        variant = "secondary",
        width = math.floor((CONTENT_W - GAP) / 2),
        onClick = function()
          panel.close()
          noctalia.runAsync({ "umbriel", "msg", "cheatsheet-toggle" })
        end,
      }),
    }),
    hint(noctalia.tr("keyboard.hint")),
  }))
  return ui.column({ gap = 18 }, items)
end

-- Menus --------------------------------------------------------------------

-- One existing slot. The first button removes a user.toml slot; slots from
-- the keymap profile show a disabled lock instead, so every row lines up.
local function slotRow(menu, slot)
  local removable = slot.user == true
  return ui.row({ gap = 8, align = "center" }, {
    ui.button({
      glyph = removable and "x" or "lock",
      variant = "ghost",
      controlSize = "sm",
      enabled = removable and busy == nil,
      tooltip = noctalia.tr(removable and "menus.remove" or "menus.from_profile"),
      onClick = function()
        if not removable then
          return
        end
        local argv = { CLI, "slot", "remove", menu, slot.key }
        if menu == "scratch" then
          -- Drop the scratchpad itself when no other keybind uses it.
          table.insert(argv, "--purge")
        end
        run(argv, noctalia.tr("menus.title"))
      end,
    }),
    ui.label({ text = slot.key, width = 56, color = "primary" }),
    ui.label({ text = slot.action, maxLines = 1, fontSize = 12 }),
  })
end

local function slotList(menu)
  local rows = {}
  for _, slot in ipairs(slots and slots.menus and slots.menus[menu] or {}) do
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
    width = width or COLUMN_W,
    onChange = function(text)
      form[field] = text
    end,
  })
end

local function addButton(onClick)
  return ui.button({
    width = 110,
    text = noctalia.tr("menus.add"),
    glyph = "plus",
    variant = "primary",
    enabled = busy == nil,
    onClick = onClick,
  })
end

local function appsEditor()
  return ui.column({ gap = 8, width = COLUMN_W }, {
    heading(noctalia.tr("menus.apps")),
    slotList("apps"),
    ui.row({ gap = 6, align = "center" }, {
      input("appKey", noctalia.tr("menus.key"), 64),
      input("appCmd", noctalia.tr("menus.command"), COLUMN_W - 64 - GAP),
    }),
    ui.row({ gap = 6, align = "center" }, {
      ui.toggle({
        checked = form.appFloating,
        onChange = function(v)
          form.appFloating = (v == "true")
        end,
      }),
      ui.label({ text = noctalia.tr("menus.floating"), width = COLUMN_W - 200, fontSize = 12 }),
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
  if form.padChoice == nil or not table.find(options, form.padChoice) then
    form.padChoice = options[1]
  end
  local isNew = form.padChoice == NEW
  local items = {
    heading(noctalia.tr("menus.scratch")),
    slotList("scratch"),
    choices("pad", options, form.padChoice, 3, function(name)
      form.padChoice = name
      render()
    end, nil, COLUMN_W),
    ui.row({ gap = GAP, align = "center" }, {
      input("padKey", noctalia.tr("menus.key"), 64),
      isNew and input("padName", noctalia.tr("menus.pad_name"), COLUMN_W - 64 - GAP)
        or ui.label({ text = "", width = COLUMN_W - 64 - GAP }),
    }),
  }
  if isNew then
    table.insert(items, input("padSpawn", noctalia.tr("menus.command")))
    table.insert(items, input("padAppId", noctalia.tr("menus.app_id")))
  end
  table.insert(items, ui.row({ gap = GAP }, {
    ui.label({ text = "", width = COLUMN_W - 110 - GAP }),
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
  return ui.column({ gap = 8, width = COLUMN_W }, items)
end

local function menusTab()
  if slots == nil then
    return hint(noctalia.tr("menus.unavailable"))
  end
  return ui.column({ gap = 10 }, {
    ui.row({ gap = 20 }, { appsEditor(), scratchEditor() }),
    -- Labels hug their text (no wrapping at a given width): one label per line.
    hint(noctalia.tr("menus.hint")),
    hint(noctalia.tr("menus.hint2")),
  })
end

-- Apps ---------------------------------------------------------------------

-- Translated one-time setup for a catalog app, the CLI text otherwise.
local function setupText(app)
  local key = "apps.setup." .. app.name
  local text = noctalia.tr(key)
  if text == key or text == "" then
    return app.setup or ""
  end
  return text
end

local function appRow(app)
  local on = app.enabled == true
  local items = {
    ui.toggle({
      key = "app-" .. app.name .. "-" .. tostring(on),
      checked = on,
      enabled = busy == nil,
      onChange = function(v)
        local want = (v == true or v == "true")
        if want ~= on then
          run({ CLI, "apps", want and "enable" or "disable", app.name }, noctalia.tr("tab.apps"))
        end
      end,
    }),
    ui.label({ text = app.name, width = 110, color = app.installed and "primary" or nil }),
    ui.label({
      text = noctalia.tr(app.installed and "apps.installed" or "apps.missing"),
      width = 90,
      fontSize = 11,
    }),
  }
  local setup = setupText(app)
  if on and setup ~= "" then
    table.insert(items, ui.label({ text = setup, fontSize = 11, maxLines = 1, width = CONTENT_W - 300 }))
  end
  return ui.row({ gap = 10, align = "center" }, items)
end

local function appsTab()
  if apps == nil then
    return hint(noctalia.tr("apps.unavailable"))
  end
  -- Installed apps first, then the others, each group in catalog order.
  local installedRows, otherRows = {}, {}
  for _, app in ipairs(apps.apps or {}) do
    table.insert(app.installed and installedRows or otherRows, appRow(app))
  end
  local items = {
    group(noctalia.tr("apps.title"), { ui.column({ gap = 4 }, installedRows) }),
  }
  if #otherRows > 0 then
    table.insert(items, group(noctalia.tr("apps.others"), { ui.column({ gap = 4 }, otherRows) }))
  end
  local extra = {}
  for _, e in ipairs(apps.extra or {}) do
    table.insert(extra, ui.row({ gap = 10, align = "center" }, {
      ui.button({
        glyph = "x",
        variant = "ghost",
        controlSize = "sm",
        enabled = busy == nil,
        tooltip = noctalia.tr("apps.disable"),
        onClick = function()
          run({ CLI, "apps", "disable", e.name }, noctalia.tr("tab.apps"))
        end,
      }),
      ui.label({ text = e.name, color = e.valid and "primary" or "error" }),
    }))
  end
  if #extra > 0 then
    table.insert(items, group(noctalia.tr("apps.extra"), { ui.column({ gap = 4 }, extra) }))
  end
  table.insert(items, ui.column({ gap = 2 }, {
    hint(noctalia.tr("apps.hint_core")),
    hint(noctalia.tr("apps.hint_setup")),
    hint(noctalia.tr("apps.hint_more")),
  }))
  return ui.column({ gap = 18 }, items)
end

-- Snippets -----------------------------------------------------------------

local function preview(text)
  local line = string.gsub(text, "%s+", " ")
  if #line > 90 then
    line = string.sub(line, 1, 87) .. "..."
  end
  return line
end

local function snippetsTab()
  local map = noctalia.getConfig("snippets") or {}
  local names = {}
  for name in pairs(map) do
    table.insert(names, name)
  end
  table.sort(names)
  local rows = {}
  for _, name in ipairs(names) do
    table.insert(rows, ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = name, width = 160, color = "primary", maxLines = 1 }),
      ui.label({ text = preview(map[name]), width = CONTENT_W - 160 - 16 - 36, maxLines = 1, fontSize = 12 }),
      ui.button({
        glyph = "copy",
        variant = "ghost",
        tooltip = noctalia.tr("snippets.copy"),
        onClick = function()
          if noctalia.copyToClipboard(map[name], "text/plain") then
            noctalia.notify(noctalia.tr("snippets.copied"), name)
            panel.close()
          end
        end,
      }),
    }))
  end
  if #rows == 0 then
    table.insert(rows, hint(noctalia.tr("snippets.empty")))
  end
  return ui.column({ gap = 10 }, {
    ui.column({ gap = 4 }, rows),
    ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = noctalia.tr("snippets.launcher_hint"), fontSize = 11, width = CONTENT_W - 200 }),
      ui.button({
        text = noctalia.tr("snippets.edit"),
        glyph = "settings",
        variant = "secondary",
        onClick = function()
          noctalia.openSettings()
        end,
      }),
    }),
  })
end

-- Window -------------------------------------------------------------------

local TAB_VIEWS = {
  appearance = appearanceTab,
  keyboard = keyboardTab,
  menus = menusTab,
  apps = appsTab,
  snippets = snippetsTab,
}

local function sidebar()
  local items = {}
  for _, t in ipairs(TABS) do
    table.insert(items, ui.button({
      key = "tab-" .. t.id,
      text = noctalia.tr("tab." .. t.id),
      glyph = t.glyph,
      variant = (t.id == tab) and "primary" or "ghost",
      onClick = function()
        tab = t.id
        render()
      end,
    }))
  end
  return ui.column({ gap = 4, width = SIDEBAR_W }, items)
end

render = function()
  local status_line = ""
  if busy then
    status_line = noctalia.tr("panel.busy", { action = busy })
  elseif status and status.theme and status.theme.current then
    status_line = status.theme.current
  end
  local content = { TAB_VIEWS[tab]() }
  if errorText ~= nil then
    table.insert(content, 1, ui.label({ text = errorText, color = "error", maxLines = 3 }))
  end
  panel.render(ui.column({ gap = 14, padding = 18, flexGrow = 1 }, {
    ui.row({ gap = 10, align = "center" }, {
      ui.glyph({ name = "adjustments-horizontal" }),
      ui.label({ text = "Spectra", fontSize = 18, flexGrow = 1 }),
      ui.label({ text = status_line, fontSize = 12 }),
      ui.button({
        glyph = "x",
        variant = "ghost",
        onClick = function()
          panel.close()
        end,
      }),
    }),
    ui.row({ gap = 18, flexGrow = 1 }, {
      sidebar(),
      ui.scroll({ flexGrow = 1 }, { ui.column({ gap = 14, width = CONTENT_W }, content) }),
    }),
  }))
end

function onOpen()
  render()
  refresh()
end

function onConfigChanged()
  render()
end
