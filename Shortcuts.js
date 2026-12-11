.pragma library

// Ctrl+.: the settings, or back to the conversation.
function isSettings(event) {
  return event.key === Qt.Key_Period && (event.modifiers & Qt.ControlModifier) !== 0
}

// Omarchy pastes with Ctrl+Shift+V when the last window was a terminal.
function isTerminalPaste(event) {
  return event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) !== 0
    && (event.modifiers & Qt.ShiftModifier) !== 0
}
