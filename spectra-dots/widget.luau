-- spectra-dots bar button: opens the control center panel.

local PANEL = "spectra-dots/spectra-dots:center"

barWidget.setGlyph("adjustments-horizontal")
barWidget.setText("")
barWidget.setTooltip(noctalia.tr("widget.tooltip"))

function onClick()
  noctalia.togglePanel(PANEL)
end
