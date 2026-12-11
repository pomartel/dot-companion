import QtQuick
import qs.Ui as UI
import "ShortcutModel.js" as Model

// The dictation shortcut, recorded as in Hex: click the field, then press the
// keys. Escape leaves it as it was, Backspace or Delete turns it off.
UI.TextField {
  id: root

  // The saved shortcut, and the service's manager, which sets Hyprland's
  // other bindings aside while the field listens.
  property string value: ""
  property var manager: null
  property var strings: null
  // Where the keyboard goes back once the shortcut is recorded.
  property var home: null
  signal picked(string shortcut)

  readonly property bool recording: activeFocus
  // The keys held so far, and whether the last one cannot be bound.
  property string held: ""
  property bool refused: false

  readOnly: true
  cursorDelegate: Item {}
  text: recording ? held : value
  placeholderText: strings ? strings.t(recording ? "settingsShortcutRecording" : "settingsShortcutOff") : ""
  onActiveFocusChanged: {
    held = ""
    refused = false
    if (manager) manager.record(activeFocus)
  }
  Connections {
    target: root.manager
    // The time to record ran out.
    function onRecordingChanged() { if (root.manager && !root.manager.recording && root.activeFocus) root.done() }
  }

  function done() {
    if (home) home.forceActiveFocus()
    else focus = false
  }

  // A key pressed while the field listens.
  function press(key, modifiers, scanCode) {
    var plain = (modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
    if (plain && key === Qt.Key_Escape) { done(); return }
    if (plain && (key === Qt.Key_Backspace || key === Qt.Key_Delete)) { picked(""); done(); return }
    var keys = Model.recorded(key, modifiers, scanCode)
    held = keys.text
    refused = keys.invalid
    if (keys.done) { picked(keys.text); done() }
  }

  Keys.priority: Keys.BeforeItem
  Keys.onPressed: function(event) {
    event.accepted = true
    press(event.key, event.modifiers, event.nativeScanCode)
  }
  Keys.onReleased: function(event) {
    event.accepted = true
    // Every key let go without completing a shortcut: start over.
    if (!refused && (event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0) held = ""
  }
}
