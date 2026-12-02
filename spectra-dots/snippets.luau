-- spectra-dots launcher provider: text snippets copied to the clipboard.
-- Snippets are edited in Settings -> Plugins -> Spectra (name -> text).

local function snippets()
  return noctalia.getConfig("snippets") or {}
end

local function preview(text)
  local line = string.gsub(text, "%s+", " ")
  if #line > 80 then
    line = string.sub(line, 1, 77) .. "..."
  end
  return line
end

function onQuery(text)
  local query = string.match(text or "", "^%s*(.-)%s*$")
  local results = {}
  for name, value in pairs(snippets()) do
    local score = 0
    if query ~= "" then
      score = noctalia.fuzzyScore(query, name)
    end
    if score ~= nil then
      table.insert(results, {
        id = name,
        title = name,
        subtitle = preview(value),
        glyph = "clipboard-text",
        score = score,
      })
    end
  end
  if #results == 0 and query == "" then
    table.insert(results, {
      id = "",
      title = noctalia.tr("snippets.empty"),
      subtitle = noctalia.tr("snippets.empty_hint"),
      glyph = "info-circle",
    })
  end
  launcher.setResults(text, results)
end

function onActivate(id)
  if id == "" then
    noctalia.openSettings()
    return
  end
  local value = snippets()[id]
  if value ~= nil and noctalia.copyToClipboard(value, "text/plain") then
    noctalia.notify(noctalia.tr("snippets.copied"), id)
  end
end
