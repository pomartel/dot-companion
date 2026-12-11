import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "ShortcutModel.js" as Model

// Keeps the dictation shortcut bound in Hyprland while the plugin is loaded,
// from the widget's `dictationShortcut` setting, as OmaCal keeps its quick
// add. With `hold`, the key dictates while it is held down. A shortcut already taken by something else is refused, never stolen;
// an empty setting unbinds it. It is bound again when Hyprland reloads its
// config, and released when the plugin unloads.
Item {
  id: root

  property string value: Model.DEFAULT
  property bool hold: false
  readonly property string ownerId: Model.uuid()
  property string registered: ""
  property string candidate: ""
  // Why the shortcut is not bound: "invalid", "unreadable", "conflict" (with
  // `takenBy`, what holds it) or "failed"; "" when all is well.
  property string problem: ""
  property string takenBy: ""
  property bool busy: false
  // A shortcut is being recorded: Hyprland's other bindings are set aside so
  // that every key reaches the panel, for twenty seconds at most.
  property bool recording: false
  function record(on) {
    if (on === recording) return
    recording = on
    if (on) recordLimit.restart(); else recordLimit.stop()
    Quickshell.execDetached(["hyprctl", "eval", on ? Model.recordCode() : Model.endRecordCode()])
  }
  Timer { id: recordLimit; interval: 20000; onTriggered: root.record(false) }

  function fail(reason, holder) {
    busy = false
    problem = reason
    takenBy = holder || ""
    console.warn("pomartel.dot-companion: dictation shortcut", candidate, reason, takenBy)
  }

  function apply(next) {
    if (busy || !enabled) return
    var parsed = Model.parse(next)
    candidate = parsed ? parsed.text : String(next)
    if (!parsed) { fail("invalid"); return }
    // Nothing to bind and nothing bound: no need to ask Hyprland.
    if (!parsed.text && !registered) { problem = ""; takenBy = ""; return }
    busy = true
    readBindings.running = true
  }

  function checkBindings(text, code) {
    if (code !== 0 || !text.trim()) { fail("unreadable"); return }
    var list = Model.bindings(text)
    var taken = Model.conflict(list, Model.parse(candidate))
    if (taken) { fail("conflict", taken.description || ""); return }
    registerBinding.command = ["hyprctl", "eval", Model.registerCode(list, registered, candidate, ownerId, hold)]
    registerBinding.running = true
  }

  onValueChanged: if (enabled) applyLater.restart()
  onHoldChanged: if (enabled) applyLater.restart()
  onEnabledChanged: if (enabled) applyLater.restart()
  Component.onCompleted: if (enabled) applyLater.restart()
  Component.onDestruction: {
    if (recording) Quickshell.execDetached(["hyprctl", "eval", Model.endRecordCode()])
    if (registered) Quickshell.execDetached(["hyprctl", "eval", Model.releaseCode(registered, ownerId)])
  }

  Timer {
    id: applyLater
    interval: 250
    onTriggered: if (root.busy) restart(); else root.apply(root.value)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) { if (root.enabled && event.name === "configreloaded") applyLater.restart() }
  }

  Process {
    id: readBindings
    command: ["hyprctl", "binds"]
    stdout: StdioCollector { id: bindsOutput }
    onExited: function(code) { root.checkBindings(bindsOutput.text, code) }
  }

  Process {
    id: registerBinding
    stdout: StdioCollector { id: registerOutput }
    onExited: function(code) {
      if (code !== 0 || registerOutput.text.trim() !== "ok") { root.fail("failed"); return }
      root.busy = false
      root.problem = ""
      root.takenBy = ""
      root.registered = root.candidate
    }
  }
}
