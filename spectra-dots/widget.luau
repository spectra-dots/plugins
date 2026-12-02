-- spectra-dots bar button: click opens the control center, the wheel cycles
-- the layout of the focused workspace.

local PANEL = "spectra-dots/spectra-dots:center"
local FORWARD = { "umbriel", "msg", "workspace-set-layout", "toggle", "scrolling", "dwindle", "master", "stacking" }
local BACKWARD = { "umbriel", "msg", "workspace-set-layout", "toggle", "stacking", "master", "dwindle", "scrolling" }

barWidget.setGlyph("adjustments-horizontal")
barWidget.setText("")
barWidget.setTooltip(noctalia.tr("widget.tooltip"))

function onClick()
  noctalia.togglePanel(PANEL)
end

function onScroll(axis, steps)
  if axis ~= "vertical" or steps == 0 then
    return
  end
  noctalia.runAsync(steps > 0 and FORWARD or BACKWARD)
end
