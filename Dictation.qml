import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import "Shortcuts.js" as Shortcuts

// A dictation, from the microphone to the text it typed. Omarchy's dictation
// types what it heard into whatever has the keyboard: the message box when
// the panel is open, or, `headless`, a field that is not shown. Once the text
// has stopped coming, `done` hands it over.
Scope {
  id: root

  property var service: null
  // The message box, where the text lands with the panel open.
  property Item field: null
  // The screen of the bar, for the field that is not shown.
  property var screen: null

  // "recording" while the microphone listens, "landing" while the text is on
  // its way to the field.
  property string stage: ""
  // Started with the panel closed: the text lands out of sight.
  property bool headless: false
  // Escape during a dictation: what was said is dropped when it lands.
  property bool dropped: false
  // Ended with the send button: what was said goes out.
  property bool sendWhenLanded: false
  readonly property bool available: service !== null && service.dictationAvailable
  readonly property var landingField: headless ? catcher : field

  // The microphone could not start: `error` says why.
  signal startFailed(string error)
  // The dictation could not stop as asked.
  signal stopFailed(string error)
  // The text lands in the message box, and the panel is closed.
  signal wantsPanel()
  // What was said: to send, `sendNow`, or to keep; `hidden` when it landed
  // out of sight; `dropped` when it is to be thrown away.
  signal done(string text, bool hidden, bool dropped, bool sendNow)

  function start(hidden) {
    if (!available || stage !== "") return
    headless = hidden === true
    dropped = false
    sendWhenLanded = false
    stage = "recording"
    service.dictation("start", function(error) {
      if (!error || root.stage !== "recording") return
      root.stage = ""
      root.headless = false
      root.startFailed(error)
    })
  }

  // The dictation types what it heard into the focused window, so the field
  // takes the keyboard first.
  function finish(sendNow) {
    if (stage !== "recording") return
    if (sendNow) sendWhenLanded = true
    stage = "landing"
    if (!headless) wantsPanel()
    focusWait.tries = 0
    focusWait.restart()
  }

  // Started or ended: what is said lands in the message box from now on.
  function show() { if (stage === "recording") headless = false }

  // Throws away what is being said: at once while it records, once it has
  // landed otherwise.
  function drop() {
    if (stage === "landing") dropped = true
    else if (stage === "recording") {
      dropped = true
      finish(false)
    }
  }
  function cancel() { if (stage === "recording") drop() }
  // Another conversation: nothing said for the last one stays.
  function forget() {
    catcher.clear()
    drop()
  }

  // Text typed into the field that takes it.
  function heard(text) { if (stage === "landing" && text !== "") landed.restart() }

  function end() {
    landed.stop()
    silence.stop()
    var text = landingField ? landingField.text : ""
    var hidden = headless, drop = dropped, go = sendWhenLanded
    stage = ""
    dropped = false
    sendWhenLanded = false
    headless = false
    if (hidden) catcher.text = ""
    done(text, hidden, drop, go)
  }

  Component.onDestruction: if (stage === "recording" && service) service.dictation("stop", null)

  Timer {
    id: focusWait
    property int tries: 0
    interval: 100
    repeat: true
    onTriggered: {
      tries++
      var target = root.landingField
      if (target && !target.activeFocus && tries < 15) { target.forceActiveFocus(); return }
      stop()
      silence.interval = 30000
      silence.restart()
      if (root.service) root.service.dictation("stop", function(error) {
        if (error) root.stopFailed(error)
        // Nothing was said if nothing lands now. Some dictation transcribes
        // after its command returns, and gets longer.
        if (root.stage === "landing" && !landed.running) {
          silence.interval = root.service && root.service.dictationTypesBeforeReturning ? 700 : 10000
          silence.restart()
        }
      })
    }
  }
  // What was said has landed once the field has been still for a moment.
  Timer { id: landed; interval: 600; onTriggered: root.end() }
  // Nothing was heard.
  Timer { id: silence; interval: 30000; onTriggered: root.end() }

  // With the panel closed, this takes the keyboard for the moment the words
  // arrive, showing nothing.
  PanelWindow {
    visible: root.headless && root.stage === "landing"
    screen: root.screen
    implicitWidth: 1
    implicitHeight: 1
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-dot-dictation"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    TextArea {
      id: catcher
      width: 1
      height: 1
      opacity: 0
      textFormat: TextEdit.PlainText
      background: null
      onTextChanged: root.heard(text)
      Keys.onPressed: function(event) {
        if (Shortcuts.isTerminalPaste(event)) {
          catcher.paste()
          event.accepted = true
        }
      }
    }
  }
}
